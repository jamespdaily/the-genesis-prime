//// The server's one-character answer for one item id, in the alphabet of the add-on's equip
//// string: the digit 2 * IsEquippable + CanEquip, `x` for an id with no Item2 row, and `?` where
//// a prerequisite of the item is one the server does not read.

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/data/table/loader/store as table_store

/// The character for the id.
pub fn digit_of(
  tables _tables: table_store.Tables,
  item2_id _item2_id: Int,
  wearer _wearer: Wearer,
) -> String {
  panic as "the server's digit is not built yet"
}
