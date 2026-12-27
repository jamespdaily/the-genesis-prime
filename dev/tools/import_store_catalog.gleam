//// Imports the item store's offer list into the three store content tables
//// (genesis_prime/root/content/store_catalog). The list is not committed: it holds retail
//// values a contributor reports from recordings that are not published, so its rows go in
//// with the source `reported_retail_record`.
////
//// `gleam run -m tools/import_store_catalog -- [--dry-run]`
////
//// ```
//// the list ─▶ rows ─▶ the load's own check (store_catalog.select) over the client's tables
////                   ─▶ one transaction: the list's source rows are replaced
//// ```
////
//// It reads
//// - the file `$GENESIS_STORE_CATALOG` names (the tool refuses to run with the variable
////   unset): `categories` (`id`, `parent`, `index`, `visible`, `name`, `description`) and
////   `groups` (`id`, `name`, `description`, `display_flags`, `display_info`, `categories`
////   as pairs of category and place, `offers`), each offer with `id`, `name`,
////   `description`, `list_premium` and `list_alternative` (0 is none), `display_flags`,
////   `prices` (`currency` 6 for OmniBits or 11 for Protobucks, `price`, and for a
////   discounted one `discount` in percent and `discount_type` 2, a percentage) and `items` as pairs of AccountItem id and count;
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`);
//// - and writes to the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE; point PGDATABASE at the database to change).
////
//// A file that is not that shape, or a row the server's load would refuse, refuses the
//// whole run, and so does an id used twice, which only the database refuses: `--dry-run` makes
//// every other check and writes nothing. The report
//// counts what the server would list and names each offer it would leave out by number.

import argv
import envoy
import genesis_prime/character/account_inventory
import genesis_prime/character/item_store/store_catalog.{
  type CategoryRow, type CostRow, type GroupRow, type OfferRow, type Rows,
  CategoryRow, CostRow, GroupRow, OfferRow, Rows,
}
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/root/table_loader/server_table
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import pog
import simplifile
import tools/dev_database
import tools/import_store_catalog/sql
import tools/jabbithole_location
import tools/jabbithole_page
import tools/table_folder

/// The AccountCurrencyType ids the list prices in (`0x14044e0d0.prices`).
const omnibit = 6

const protobuck = 11

/// Whether a run writes what it read.
pub type Mode {
  Write
  DryRun
}

/// Why the command did not finish.
pub type Failure {
  /// `GENESIS_STORE_CATALOG` is not set.
  NoFile
  /// The file could not be read.
  Unreadable(file: String, reason: String)
  /// The file is not the offer list's shape.
  Malformed(reason: String)
  /// The load check refuses these rows.
  Refused(refusals: List(Refusal))
  /// The client's tables did not load.
  TablesUnreadable(error: table_store.LoadError)
  /// The write did not finish.
  Database(failure: dev_database.Failure)
}

pub fn main() -> Nil {
  let mode = case list.contains(argv.load().arguments, "--dry-run") {
    True -> DryRun
    False -> Write
  }
  run(
    file: envoy.get("GENESIS_STORE_CATALOG"),
    tables: client_tables,
    db: dev_database.connect,
    mode:,
  )
  |> result.map(report(catalog: _, mode:))
  |> dev_database.finish(describe:)
}

/// The tables the server's load checks the rows over.
fn client_tables() -> Result(table_store.Tables, table_store.LoadError) {
  use tables <- result.try(server_table.read(from: table_folder.path()))
  server_table.load_content_tables(over: tables, from: table_folder.path())
}

/// Reads `file`, checks it as the server's load does over `tables` and, unless the run is
/// dry, replaces every row of the list's source on the database `db` gives.
pub fn run(
  file file: Result(String, Nil),
  tables tables: fn() -> Result(table_store.Tables, table_store.LoadError),
  db db: fn() -> Result(pog.Connection, dev_database.Failure),
  mode mode: Mode,
) -> Result(store_catalog.Catalog, Failure) {
  use file <- result.try(result.replace_error(file, NoFile))
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(fn(error) {
      Unreadable(file:, reason: simplifile.describe_error(error))
    }),
  )
  use rows <- result.try(parse(text:))
  use tables <- result.try(tables() |> result.map_error(TablesUnreadable))
  use catalog <- result.try(
    store_catalog.select(rows:, tables:) |> result.map_error(Refused),
  )
  use _ <- result.map(case mode {
    DryRun -> Ok(Nil)
    Write -> write(db:, rows:)
  })
  catalog
}

/// The rows of the three tables the file's text gives.
fn parse(text text: String) -> Result(Rows, Failure) {
  json.parse(text, list_decoder())
  |> result.map_error(fn(error) {
    Malformed(reason: jabbithole_page.why(error))
  })
}

fn list_decoder() -> decode.Decoder(Rows) {
  use categories <- decode.field("categories", decode.list(category_decoder()))
  use groups <- decode.field("groups", decode.list(group_decoder()))
  decode.success(Rows(
    categories:,
    groups: list.map(groups, fn(group) { group.0 }),
    offers: list.flat_map(groups, fn(group) {
      list.map(group.1, fn(offer) { offer(group.0.group_id) })
    }),
  ))
}

fn category_decoder() -> decode.Decoder(CategoryRow) {
  use category_id <- decode.field("id", decode.int)
  use parent_id <- decode.field("parent", decode.int)
  use position <- decode.field("index", decode.int)
  use visible <- decode.field("visible", decode.bool)
  use name <- decode.field("name", decode.string)
  use description <- decode.field("description", decode.string)
  decode.success(CategoryRow(
    category_id:,
    parent_id:,
    position:,
    visible:,
    name:,
    description:,
  ))
}

/// A tile and its offers, each offer still to be told its tile's id.
fn group_decoder() -> decode.Decoder(#(GroupRow, List(fn(Int) -> OfferRow))) {
  use group_id <- decode.field("id", decode.int)
  use name <- decode.field("name", decode.string)
  use description <- decode.field("description", decode.string)
  use display_flags <- decode.field("display_flags", decode.int)
  use display_info_id <- decode.field("display_info", decode.int)
  use categories <- decode.field("categories", decode.list(pair_decoder()))
  use offers <- decode.field("offers", decode.list(offer_decoder()))
  let #(category_ids, positions) = list.unzip(categories)
  decode.success(#(
    GroupRow(
      group_id:,
      name:,
      description:,
      display_flags:,
      display_info_id:,
      category_ids:,
      positions:,
    ),
    offers,
  ))
}

fn offer_decoder() -> decode.Decoder(fn(Int) -> OfferRow) {
  use offer_id <- decode.field("id", decode.int)
  use name <- decode.field("name", decode.string)
  use description <- decode.field("description", decode.string)
  use display_flags <- decode.field("display_flags", decode.int)
  use premium <- decode.field("list_premium", whole_decoder())
  use alternative <- decode.field("list_alternative", whole_decoder())
  use prices <- decode.field("prices", decode.list(price_decoder()))
  use items <- decode.field("items", decode.list(pair_decoder()))
  let #(account_item_ids, counts) = list.unzip(items)
  let offer = fn(group_id) {
    OfferRow(
      offer_id:,
      group_id:,
      name:,
      description:,
      display_flags:,
      omnibits: cost(prices:, currency: omnibit, list_price: alternative),
      protobucks: cost(prices:, currency: protobuck, list_price: premium),
      account_item_ids:,
      counts:,
    )
  }
  let currencies = list.map(prices, fn(price) { price.0 })
  case
    list.all(currencies, fn(one) { one == omnibit || one == protobuck }),
    list.unique(currencies) == currencies
  {
    True, True -> decode.success(offer)
    _, _ ->
      decode.failure(offer, "one price at most in each of currencies 6 and 11")
  }
}

/// A price of the list: its currency, the price asked and the discount in percent.
fn price_decoder() -> decode.Decoder(#(Int, Int, Option(Float))) {
  use currency <- decode.field("currency", decode.int)
  use price <- decode.field("price", whole_decoder())
  use off <- decode.optional_field(
    "discount",
    None,
    decode.map(jabbithole_location.number(), Some),
  )
  use discount_type <- decode.optional_field(
    "discount_type",
    None,
    decode.map(decode.int, Some),
  )
  case off, discount_type {
    None, None | Some(_), Some(2) -> decode.success(#(currency, price, off))
    _, _ ->
      decode.failure(
        #(currency, price, off),
        "a discount in percent, of discount_type 2",
      )
  }
}

/// What the offer costs in the currency; a list price of 0 is none.
fn cost(
  prices prices: List(#(Int, Int, Option(Float))),
  currency currency: Int,
  list_price list_price: Int,
) -> CostRow {
  let list_price = case list_price {
    0 -> None
    given -> Some(given)
  }
  case list.find(prices, fn(price) { price.0 == currency }) {
    Ok(#(_, price, off)) -> CostRow(price: Some(price), list: list_price, off:)
    Error(Nil) -> CostRow(price: None, list: list_price, off: None)
  }
}

/// A number with no fraction, however it is written.
fn whole_decoder() -> decode.Decoder(Int) {
  use number <- decode.then(jabbithole_location.number())
  let whole = float.truncate(number)
  case int.to_float(whole) == number {
    True -> decode.success(whole)
    False -> decode.failure(whole, "a whole number")
  }
}

/// A list of two numbers.
fn pair_decoder() -> decode.Decoder(#(Int, Int)) {
  use pair <- decode.then(decode.list(decode.int))
  case pair {
    [first, second] -> decode.success(#(first, second))
    _ -> decode.failure(#(0, 0), "a pair of numbers")
  }
}

/// Replaces every row of the list's source by these, in one transaction.
fn write(
  db db: fn() -> Result(pog.Connection, dev_database.Failure),
  rows rows: Rows,
) -> Result(Nil, Failure) {
  use db <- result.try(db() |> result.map_error(Database))
  dev_database.transaction(db:, deadline_ms: 120_000, work: fn(db) {
    use _ <- result.try(sql.clear_store_catalog(db) |> result.map_error(failed))
    use _ <- result.try(
      sql.insert_store_categories(
        db,
        json.array(rows.categories, category_json),
      )
      |> result.map_error(failed),
    )
    use _ <- result.try(
      sql.insert_store_groups(db, json.array(rows.groups, group_json))
      |> result.map_error(failed),
    )
    sql.insert_store_offers(db, json.array(rows.offers, offer_json))
    |> result.map_error(failed)
    |> result.replace(Nil)
  })
  |> result.map_error(fn(failure) {
    dev_database.error_of(failure:, wrap: Database)
  })
}

fn category_json(row: CategoryRow) -> Json {
  json.object([
    #("category_id", json.int(row.category_id)),
    #("parent_id", json.int(row.parent_id)),
    #("position", json.int(row.position)),
    #("visible", json.bool(row.visible)),
    #("name", json.string(row.name)),
    #("description", json.string(row.description)),
  ])
}

fn group_json(row: GroupRow) -> Json {
  json.object([
    #("group_id", json.int(row.group_id)),
    #("name", json.string(row.name)),
    #("description", json.string(row.description)),
    #("display_flags", json.int(row.display_flags)),
    #("display_info_id", json.int(row.display_info_id)),
    #("category_ids", json.array(row.category_ids, json.int)),
    #("positions", json.array(row.positions, json.int)),
  ])
}

fn offer_json(row: OfferRow) -> Json {
  json.object([
    #("offer_id", json.int(row.offer_id)),
    #("group_id", json.int(row.group_id)),
    #("name", json.string(row.name)),
    #("description", json.string(row.description)),
    #("display_flags", json.int(row.display_flags)),
    #("omnibits", json.nullable(row.omnibits.price, json.int)),
    #("omnibits_list", json.nullable(row.omnibits.list, json.int)),
    #("omnibits_off", json.nullable(row.omnibits.off, json.float)),
    #("protobucks", json.nullable(row.protobucks.price, json.int)),
    #("protobucks_list", json.nullable(row.protobucks.list, json.int)),
    #("protobucks_off", json.nullable(row.protobucks.off, json.float)),
    #("account_item_ids", json.array(row.account_item_ids, json.int)),
    #("counts", json.array(row.counts, json.int)),
  ])
}

fn failed(error error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

fn report(catalog catalog: store_catalog.Catalog, mode mode: Mode) -> String {
  let tiles = list.flatten(catalog.parts)
  let left_out =
    list.map(catalog.left_out, fn(one) {
      "  offer "
      <> int.to_string(one.offer_id)
      <> " left out: AccountItem "
      <> int.to_string(one.account_item_id)
      <> ", "
      <> account_inventory.describe(one.why)
    })
  list.flatten([
    [
      "Categories: " <> int.to_string(list.length(catalog.categories)),
      "Offers read: "
        <> int.to_string(catalog.listed + list.length(catalog.left_out)),
      "Listed: "
        <> int.to_string(catalog.listed)
        <> " offers in "
        <> int.to_string(list.length(tiles))
        <> " tiles, sent in "
        <> int.to_string(list.length(catalog.parts))
        <> " parts",
    ],
    left_out,
    [
      case mode {
        DryRun -> "Dry run: nothing written"
        Write -> "Wrote the list"
      },
    ],
  ])
  |> string.join("\n")
}

fn describe(failure failure: Failure) -> String {
  case failure {
    NoFile ->
      "GENESIS_STORE_CATALOG is not set: it names the file that holds the offer list"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    Malformed(reason:) ->
      "the file is not the offer list: " <> reason <> ": nothing was written"
    Refused(refusals:) ->
      string.join(list.map(refusals, refusal.describe), "\n")
      <> "\nnothing was written"
    TablesUnreadable(error:) ->
      "the client's tables did not load from "
      <> table_folder.path()
      <> ": "
      <> table_store.describe(error)
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    Database(failure:) ->
      dev_database.describe(failure, "replace the store's offers")
  }
}
