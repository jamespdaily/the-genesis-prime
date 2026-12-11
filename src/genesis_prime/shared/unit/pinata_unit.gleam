//// The unit a drop stands as in the killer's client: a loot pinata, unit type 18, which the
//// client accepts for a pickup only when it is of that type (`0x1403a64f0`). It is drawn where the
//// killed creature's corpse lies (`player_unit.standing`) and its unit id is the drop's loot
//// id, the id the loot window's item names (`opcode.0x7f2`).

import genesis_prime/data/message/unit_create_pinata.{type UnitCreatePinata}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/world/start_place.{type Place}

/// Message 0x262 for a pinata of `count` of the item, as unit `loot_id`, at `place`.
pub fn create(
  item2_id _item2_id: Item2Id,
  count _count: Int,
  loot_id _loot_id: Int,
  place _place: Place,
) -> UnitCreatePinata {
  panic as "stub: the pickup unit is not built yet"
}
