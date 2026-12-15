//// The flags byte of a held item, as the client reads it with the item (0x111's shared
//// item record, 0x567): a held item's bits and the bits a move sets.
////
//// ```
//// a move to a place -> set_by_move(tables, item, to) -> the bits the move adds
//// ```
////
//// - Bit 0 is soulbound: the client binds nothing itself and asks to confirm an equip of
////   a bind-on-equip item that is not soulbound (`0x1403c17d0.equip_confirm`); a row it
////   shows bound whatever the byte holds needs no bit (`0x14056a3f0`).
//// - Bit 3 is no refund (`opcode.0x567`). The client's move sender asks to forfeit an open
////   refund when an item moves to location 0, 8 or 9 (`0x1403c17d0`: it asks while the
////   remaining time of `0x1403d8bc0` is not 0), so a move to the worn slots adds it while the
////   item's refund is open; a move to the inventory or the bank keeps the refund.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem, type ItemPlace}
import genesis_prime/shared/item/item_property.{type ItemPropertyError}
import genesis_prime/shared/item/item_refund
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result

/// Bit 0: the item is bound to its owner (`opcode.0x111.shared_item_unnamed`).
const soulbound = 1

/// The location of the worn slots. The client's confirm tests locations 0, 8 and 9
/// (`0x1403c17d0.equip_confirm`); the move check refuses a move to any place from 3 to 99,
/// so only 0 is reached.
const equipped_location = 0

/// The locations the client's move sender asks to confirm for: it names the soulbound and the
/// refund the move forfeits (`0x1403c17d0`).
const confirming_locations = [0, 8, 9]

/// Whether the byte holds the soulbound bit.
fn is_soulbound(item_flags item_flags: Int) -> Bool {
  int.bitwise_and(item_flags, soulbound) != 0
}

/// The bits a move of the item to `to` adds to its flags byte, none it already holds: the
/// soulbound bit when the place is a worn slot and the item's row binds on equip, as the
/// client's move sender asks for it (`0x1403c17d0.equip_confirm`), and the no-refund bit when
/// the place is location 0, 8 or 9 and the item's refund is open at `now_unix_ms`
/// (`0x1403c17d0`); 0 for any other place and any other item. Only a missing row is an error.
pub fn set_by_move(
  tables tables: table_store.Tables,
  item item: HeldItem,
  to to: ItemPlace,
  now_unix_ms now_unix_ms: Int,
) -> Result(Int, ItemPropertyError) {
  let forfeit = case
    list.contains(confirming_locations, to.location),
    item_refund.open(words: item.words, now_unix_ms:)
  {
    True, Some(_) -> item_refund.no_refund_bit
    _, _ -> 0
  }
  case to.location == equipped_location {
    False -> Ok(forfeit)
    True ->
      item_property.binds_on_equip(tables:, item2_id: item.item2_id.value)
      |> result.map(fn(binds) {
        case binds && !is_soulbound(item_flags: item.words.item_flags) {
          True -> soulbound + forfeit
          False -> forfeit
        }
      })
  }
}
