//// The vendor content tables (`vendor` and `vendor_item`, migration 0023) through the
//// content load, run on databases of the test's own. Expected values come from these
//// places.
//// - The seven vendors and their 150 stock rows are Jabbithole's npc pages (version
////   "launch", Sells tab), the one record of vendor stock: the client's tables hold none
////   (`vendor.stock_gap`). The counts are the committed rows'; Supplier Ingavak
////   (Creature2 28739) sells the 21 items of list A that are not stand-ins, in the order its page gives them.
//// - Issue 2101: an Item2 row with flags 0x4000 is a stand-in, which the client calls deprecated
////   (`Item:IsDeprecated` 0x14041ca70) and so never equips; the load leaves such a row out of
////   a vendor's stock, and a vendor left with no stock stays a vendor with an empty window.
//// - A row the client's tables lack stops the load, naming the table, the row and the
////   rule: AddVendorItem drops an item whose Item2 row is missing (`0x14047aba0`), and
////   CLAUDE.md fails the load on a missing row.

import genesis_prime/character/vendor/vendor
import genesis_prime/data/content/refusal.{Refusal}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/root/content/content
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/shared/item/item_property
import gleam/list
import support/character_tables
import support/content_support
import support/database_support
import support/vendor_support
import tools/owned_test

pub fn the_load_puts_each_vendors_stock_in_its_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let vendors = content_vendor.vendors(key:)
  let creatures = vendor.creatures(vendors:)
  assert list.length(creatures) == 7 as "seven creatures sell"
  let assert Ok(ingavak) =
    vendor.get(vendors:, creature_id: id.Creature2Id(28_739))
    as "Supplier Ingavak sells"
  assert list.length(ingavak.items) == 21
  assert list.map(ingavak.items, fn(stocked) {
      let Item2Id(item) = stocked.item_id
      #(stocked.position, item)
    })
    == list.index_map(vendor_support.ingavaks_items, fn(item, index) {
      #(index + 1, item)
    })
    |> list.filter(fn(placed) { placed.1 != 12_078 })
    as "list A, each item at its place on the page, but for the stand-in 12078 at place 1"
  let stocked =
    list.fold(creatures, 0, fn(total, creature_id) {
      let assert Ok(each) = vendor.get(vendors:, creature_id:)
      total + list.length(each.items)
    })
  assert stocked == 147
    as "the seven pages' rows: 21 each, the three pages of 22 having lost the stand-in 12078 at place 1"
}

pub fn a_vendor_row_the_tables_refuse_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into vendor (creature_id, source) values (200001, 'server_choice')",
  )
  content_support.change(
    database:,
    sql: "insert into vendor_item (creature_id, position, item_id, source) values (28739, 23, 4000000, 'server_choice')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a row the tables refuse stops the start"
  assert refusals
    == [
      Refusal(
        table: "vendor",
        row: refusal.RowId(200_001),
        rule: "Creature2 200001 has no row in the client's table",
      ),
      Refusal(
        table: "vendor_item",
        row: refusal.RowName("28739/23"),
        rule: "Item2 4000000 has no row in the client's table",
      ),
    ]
    as "each refused row is named by its table and row, with the rule"
}

pub fn loaded_vendor_rows_hold_no_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // A vendor row of its own whose only item is the stand-in 12078.
  content_support.change(
    database:,
    sql: "insert into vendor (creature_id, source) values (10125, 'server_choice');
insert into vendor_item (creature_id, position, item_id, source) values (10125, 1, 12078, 'server_choice')",
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "stand-in rows are left out, not refused"
  let vendors = content_vendor.vendors(key:)
  let tables = character_tables.content_tables()
  let held =
    list.flat_map(vendor.creatures(vendors:), fn(creature_id) {
      let assert Ok(each) = vendor.get(vendors:, creature_id:)
      list.filter_map(each.items, fn(stocked) {
        case item_property.stand_in(tables:, item: stocked.item_id) {
          True -> Ok(#(creature_id, stocked.item_id))
          False -> Error(Nil)
        }
      })
    })
  assert held == []
    as "no loaded stock row is an item whose Item2 flags have 0x4000, as Supplier Ingavak's list A held 12078"
  let assert Ok(alone) =
    vendor.get(vendors:, creature_id: id.Creature2Id(10_125))
    as "a vendor whose only item was a stand-in is still a vendor"
  assert alone.items == [] as "with an empty window"
}
