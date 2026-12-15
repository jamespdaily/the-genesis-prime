//// The bits a move adds to a held item's flags byte (`genesis_prime/character/item/item_flags`).
//// Expected values come from these places.
//// - `0x1403c17d0.equip_confirm`: the client's move sender asks to confirm an equip when the
////   destination is a worn slot, the item's row binds on equip and the item is not soulbound
////   (bit 0 of its flags byte), and sends the move only after; the client never sets the bit.
//// - `0x14056a3f0`: IsSoulbound, the item's flags bit 0 for a bindable row.
//// - `opcode.0x111.shared_item_unnamed`: bit 3 of the byte is no refund; `0x1403c17d0`: the
////   client's confirm of a move to location 0, 8 or 9 names the refund the move forfeits, and
////   `0x1403d8bc0` reads the refund as closed once bit 3 is set (`opcode.0x567` tells the client).
//// - The wearable row is the Novice chest piece of the Engineer of the tests, its bindFlags
////   changed to the case's.

import character/item/item_flags_support
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_flags
import genesis_prime/data/message/item_flags_changed.{ItemFlagsChanged}
import genesis_prime/platform/store/store.{ItemMove, ItemPlace}
import genesis_prime/shared/item/item_property
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import tools/owned_test

const worn = ItemPlace(location: 0, bag_index: 0)

const bag = ItemPlace(location: 1, bag_index: 3)

const bank = ItemPlace(location: 2, bag_index: 0)

pub fn a_move_sets_the_soulbound_bit_only_onto_a_worn_place_of_a_bind_on_equip_item_test() -> Nil {
  use <- owned_test.run(20_000)
  let row = item_flags_support.chest()
  // The row's bindFlags, the byte the item holds, where it goes, and the bits the move adds.
  let cases = [
    #("bind on equip, unbound, to a worn slot", 16, 0, worn, Ok(1)),
    #("bind on equip, unbound, to the inventory", 16, 0, bag, Ok(0)),
    #("bind on equip, unbound, to the bank", 16, 0, bank, Ok(0)),
    #(
      "bind on equip, soulbound, to a worn slot: the bit is held",
      16,
      1,
      worn,
      Ok(0),
    ),
    #("bind on equip, soulbound, to the inventory", 16, 1, bag, Ok(0)),
    #("bind on pickup, unbound, to a worn slot", 8, 0, worn, Ok(0)),
    #("no bind flags, unbound, to a worn slot", 0, 0, worn, Ok(0)),
    #(
      "bind on equip holding only no refund: the missing bit",
      16,
      8,
      worn,
      Ok(1),
    ),
  ]
  list.each(cases, fn(case_) {
    let #(why, bind_flags, held, to, expected) = case_
    use tables <- item_flags_support.with_bind_flags(
      item2_id: row,
      bind_flags:,
      flags: None,
    )
    let item =
      item_flags_support.held_with(
        guid: 1,
        item2: row,
        location: 1,
        bag_index: 0,
        item_flags: held,
      )
    assert item_flags.set_by_move(tables:, item:, to:, now_unix_ms: 0)
      == expected
      as why
  })
  let missing =
    item_flags_support.held_with(
      guid: 1,
      item2: 999_999_999,
      location: 1,
      bag_index: 0,
      item_flags: 0,
    )
  assert item_flags.set_by_move(
      tables: fixture_tables.shared(),
      item: missing,
      to: worn,
      now_unix_ms: 0,
    )
    == Error(item_property.NoRow(table: "Item2", id: 999_999_999))
    as "a row the tables lack is an error"
}

