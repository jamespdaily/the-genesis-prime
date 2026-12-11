//// The server's one-character answer for one item id, in the alphabet of the add-on's equip
//// string: the digit 2 * IsEquippable + CanEquip, `x` for an id with no Item2 row, and `?` where
//// a prerequisite of the item is one the server does not read.
////
//// ```
//// id ─▶ Item2 row? ─ no ─▶ x
////       │ yes
////       ▼
////       slotted and slot flags ≠ 0 (IsEquippable 0x140417f60)? ─ no ─▶ 0
////       │ yes
////       ▼
////       equip_requirement.check (CanEquip 0x140417fc0 → 0x1403b4710)
////          Wearable ─▶ 3     Refused ─▶ 2     PrerequisiteNotRead ─▶ ?
//// ```
////
//// - **IsEquippable** needs the joined flags to hold 0x400 (`item_property.is_slotted`, which a
////   proxy row, Item2.flags 0x4000, never meets: its joined flags are 0x10004) and slot flags
////   other than 0 (`item_property.equipped_slot_flags`; record word 0x180).
//// - **CanEquip** is IsEquippable and the requirement check passing.
//// - **`x`** is what the add-on writes where `Item.GetDataFromId` is nil (0x140416000): the id has
////   no row. The server writes it for an id the Item2 table lacks.
//// - **`?`** is a cell the server cannot judge: the check reached a prerequisite whose condition
////   it does not read (`equip_requirement.PrerequisiteNotRead`). The add-on never writes it.

import genesis_prime/character/item/equip_requirement.{
  type Wearer, PrerequisiteNotRead, Refused, Wearable,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property

/// The digit of the item id for the wearer: "0", "2" or "3" (never "1": the client's CanEquip
/// needs IsEquippable), "x" for an id with no row, "?" for one the server cannot judge.
pub fn digit_of(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  wearer wearer: Wearer,
) -> String {
  case item2.get(tables:, id: Item2Id(item2_id)) {
    Error(Nil) -> "x"
    Ok(_) ->
      case equippable(tables:, item2_id:) {
        False -> "0"
        True ->
          case
            equip_requirement.check(
              tables:,
              item2_id: Item2Id(item2_id),
              wearer:,
            )
          {
            Ok(Wearable) -> "3"
            Ok(Refused(code: _)) -> "2"
            Ok(PrerequisiteNotRead(prerequisite_type: _)) -> "?"
            Error(error) -> panic as equip_requirement.describe(error:)
          }
      }
  }
}

/// IsEquippable (0x140417f60): the item may take an equipped slot at all, and has slot flags.
fn equippable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Bool {
  let assert Ok(slotted) = item_property.is_slotted(tables:, item2_id:)
    as "the load requires the type, category and family rows of every Item2 row"
  case slotted {
    False -> False
    True -> {
      let assert Ok(slot_flags) =
        item_property.equipped_slot_flags(tables:, item2_id:)
        as "a slotted row has the slot row of its type"
      slot_flags != 0
    }
  }
}
