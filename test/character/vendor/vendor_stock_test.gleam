//// The load's bound on a vendor's stock: what one 0x90B carries inside a wrapper
//// (`opcode.0x90b`, `encrypted_frame.largest_inner_body`). The item's 475 bits and
//// the message's 163 are the schema's `vendor_item` and `vendor_items`, so 2,206 items
//// make 131,002 bytes and 2,207 make 131,061, against 131,058. Item2 14838 is one of
//// Supplier Ingavak's (Creature2 28739) and 12078 is a deprecated item, which a load
//// leaves out of the stock; both are rows of the committed tables.

import genesis_prime/character/character_frame
import genesis_prime/character/vendor/vendor.{
  type ItemRow, type Vendors, ItemRow, VendorRow,
}
import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/id
import genesis_prime/platform/socket/encrypted_frame
import gleam/list
import gleam/result
import support/character_tables
import support/game_connection_support as connection_support
import support/number_support
import tools/owned_test

/// `count` rows of Supplier Ingavak's stock of one item, at positions 1 up.
fn stock(count count: Int) -> List(ItemRow) {
  list.map(number_support.counting(from: 1, count:), fn(position) {
    ItemRow(28_739, position, 14_838)
  })
}

fn load(items items: List(ItemRow)) -> Result(Vendors, List(Refusal)) {
  vendor.select(
    vendors: [VendorRow(28_739, 1.0, 1.0)],
    items:,
    tables: character_tables.shared(),
  )
}

pub fn a_vendor_stock_past_what_one_vendor_message_holds_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(vendors) = load([ItemRow(28_739, 2207, 12_078), ..stock(2206)])
    as "2,206 items fit, and a deprecated item is not one of them"
  let assert Ok(ingavak) =
    vendor.get(vendors:, creature_id: id.Creature2Id(28_739))
    as "the vendor row is the one selected"
  assert list.length(ingavak.items) == 2206
  assert result.is_ok(encrypted_frame.wrap(
    wrapper: encrypted_frame.GameWrapper,
    inner: character_frame.vendor_items_frame(unit_id: 40, vendor: ingavak),
    cipher: connection_support.keyed(),
  ))
    as "the largest stock the load takes wraps"
  let assert Error([Refusal(table: "vendor_item", row: RowId(28_739), ..)]) =
    load(stock(2207))
    as "one item more is refused, naming the table and the creature"
  Nil
}