/// An item that holds a refund, a worn move sets bit 3 (no refund, 8) and writes a 0x567
/// with the whole byte (`0x1403c17d0`: the client confirms the forfeit for a move to
/// location 0, 8 or 9; `0x1403d8bc0`: bit 3 closes the refund; `opcode.0x567`).
pub fn equipping_a_refundable_stack_sets_bit_3_and_sends_0x567_test() -> Nil {
  use <- owned_test.run(30_000)
  let row = item_flags_support.chest()
  let now = 1000
  let at = fn(location) { ItemPlace(location:, bag_index: 0) }
  // #(why, the row's bindFlags, the byte held, the end of the refund (none: no refund),
  // where the item goes, the bits the move adds)
  let cases = [
    #("an open refund, to the worn slots", 0, 0, Some(now + 1), at(0), Ok(8)),
    #("an open refund, to location 8", 0, 0, Some(now + 1), at(8), Ok(8)),
    #("an open refund, to location 9", 0, 0, Some(now + 1), at(9), Ok(8)),
    #("an open refund, to the inventory", 0, 0, Some(now + 1), at(1), Ok(0)),
    #("an open refund, to the bank", 0, 0, Some(now + 1), at(2), Ok(0)),
    #(
      "an open refund and bind on equip add both bits",
      16,
      0,
      Some(now + 1),
      at(0),
      Ok(9),
    ),
    #(
      "an open refund on a soulbound item adds the one",
      16,
      1,
      Some(now + 1),
      at(0),
      Ok(8),
    ),
    #("bit 3 already held adds nothing", 0, 8, Some(now + 1), at(0), Ok(0)),
    #("a refund that ends now is closed", 0, 0, Some(now), at(0), Ok(0)),
    #("no refund", 0, 0, None, at(0), Ok(0)),
  ]
  list.each(cases, fn(case_) {
    let #(why, bind_flags, held, until, to, expected) = case_
    use tables <- item_flags_support.with_bind_flags(
      item2_id: row,
      bind_flags:,
      flags: None,
    )
    let item =
      item_flags_support.held_with(
        guid: 8,
        item2: row,
        location: 1,
        bag_index: 0,
        item_flags: held,
      )
    let item = case until {
      Some(until) -> item_flags_support.refunding(item:, until:)
      None -> item
    }
    assert item_flags.set_by_move(tables:, item:, to:, now_unix_ms: now)
      == expected
      as why
  })
  // The rule's whole move: the equip asks for bit 3 and the answer writes the 0x567.
  use tables <- item_flags_support.with_bind_flags(
    item2_id: row,
    bind_flags: 0,
    flags: None,
  )
  let items = [
    item_flags_support.refunding(
      item: item_flags_support.held_with(
        guid: 8,
        item2: row,
        location: 1,
        bag_index: 0,
        item_flags: 0,
      ),
      until: now + 1,
    ),
  ]
  let equipped =
    item_flags_support.asking(items:, tables:, from: #(1, 0), to: #(0, 0))
  assert item_flags_support.moves_of(equipped)
    == [
      ItemMove(
        item_guid: 8,
        from: ItemPlace(1, 0),
        to: ItemPlace(0, 0),
        flags_set: 8,
      ),
    ]
    as "the equip asks the store to set bit 3"
  let #(worn, effects) =
    inventory.answered(
      items:,
      moving: equipped,
      answer: store.ItemsSaved,
      now_unix_ms: now,
    )
  assert item_flags_support.flags_of(items: worn, guid: 8) == 8
    as "the held item holds the bit"
  assert item_flags_support.frame_ids(effects) == [0x0569, 0x0567]
    as "opcode.0x569 then the 0x567 that closes the refund"
  let assert [_, flags] = item_flags_support.sent(effects)
  assert item_flags_changed.decode(flags.body)
    == Ok(ItemFlagsChanged(item_guid: 8, item_flags: 8))
    as "opcode.0x567 carries the whole byte"
  let kept =
    item_flags_support.asking(items:, tables:, from: #(1, 0), to: #(1, 5))
  assert item_flags_support.moves_of(kept)
    == [
      ItemMove(
        item_guid: 8,
        from: ItemPlace(1, 0),
        to: ItemPlace(1, 5),
        flags_set: 0,
      ),
    ]
    as "a move inside the inventory keeps the refund"
}
