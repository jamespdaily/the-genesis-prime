//// The unit a drop stands as in the killer's client: a loot pinata, unit type 18, which the
//// client accepts for a pickup only when it is of that type (`0x1403a64f0`). It is drawn where the
//// killed creature's corpse lies (`player_unit.standing`) and its unit id is the drop's loot
//// id, the id the loot window's item names (`opcode.0x7f2`).

import genesis_prime/data/message/unit_create_pinata.{
  type UnitCreatePinata, UnitCreatePinata,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/unit/pinata_look.{type Look}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import gleam/option.{None}

/// Message 0x262 for a pinata of `count` of a loot, as unit `loot_id`, at `place`, with the
/// creature and display `look` names. `loot_type` and `item_id` are the loot record's: 0 and
/// the Item2 row for an item, 2 and the CurrencyType for cash, whose id the client does not read
/// here (`0x140096540`, `0x140456960`): it takes it from the loot notify. The tail
/// has no health, level, stats or properties (the client's type 18 case reads none,
/// `0x140096540`); the factions and the outfit info are open (the
/// schema asks what each should be) and are sent as 0; the world object and socket are 0 and the
/// server's time estimate is 0, which the reader settles.
pub fn create(
  item_id item_id: Int,
  loot_type loot_type: Int,
  count count: Int,
  loot_id loot_id: Int,
  place place: Place,
  look look: Look,
) -> UnitCreatePinata {
  UnitCreatePinata(
    unit_id: loot_id,
    creature_id: look.creature_id,
    item_id:,
    item_count: count,
    loot_type:,
    tail: unit_fields.spawned_tail(
      create_flags: 0,
      health: None,
      level: None,
      interrupt_armor: None,
      base_health: None,
      standing: player_unit.standing(place:),
      faction_id: 0,
      base_faction_id: 0,
      world_object_id: 0,
      world_socket_id: 0,
      display_info_id: look.display_info_id,
      outfit_info_id: 0,
      server_time_estimate_start: 0,
    ),
  )
}
