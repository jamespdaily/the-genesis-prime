//// The vendor import's writes (`tools/retail_vendor_import`) over a database of the test's
//// own, planted with spawn rows. Expected values come from these places.
//// - The import replaces the rows it owns in one transaction, as `tools/import_loot_bags`
////   does: `vendor_item` rows of `retail_record`, and `vendor` rows of `retail_record` (a
////   retail list) and `client` (a marked vendor with no list). A refused read, a refused
////   file and a dry run write nothing (`tools/retail_vendor_import`'s header).
//// - The migrated database holds seven vendors of source `server_choice` with their retail
////   items (`priv/migrations/0023_vendor.sql`).
//// - The creatures and items are rows of the client's committed tables; 12078 is deprecated
////   (Item2.flags 0x4000), which the content load leaves out of a stock.

import genesis_prime/character/vendor/vendor
import genesis_prime/data/kind/creation_type
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/root/content/vendor as content_vendor
import gleam/int
import gleam/list
import support/character_tables
import support/content_support
import support/database_support
import support/retail_drops_support.{Barter, Coin, Sold, Written} as support
import tools/dev_database
import tools/jabbithole_page
import tools/owned_test
import tools/retail_creature_vendor.{Creature, NotAVendor, Shop}
import tools/retail_drop_import.{DryRun, Write}
import tools/retail_vendor_import

/// Supply Officer Windward, a `server_choice` vendor of the migrations.
const windward = 11_705

/// The creature that takes a list and the marked one that takes none.
const ann = 1939

const cid = 3107

fn context() -> retail_creature_vendor.Inputs {
  retail_creature_vendor.Inputs(
    pages: [],
    creatures: [
      creature(id: windward, name: "Windward", mark: NotAVendor),
      creature(id: ann, name: "Ann", mark: NotAVendor),
      creature(id: cid, name: "Cid", mark: Shop),
    ],
    geography: support.geography(),
    tables: character_tables.shared(),
  )
}

/// A creature with no window of its own.
fn creature(
  id id: Int,
  name name: String,
  mark mark: retail_creature_vendor.Mark,
) -> retail_creature_vendor.Creature {
  Creature(
    id:,
    name:,
    mark:,
    activation_flags: 0,
    creation_type: creation_type.NonPlayer,
  )
}

fn planted() -> String {
  let database = database_support.new_database(on: database_support.shared())
  support.plant_spawns(database:, spawns: [
    #(windward, 0, 100),
    #(ann, 0, 100),
    #(cid, 0, 100),
  ])
  database
}

fn sells(name name: String, rows rows: List(support.Sold)) -> support.Page {
  support.Page(..support.page(name:), sells: rows)
}

fn coin(item: Int) -> support.Sold {
  Sold(item:, cost: Coin(copper: 100))
}

/// Ann's page: two rows the import writes, one of another currency and one bartered, then a
/// deprecated item.
fn anns_page() -> support.Page {
  sells(name: "Ann", rows: [
    coin(12_044),
    Sold(item: 14_838, cost: Written(text: "Renown x 5")),
    coin(20_791),
    Sold(item: 13_176, cost: Barter(item: 1039)),
    coin(12_078),
  ])
}

fn run(
  database database: String,
  pages pages: List(support.Page),
  mode mode: retail_drop_import.Mode,
) -> Result(retail_vendor_import.Done, retail_vendor_import.Failure) {
  retail_vendor_import.run(
    db: content_support.connect(database:),
    text: support.file(pages:),
    context: context(),
    mode:,
  )
}

/// Every row of both tables, as text.
fn tables_of(database database: String) -> #(String, String) {
  #(
    content_support.psql(
      database:,
      sql: "select creature_id, source, buy_multiplier, sell_multiplier from vendor order by creature_id",
    ),
    content_support.psql(
      database:,
      sql: "select creature_id, position, item_id, source from vendor_item order by creature_id, position",
    ),
  )
}

fn items_of(database database: String, creature_id creature_id: Int) -> String {
  content_support.psql(
    database:,
    sql: "select position || ':' || item_id || ':' || source from vendor_item where creature_id = "
      <> int.to_string(creature_id)
      <> " order by position",
  )
}

fn source_of(
  database database: String,
  creature_id creature_id: Int,
) -> String {
  content_support.psql(
    database:,
    sql: "select source from vendor where creature_id = "
      <> int.to_string(creature_id),
  )
}

const accept = Write(accept_smaller: True)

pub fn a_sells_row_naming_an_item_the_client_lacks_refuses_the_whole_run_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let before = tables_of(database:)
  let page = sells(name: "Ann", rows: [coin(12_044), coin(999_999_999)])
  let assert Error(retail_vendor_import.ItemRefused(retail_creature_vendor.UnknownItem(
    item2_id: 999_999_999,
    ..,
  ))) = run(database:, pages: [page], mode: accept)
    as "the run is refused, naming the item"
  assert tables_of(database:) == before as "nothing was written"
}

