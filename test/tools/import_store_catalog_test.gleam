//// The import of the store's offer list (`tools/import_store_catalog`) over a database of
//// the test's own, with lists the test made up. Expected values come from these places.
//// - The list's shape: categories (`id`, `parent`, `index`, `visible`, `name`,
////   `description`) and groups (`id`, `name`, `description`, `display_flags`,
////   `display_info`, `categories` as pairs of category and place, `offers`), each offer with
////   `id`, `name`, `description`, `list_premium`, `list_alternative`, `display_flags`,
////   `prices` (`currency`, `price`, and for a discount `discount` and `discount_type`) and
////   `items` as pairs of account item and count. Currency 6 is OmniBits and 11 Protobucks.
//// - The pattern of `tools/import_loot_bags`: one run replaces every row of the list's
////   source in one transaction, a refused file writes nothing, and `--dry-run` writes
////   nothing.

import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/character_tables
import support/content_support
import support/database_support
import support/store_catalog_support as support
import tools/import_store_catalog.{DryRun, Write}
import tools/owned_test

/// A list of one category and one tile with these offers.
fn list_of(offers: List(String)) -> String {
  "{\"categories\":[{\"id\":27,\"parent\":26,\"index\":3,\"visible\":true,\"name\":\"Top\",\"description\":\"First\"}],\"groups\":[{\"id\":1,\"name\":\"Tile\",\"description\":\"Words\",\"display_flags\":8,\"display_info\":0,\"categories\":[[27,4]],\"offers\":["
  <> string.join(offers, ",")
  <> "]}]}"
}

fn offer(id: Int, thing: Int) -> String {
  "{\"id\":"
  <> int.to_string(id)
  <> ",\"name\":\"Offer\",\"description\":\"Words\",\"list_premium\":2560.0,\"list_alternative\":8,\"display_flags\":1,\"prices\":[{\"currency\":11,\"price\":1590.0,\"discount\":37.5,\"discount_type\":2},{\"currency\":6,\"price\":8.0}],\"items\":[["
  <> int.to_string(thing)
  <> ",2]]}"
}

fn file(text: String) -> String {
  let path =
    "/tmp/genesis_store_list_"
    <> int.to_string(int.random(1_000_000_000))
    <> ".json"
  let assert Ok(Nil) = simplifile.write(to: path, contents: text)
    as "the made-up list was written"
  path
}

fn run(
  database database: String,
  text text: String,
  mode mode: import_store_catalog.Mode,
) -> Result(Int, import_store_catalog.Failure) {
  let path = file(text)
  let result =
    import_store_catalog.run(
      file: Ok(path),
      tables: fn() { Ok(character_tables.content_tables()) },
      db: fn() { Ok(content_support.connect(database:)) },
      mode:,
    )
  let assert Ok(Nil) = simplifile.delete(path) as "the made-up list was removed"
  case result {
    Ok(catalog) -> Ok(catalog.listed)
    Error(failure) -> Error(failure)
  }
}

/// The offers in the database as `id:price:list` of OmniBits and Protobucks, in order.
fn stored(database: String) -> List(String) {
  content_support.psql(
    database:,
    sql: "select concat_ws(':', offer_id, omnibits, omnibits_list, protobucks, protobucks_list, protobucks_off, account_item_ids, counts, source) from store_offer order by offer_id",
  )
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
}

fn row(id: Int) -> String {
  int.to_string(id) <> ":8:8:1590:2560:37.5:{28}:{2}:reported_retail_record"
}

pub fn the_import_replaces_the_whole_list_or_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let thing = support.item_thing
  let first = list_of([offer(10, thing), offer(11, thing)])
  assert run(database:, text: first, mode: DryRun) == Ok(2)
  assert stored(database) == [] as "a dry run writes nothing"
  assert run(database:, text: first, mode: Write) == Ok(2)
  assert stored(database) == [row(10), row(11)]
  assert content_support.psql(
      database:,
      sql: "select concat_ws(':', category_ids, positions) from store_group",
    )
    == "{27}:{4}"
  // A second run replaces the whole list.
  assert run(database:, text: list_of([offer(12, thing)]), mode: Write) == Ok(1)
  assert stored(database) == [row(12)]
  // A list the check refuses, a file that is not the list, and a write that breaks off after
  // its delete (two offers of one id) each leave the rows.
  let assert Error(import_store_catalog.Refused(..)) =
    run(database:, text: list_of([offer(13, 999_999)]), mode: Write)
    as "a thing the client lacks is refused"
  let assert Error(import_store_catalog.Malformed(..)) =
    run(database:, text: "{\"categories\":[]}", mode: Write)
    as "a file with no groups is not the list"
  let assert Error(import_store_catalog.Database(..)) =
    run(
      database:,
      text: list_of([offer(14, thing), offer(14, thing)]),
      mode: Write,
    )
    as "the database refuses one id twice"
  assert stored(database) == [row(12)]
}

pub fn the_import_without_its_file_variable_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert import_store_catalog.run(
      file: Error(Nil),
      tables: fn() { panic as "no table is read with no file named" },
      db: fn() { panic as "no database is opened with no file named" },
      mode: Write,
    )
    == Error(import_store_catalog.NoFile)
}
