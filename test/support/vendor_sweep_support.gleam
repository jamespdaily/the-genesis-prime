//// The vendor sweep on a whole server: a character of the faction a vendor is friendly to stands
//// beside the vendor on a server of its own whose vendors are read from the migrated database,
//// and the sweep (`bots/vendor_sweep`) opens its window and buys and sells each item it lists.
//// The seven vendors are swept once and kept for the run's other tests.

import bots/vendor_sweep
import bots/vendor_sweep/expect.{type Expected}
import bots/vendor_sweep/gate
import genesis_prime/character/character_frame
import genesis_prime/character/vendor/vendor.{type ItemRow, type Stocked}
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/buyback_added
import genesis_prime/data/message/buyback_entry.{type BuybackEntry}
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/shared_item
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/buyback
import support/loadout_support

/// The credits a character holds when it starts: far more than the dearest item costs.
pub const ample_credits = 100_000

/// What one vendor's sweep gave.
pub type VendorRun {
  VendorRun(
    creature_id: Int,
    /// The Creature2 row's faction.
    vendor_faction: Int,
    /// The faction of the character that stood by the vendor.
    player_faction: Int,
    credits: Int,
    expected: List(Expected),
    stock: List(Stocked),
    rows: List(vendor_sweep.Row),
    /// The Buyback list (0xBC) the window sent when it was opened again after the sweep.
    buyback: List(BuybackEntry),
  )
}

/// Every `vendor_item` row the migrations insert, in creature and position order, read from a
/// migrated database.
pub fn item_rows() -> List(ItemRow) {
  panic as "the vendor sweep's support is not built"
}

/// The expectation of every `vendor_item` row, from the client's raw rows.
pub fn expectations() -> List(Expected) {
  panic as "the vendor sweep's support is not built"
}

/// The Exile faction friendly to a vendor of the Exile (171), the Dominion's (166) to a vendor
/// of the Dominion (170): the faction of the character that stands by the vendor.
pub fn friendly_faction(vendor_faction _vendor_faction: Int) -> Int {
  panic as "the vendor sweep's support is not built"
}

/// One vendor swept by a character of this faction holding these credits, on a server and a
/// database of their own.
pub fn run_vendor(
  creature_id _creature_id: Int,
  player_faction _player_faction: Int,
  credits _credits: Int,
) -> VendorRun {
  panic as "the vendor sweep's support is not built"
}

/// The seven vendors, each swept by a character of the faction it is friendly to with ample
/// credits, made once for the run.
pub fn run_of_all() -> List(VendorRun) {
  panic as "the vendor sweep's support is not built"
}

/// The run as the gate reads it: the vendors it seated and a line for each stock row.
pub fn gate_run(runs _runs: List(VendorRun)) -> gate.Run {
  panic as "the vendor sweep's support is not built"
}

/// A 0x919 that sets the credits to `total`.
pub fn credits_frame(total total: Int) -> Frame {
  let assert Ok(body) =
    currency_changed.encode(currency_changed.CurrencyChanged(
      kind: 0,
      total:,
      field_3: 0,
      field_4: 0,
    ))
    as "0x919 encodes"
  Frame(message_id: currency_changed.message_id, body:)
}

/// A 0x106 with the code.
pub fn error_frame(code code: Int) -> Frame {
  character_frame.generic_error_frame(code:)
}

/// A 0x111 that adds a stack of the item in the first bag slot, as a vendor's sale of it does.
pub fn added_frame(item2_id item2_id: Int, count count: Int) -> Frame {
  loadout_support.added_for(
    item: shared_item.SharedItem(
      ..loadout_support.item(location: 0, index: 0, id: item2_id),
      stack_count: count,
    ),
    reason: 49,
  )
}

/// A 0xBA that adds one stack of the item to the Buyback list, sold for `amount` credits.
pub fn buyback_frame(
  item2_id item2_id: Int,
  quantity quantity: Int,
  amount amount: Int,
) -> Frame {
  let assert Ok(body) =
    buyback_added.encode(
      buyback_added.BuybackAdded(
        entry: vendor_sale.buyback_entry_message(entry: buyback.BuybackEntry(
          buyback_id: 1,
          item2_id: Item2Id(item2_id),
          quantity:,
          words: store.plain_words,
          currency_type_id: 1,
          amount:,
        )),
      ),
    )
    as "0xBA encodes"
  Frame(message_id: buyback_added.message_id, body:)
}