pub fn the_vendor_import_marks_its_rows_by_source_and_a_second_run_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let assert Ok(first) = run(database:, pages: [anns_page()], mode: accept)
    as "the first run finishes"
  assert first.items == 3 as "three rows are written"
  assert source_of(database:, creature_id: ann) == "retail_record"
    as "a vendor with a retail list"
  assert source_of(database:, creature_id: cid) == "client"
    as "a marked vendor with no list"
  assert items_of(database:, creature_id: ann)
    == "1:12044:retail_record\n3:20791:retail_record\n5:12078:retail_record"
    as "each row at its place on the page"
  assert items_of(database:, creature_id: cid) == "" as "an empty window"
  let after_first = tables_of(database:)
  let assert Ok(_) =
    run(database:, pages: [anns_page()], mode: Write(accept_smaller: False))
    as "the second run finishes"
  assert tables_of(database:) == after_first as "and leaves the same rows"
}

pub fn the_vendor_import_keeps_a_vendor_row_of_another_source_and_replaces_its_retail_items_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  content_support.change(
    database:,
    sql: "insert into vendor (creature_id, buy_multiplier, sell_multiplier, source) values (4064, 2.0, 1.0, 'game_master')",
  )
  content_support.change(
    database:,
    sql: "insert into vendor_item (creature_id, position, item_id, source) values (4064, 1, 14838, 'game_master')",
  )
  content_support.change(
    database:,
    sql: "update vendor set buy_multiplier = 1.5, sell_multiplier = 0.5 where creature_id = "
      <> int.to_string(windward),
  )
  let kept = fn() {
    content_support.psql(
      database:,
      sql: "select vendor::text from vendor where creature_id in (4064, "
        <> int.to_string(windward)
        <> ") order by creature_id",
    )
  }
  let before = kept()
  let page = sells(name: "Windward", rows: [coin(14_838), coin(12_044)])
  let assert Ok(_) = run(database:, pages: [page], mode: accept)
    as "the run finishes"
  let assert Ok(_) = run(database:, pages: [page], mode: accept)
    as "and so does a second"
  assert kept() == before
    as "both kept vendor rows are as they were, multipliers included"
  assert source_of(database:, creature_id: windward) == "server_choice"
    as "the migration's vendor row stays"
  assert items_of(database:, creature_id: windward)
    == "1:14838:retail_record\n2:12044:retail_record"
    as "its retail items are the page's"
  assert source_of(database:, creature_id: 4064) == "game_master"
    && items_of(database:, creature_id: 4064) == "1:14838:game_master"
    as "a vendor of another source is not touched"
}

pub fn a_refused_read_or_a_failed_vendor_write_leaves_both_vendor_tables_as_they_were_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  content_support.change(
    database:,
    sql: "insert into vendor (creature_id, source) values (1939, 'game_master')",
  )
  content_support.change(
    database:,
    sql: "insert into vendor_item (creature_id, position, item_id, source) values (1939, 1, 14838, 'game_master')",
  )
  let before = tables_of(database:)
  let active =
    content_support.count(
      database:,
      sql: "select count(*) from vendor_item where source = 'retail_record'",
    )
  // a line that is not JSON
  let assert Error(retail_vendor_import.RecordRefused(jabbithole_page.Refusal(
    line: 2,
    ..,
  ))) =
    retail_vendor_import.run(
      db: content_support.connect(database:),
      text: support.file(pages: [anns_page()]) <> "{\n",
      context: context(),
      mode: accept,
    )
    as "the file is refused, naming its line"
  // a read under half of the active rows
  let small = sells(name: "Windward", rows: [coin(14_838)])
  let assert Error(retail_vendor_import.ReadTooSmall(writing: 1, active: read)) =
    run(database:, pages: [small], mode: Write(accept_smaller: False))
    as "one row against the migration's"
  assert read == active
  // no list at all
  let assert Error(retail_vendor_import.ReadTooSmall(writing: 0, ..)) =
    run(database:, pages: [], mode: Write(accept_smaller: False))
    as "an empty read is refused"
  // a failure after the delete: another source holds Ann's first position
  let assert Error(retail_vendor_import.Database(dev_database.Refused(
    constraint: "vendor_item_pkey",
  ))) = run(database:, pages: [anns_page()], mode: accept)
    as "the insert of Ann's first row is refused by the table"
  assert tables_of(database:) == before as "neither table changed"
}

pub fn a_dry_run_of_the_vendor_import_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let before = tables_of(database:)
  let assert Ok(done) = run(database:, pages: [anns_page()], mode: DryRun)
    as "a dry run finishes, whatever the size of the read"
  assert done.items == 3 && done.vendors == 2
    as "it counts Ann's rows and Ann's and Cid's vendor rows"
  assert tables_of(database:) == before as "and writes nothing"
}

pub fn the_content_load_takes_every_row_the_vendor_import_writes_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = planted()
  let assert Ok(_) = run(database:, pages: [anns_page()], mode: accept)
    as "the run finishes"
  // the planted spawns are the import's input only: their places are not the client's
  content_support.change(database:, sql: "delete from spawn where world_id = 1")
  let #(loaded, key) = content_support.load(database:)
  let assert Ok(Nil) = loaded as "the load takes the imported rows"
  let vendors = content_vendor.vendors(key:)
  let assert Ok(anns) = vendor.get(vendors:, creature_id: Creature2Id(ann))
    as "Ann is a vendor"
  assert list.map(anns.items, fn(item) { #(item.position, item.item_id) })
    == [#(1, Item2Id(12_044)), #(3, Item2Id(20_791))]
    as "every written row is stocked but the deprecated one"
  let assert Ok(cids) = vendor.get(vendors:, creature_id: Creature2Id(cid))
    as "Cid is a vendor"
  assert cids.items == [] as "with an empty window"
}
