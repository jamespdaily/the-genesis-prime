//// The vendor import's run over a database (`tools/import_retail_vendors` is its command):
//// reads the record's text, plans each creature's list (`tools/retail_creature_vendor`) and
//// replaces the rows of `vendor` and `vendor_item` it owns in one transaction.
////
//// ```
//// text ─▶ pages (tools/jabbithole_vendors)
//// spawn rows ─▶ the creatures with a spawn
//// pages, creatures, spawns ─▶ rule (tools/retail_creature_vendor): an outcome per creature
//// outcomes ─▶ writer, one transaction:
////                count the rows it owns; refuse an empty read or one under
////                  `read_size.smallest_read_percent` of the items
////                delete its items, then its vendors
////                insert the vendors (retail_record with a list, client without one)
////                insert the items, each of source retail_record
////          ─▶ report: counts, and each creature's outcome with `--list`
//// ```
////
//// - **It owns** the `vendor_item` rows of source `retail_record` and the `vendor` rows of
////   source `retail_record` and `client`. A `vendor` row of another source is kept, and takes
////   the retail items; an item of another source in a place or of an item the import writes
////   makes the table refuse the write, so nothing is written.
//// - **It refuses a read that writes no item or much fewer** than the items it owns, unless
////   `accept_smaller`: a spawn table or a record that was not read would empty the vendors.
//// - **A dry run** counts and writes nothing.
//// - **It is idempotent.** A second run of the same input leaves the same rows.
//// - **A refused file or an item the client lacks writes nothing.**

import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog
import tools/dev_database
import tools/jabbithole_page
import tools/jabbithole_vendors
import tools/read_size
import tools/retail_creature_vendor.{
  type Inputs, type Outcome, type PageCounts, EmptyShop, Sells, Unsold,
}
import tools/retail_drop_import.{type Mode, DryRun, Write}
import tools/retail_vendor_import/sql

/// What a run did: the outcome of each creature, how the pages stood, the vendors and items it
/// writes (in a dry run, would write) and the rows it owned before.
pub type Done {
  Done(
    outcomes: List(Outcome),
    pages: PageCounts,
    vendors: Int,
    items: Int,
    vendors_before: Int,
    items_before: Int,
  )
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  /// The file was refused.
  RecordRefused(refusal: jabbithole_page.Refusal)
  /// The rule refused the record.
  ItemRefused(refusal: retail_creature_vendor.Refusal)
  /// The import would write no item, or fewer than `read_size.smallest_read_percent` of the
  /// items it owns.
  ReadTooSmall(writing: Int, active: Int)
  /// The database refused a row, naming the constraint (`dev_database.Refused`), or failed
  /// in another way.
  Database(failure: dev_database.Failure)
}

/// The statements the transaction runs, for its deadline: five, each allowed pog's own query
/// timeout, and the transaction's own begin and commit.
const statements = 7

/// A vendor row to write.
type Seller {
  Seller(creature_id: Int, source: String)
}

/// An item row to write.
type Item {
  Item(creature_id: Int, position: Int, item_id: Int)
}

/// Runs the import of the file's text over the client's `context` (its `pages` are replaced
/// by the file's).
pub fn run(
  db db: pog.Connection,
  text text: String,
  context context: Inputs,
  mode mode: Mode,
) -> Result(Done, Failure) {
  use pages <- result.try(
    jabbithole_vendors.read(text:) |> result.map_error(RecordRefused),
  )
  let inputs = retail_creature_vendor.Inputs(..context, pages:)
  use spawned <- result.try(
    retail_drop_import.spawned_rows(db:) |> result.map_error(stopped),
  )
  use outcomes <- result.try(
    retail_creature_vendor.plan(inputs:, spawned:)
    |> result.map_error(ItemRefused),
  )
  let sellers = list.filter_map(outcomes, seller_of)
  let items = list.flat_map(outcomes, items_of)
  use #(vendors_before, items_before) <- result.map(write(
    db:,
    sellers:,
    items:,
    mode:,
  ))
  Done(
    outcomes:,
    pages: retail_creature_vendor.page_counts(inputs:, outcomes:),
    vendors: list.length(sellers),
    items: list.length(items),
    vendors_before:,
    items_before:,
  )
}

fn seller_of(outcome: Outcome) -> Result(Seller, Nil) {
  case outcome {
    Sells(creature_id:, ..) -> Ok(Seller(creature_id:, source: "retail_record"))
    EmptyShop(creature_id:, ..) -> Ok(Seller(creature_id:, source: "client"))
    Unsold(..) -> Error(Nil)
  }
}

fn items_of(outcome: Outcome) -> List(Item) {
  case outcome {
    Sells(creature_id:, stock:, ..) ->
      list.map(stock, fn(row) {
        Item(creature_id:, position: row.position, item_id: row.item2_id)
      })
    EmptyShop(..) | Unsold(..) -> []
  }
}

/// Replaces the owned rows in one transaction and gives how many vendors and items it owned
/// before.
fn write(
  db db: pog.Connection,
  sellers sellers: List(Seller),
  items items: List(Item),
  mode mode: Mode,
) -> Result(#(Int, Int), Failure) {
  dev_database.transaction(
    db:,
    deadline_ms: statements * dev_database.default_timeout_ms,
    work: fn(tx) { in_transaction(tx:, sellers:, items:, mode:) },
  )
  |> result.map_error(dev_database.error_of(_, wrap: Database))
}

