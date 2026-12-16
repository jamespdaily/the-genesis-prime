//// Imports the retail record's loot bag contents into the content table `loot_bag_content`
//// (genesis_prime/root/content/loot_bag_content): for each item page of Jabbithole's local record
//// whose Item2 the client lets a right-click open (a SalvageException row with bit 0), the items
//// of its Contains tab with how many recorded openings gave each.
////
//// `gleam run -m tools/import_loot_bags -- [--dry-run]`
////
//// ```
//// items.jsonl ─▶ a page ─▶ variant page ─▶ skipped (not counted)
////                       ├ no Contains tab, or no exception row with bit 0 ─▶ counted, not kept
////                       └ a bag ─▶ one block, one kills figure, each row an Item2 the client holds
////                                 ─▶ one transaction: the retail_record rows are replaced
//// ```
////
//// It reads
//// - `items.jsonl` in `$GENESIS_JABBITHOLE_DIR` (Jabbithole's local record, never committed; the
////   tool refuses to run with the variable unset);
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`);
//// - and writes to the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE; point PGDATABASE at the database to change).
////
//// A page of a bag that holds two Contains blocks, two kills figures, a row that names no item or
//// an Item2 the client's table lacks, or an item twice refuses the whole run, and nothing is
//// written. The write replaces every row of source `retail_record` in one transaction, so the
//// table holds exactly the record's bags after a run; a row of another source is kept, and a
//// bag it holds an item of makes the write refuse by the table's primary key. `--dry-run` reads
//// and checks everything and writes nothing.

import argv
import envoy
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/salvage_exception
import genesis_prime/root/table_loader/table
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import pog
import simplifile
import tools/dev_database
import tools/import_loot_bags/sql
import tools/jabbithole_page
import tools/table_folder

/// The SalvageException flag the client takes as a right-click salvage.
const flag_auto_salvage = 1

/// Why the command did not finish.
type Failure {
  /// `GENESIS_JABBITHOLE_DIR` is not set.
  NoRecord
  /// A file could not be read.
  Unreadable(file: String, reason: String)
  /// The file's text is refused at a line.
  Refused(refusal: jabbithole_page.Refusal)
  /// The client's tables did not load.
  TablesUnreadable(error: store.LoadError)
  /// A bag's page is not one the import reads; `why` says which rule.
  PageRefused(item2_id: Int, url: String, why: String)
  /// The write did not finish.
  Database(failure: dev_database.Failure)
}

/// One row of a Contains table: the Item2 the row names (none: the name has no item id), and the
/// cell's drops and kills.
type Row {
  Row(item2_id: Option(Int), drops: Int, kills: Int)
}

/// An item page of the record: its Item2, its address, its capture stamp and the rows of each
/// Contains table.
type Page {
  Page(item2_id: Int, url: String, captured: String, tables: List(List(Row)))
}

/// A bag the import keeps: the rows it writes.
type Bag {
  Bag(
    item2_id: Int,
    url: String,
    captured: String,
    kills: Int,
    contents: List(#(Int, Int)),
  )
}

/// What a run counted.
type Done {
  Done(
    pages_with_contents: Int,
    not_right_click: Int,
    not_in_client: Int,
    bags: List(Bag),
  )
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  let dry_run = list.contains(argv.load().arguments, "--dry-run")
  use folder <- result.try(
    envoy.get("GENESIS_JABBITHOLE_DIR") |> result.replace_error(NoRecord),
  )
  let file = folder <> "/items.jsonl"
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(fn(error) {
      Unreadable(file:, reason: simplifile.describe_error(error))
    }),
  )
  use tables <- result.try(
    table.read(from: table_folder.path()) |> result.map_error(TablesUnreadable),
  )
  use done <- result.try(plan(text:, tables:))
  use _ <- result.map(case dry_run {
    True -> Ok(Nil)
    False -> write(bags: done.bags)
  })
  report(done:, dry_run:)
}

/// The bags the record gives, or the first page the import refuses.
fn plan(
  text text: String,
  tables tables: store.Tables,
) -> Result(Done, Failure) {
  use read <- result.try(
    jabbithole_page.read_pages(
      text:,
      decoder: page_decoder(),
      wanted: fn(page: Page) { page.tables != [] },
    )
    |> result.map_error(Refused),
  )
  let exceptions =
    salvage_exception.all(tables)
    |> list.map(fn(row) { #(row.item2_id, row.flags) })
    |> dict.from_list
  let client_items =
    set.from_list(list.map(item2.all(tables), fn(row) { row.id }))
  let right_click = fn(page: Page) {
    case dict.get(exceptions, page.item2_id) {
      Ok(flags) -> int.bitwise_and(flags, flag_auto_salvage) != 0
      Error(Nil) -> False
    }
  }
  let #(bags, others) = list.partition(read, right_click)
  let #(in_client, missing) =
    list.partition(bags, fn(page) { set.contains(client_items, page.item2_id) })
  use kept <- result.try(
    list.try_map(in_client, fn(page) { bag_of(page:, client_items:) }),
  )
  use _ <- result.map(once_each(bags: kept))
  Done(
    pages_with_contents: list.length(read),
    not_right_click: list.length(others),
    not_in_client: list.length(missing),
    bags: kept,
  )
}

/// A bag page's rows, checked: one table, one kills figure, each row an Item2 the client holds
/// once, drops from 1 to the kills.
fn bag_of(
  page page: Page,
  client_items client_items: set.Set(Int),
) -> Result(Bag, Failure) {
  let refused = fn(why) {
    PageRefused(item2_id: page.item2_id, url: page.url, why:)
  }
  case page.tables {
    [rows] -> {
      let kills = list.map(rows, fn(row) { row.kills }) |> list.unique
      use contents <- result.try(
        list.try_map(rows, fn(row) {
          case row.item2_id {
            None -> Error(refused("a row names no item"))
            Some(item2_id) ->
              case
                set.contains(client_items, item2_id),
                row.drops >= 1 && row.drops <= row.kills
              {
                False, _ ->
                  Error(refused(
                    "Item2 "
                    <> int.to_string(item2_id)
                    <> " has no row in the client's table",
                  ))
                _, False ->
                  Error(refused(
                    "the row of Item2 "
                    <> int.to_string(item2_id)
                    <> " holds drops outside 1 to its kills",
                  ))
                True, True -> Ok(#(item2_id, row.drops))
              }
          }
        }),
      )
      let items = list.map(contents, fn(content) { content.0 })
      case kills, list.length(list.unique(items)) == list.length(items) {
        [kills], True ->
          Ok(Bag(
            item2_id: page.item2_id,
            url: page.url,
            captured: page.captured,
            kills:,
            contents:,
          ))
        [_], False -> Error(refused("an item is listed twice"))
        _, _ -> Error(refused("its rows hold more than one kills figure"))
      }
    }
    _ -> Error(refused("the page holds more than one Contains table"))
  }
}

/// Replaces the retail-record rows by the bags' rows, in one transaction.
fn write(bags bags: List(Bag)) -> Result(Nil, Failure) {
  let rows =
    list.flat_map(bags, fn(bag) {
      list.map(bag.contents, fn(content) { #(bag, content) })
    })
  use db <- result.try(dev_database.connect() |> result.map_error(Database))
  dev_database.transaction(db:, deadline_ms: 120_000, work: fn(db) {
    use _ <- result.try(
      sql.clear_loot_bag_contents(db) |> result.map_error(failed),
    )
    sql.insert_loot_bag_contents(
      db,
      list.map(rows, fn(row) { { row.0 }.item2_id }),
      list.map(rows, fn(row) { row.1.0 }),
      list.map(rows, fn(row) { { row.0 }.kills }),
      list.map(rows, fn(row) { row.1.1 }),
      list.map(rows, fn(row) { { row.0 }.url }),
      list.map(rows, fn(row) { { row.0 }.captured }),
    )
    |> result.map_error(failed)
    |> result.replace(Nil)
  })
  |> result.map_error(fn(failure) {
    dev_database.error_of(failure:, wrap: Database)
  })
}

/// Refuses a bag two plain pages give.
fn once_each(bags bags: List(Bag)) -> Result(Nil, Failure) {
  case
    list.group(bags, fn(bag) { bag.item2_id })
    |> dict.to_list
    |> list.find(fn(entry) { list.length(entry.1) > 1 })
  {
    Error(Nil) -> Ok(Nil)
    Ok(#(item2_id, [first, ..])) ->
      Error(PageRefused(
        item2_id:,
        url: first.url,
        why: "two plain pages give the bag",
      ))
    Ok(#(item2_id, [])) ->
      Error(PageRefused(item2_id:, url: "", why: "two plain pages give the bag"))
  }
}

fn failed(error error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

fn report(done done: Done, dry_run dry_run: Bool) -> String {
  let rows =
    list.fold(done.bags, 0, fn(sum, bag) { sum + list.length(bag.contents) })
  string.join(
    [
      "Item pages with a Contains tab: "
        <> int.to_string(done.pages_with_contents),
      "Pages whose Item2 has no right-click exception row (not kept): "
        <> int.to_string(done.not_right_click),
      "Pages whose Item2 the client lacks (not kept): "
        <> int.to_string(done.not_in_client),
      case dry_run {
        True ->
          "Dry run: would write "
          <> int.to_string(list.length(done.bags))
          <> " bags, "
          <> int.to_string(rows)
          <> " rows"
        False ->
          "Wrote "
          <> int.to_string(list.length(done.bags))
          <> " bags, "
          <> int.to_string(rows)
          <> " rows"
      },
    ],
    "\n",
  )
}

fn describe(failure failure: Failure) -> String {
  case failure {
    NoRecord ->
      "GENESIS_JABBITHOLE_DIR is not set: it names the folder that holds Jabbithole's items.jsonl"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    Refused(refusal:) ->
      "items.jsonl line "
      <> int.to_string(refusal.line)
      <> ": "
      <> refusal.why
      <> ": nothing was written"
    TablesUnreadable(error:) ->
      "the client's tables did not load from "
      <> table_folder.path()
      <> ": "
      <> store.describe(error)
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    PageRefused(item2_id:, url:, why:) ->
      "the page of Item2 "
      <> int.to_string(item2_id)
      <> " ("
      <> url
      <> ") is not read: "
      <> why
      <> ": nothing was written"
    Database(failure:) ->
      dev_database.describe(failure, "replace the loot bag contents")
  }
}

fn page_decoder() -> decode.Decoder(#(Page, Option(String))) {
  use item2_id <- decode.field("id", decode.int)
  use variant <- decode.field("variant", decode.optional(decode.string))
  use url <- decode.field("url", decode.string)
  use captured <- decode.field("captured", decode.string)
  use tables <- decode.then(decode.optionally_at(
    ["tabs", "Contains"],
    [],
    decode.list(table_decoder()),
  ))
  decode.success(#(Page(item2_id:, url:, captured:, tables:), variant))
}

fn table_decoder() -> decode.Decoder(List(Row)) {
  use rows <- decode.field("rows", decode.list(row_decoder()))
  decode.success(rows)
}

fn row_decoder() -> decode.Decoder(Row) {
  use item2_id <- decode.field(
    "Name",
    decode.one_of(decode.at(["id"], decode.int) |> decode.map(Some), [
      decode.success(None),
    ]),
  )
  use drops <- decode.subfield(["Drop chance", "drops"], decode.int)
  use kills <- decode.subfield(["Drop chance", "kills"], decode.int)
  decode.success(Row(item2_id:, drops:, kills:))
}