fn in_transaction(
  tx tx: pog.Connection,
  sellers sellers: List(Seller),
  items items: List(Item),
  mode mode: Mode,
) -> Result(#(Int, Int), Failure) {
  use returned <- result.try(sql.owned_rows(tx) |> result.map_error(stopped))
  use owned <- result.try(case returned.rows {
    [row] -> Ok(row)
    _ -> Error(Database(dev_database.NotChanged("the count gave no row")))
  })
  use _checked <- result.try(case mode {
    Write(accept_smaller: False) ->
      read_is_large_enough(writing: list.length(items), active: owned.items)
    Write(accept_smaller: True) | DryRun -> Ok(Nil)
  })
  use _written <- result.map(case mode {
    DryRun -> Ok(Nil)
    Write(..) -> replace(tx:, sellers:, items:)
  })
  #(owned.vendors, owned.items)
}

fn read_is_large_enough(
  writing writing: Int,
  active active: Int,
) -> Result(Nil, Failure) {
  case writing, read_size.check(active:, writing:) {
    0, _ | _, Error(_) -> Error(ReadTooSmall(writing:, active:))
    _, Ok(Nil) -> Ok(Nil)
  }
}

/// Deletes the owned rows and writes the new ones, items after their vendors.
fn replace(
  tx tx: pog.Connection,
  sellers sellers: List(Seller),
  items items: List(Item),
) -> Result(Nil, Failure) {
  use _ <- result.try(sql.delete_vendor_items(tx) |> result.map_error(stopped))
  use _ <- result.try(sql.delete_vendors(tx) |> result.map_error(stopped))
  use _ <- result.try(
    sql.insert_vendors(
      tx,
      list.map(sellers, fn(seller) { seller.creature_id }),
      list.map(sellers, fn(seller) { seller.source }),
    )
    |> result.map_error(stopped),
  )
  sql.insert_vendor_items(
    tx,
    list.map(items, fn(item) { item.creature_id }),
    list.map(items, fn(item) { item.position }),
    list.map(items, fn(item) { item.item_id }),
  )
  |> result.replace(Nil)
  |> result.map_error(stopped)
}

fn stopped(error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

/// The sentence for a failure.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    RecordRefused(refusal:) ->
      jabbithole_page.describe(refusal:) <> ": nothing was written"
    ItemRefused(retail_creature_vendor.UnknownItem(item2_id:, url:)) ->
      "the page "
      <> url
      <> " sells Item2 "
      <> int.to_string(item2_id)
      <> ", which the client's table lacks: nothing was written"
    ReadTooSmall(writing:, active:) ->
      "the import would write "
      <> int.to_string(writing)
      <> " items, none or under "
      <> int.to_string(read_size.smallest_read_percent)
      <> "% of the "
      <> int.to_string(active)
      <> " retail_record items: nothing was written; check that tools/import_world_data has run, or pass --accept-smaller-read if the smaller read is right"
    Database(failure:) ->
      dev_database.describe(failure, "import the retail record's vendors")
  }
}

/// What a run printed: the pages, the creatures and the rows by how they stood and, with
/// `list_all`, the line of each creature.
pub fn report(
  done done: Done,
  names names: dict.Dict(Int, String),
  list_all list_all: Bool,
  dry_run dry_run: Bool,
) -> String {
  let counts = retail_creature_vendor.counts(outcomes: done.outcomes)
  let pages = done.pages
  let left_out =
    counts.currency_type_15
    + counts.two_currencies
    + counts.record_priced_otherwise
    + counts.no_buy_lot
    + counts.no_price
  let line = fn(label: String, count: Int) {
    "  " <> label <> ": " <> int.to_string(count)
  }
  string.join(
    list.flatten([
      [
        "pages with a sells list:",
        line("used", pages.used),
        line("no creature of that name has a spawn", pages.no_spawn_of_the_name),
        line("two or more lists fit one creature", pages.different_lists),
        line(
          "the spawns are outside the page's zone",
          pages.spawns_outside_the_zone,
        ),
        line("no Creature2 row has the name", pages.no_creature_of_the_name),
        "creatures:",
        line("take a retail list", counts.with_a_list),
        line("  of those, with the client's mark", counts.with_a_list_marked),
        line("  of those, sell something", counts.sell_something),
        line("the largest stock", counts.largest_stock),
        line(
          "marked, spawned, no list",
          counts.crafting_without_a_list
            + counts.own_window_without_a_list
            + counts.empty_shops,
        ),
        line("  of those, crafting", counts.crafting_without_a_list),
        line("  of those, a bank or mailbox", counts.own_window_without_a_list),
        line("  of those, an empty window", counts.empty_shops),
        line("vendors in all", counts.with_a_list + counts.empty_shops),
        "rows of the lists taken: "
          <> int.to_string(counts.stocked + counts.deprecated + left_out),
        line("stocked by the load", counts.stocked),
        line("deprecated item (written, not stocked)", counts.deprecated),
        line(
          "left out, the client reads currency type 15",
          counts.currency_type_15,
        ),
        line(
          "left out, the client row names two currencies",
          counts.two_currencies,
        ),
        line(
          "left out, retail showed another currency or an item",
          counts.record_priced_otherwise,
        ),
        line("left out, a buy lot of 0", counts.no_buy_lot),
        line("left out, no price for another cause", counts.no_price),
        case dry_run {
          True -> "dry run, nothing was written; the import would write:"
          False -> "written:"
        },
        line("vendors", done.vendors),
        line("items", done.items),
        line("vendors the import owned before", done.vendors_before),
        line("items the import owned before", done.items_before),
      ],
      case list_all {
        True -> retail_creature_vendor.lines(outcomes: done.outcomes, names:)
        False -> []
      },
    ]),
    "\n",
  )
}
