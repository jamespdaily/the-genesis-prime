//// The pickup unit a drop stands as (`genesis_prime/shared/unit/pinata_unit`), message 0x262
//// of unit type 18. Expected values come from these places.
//// - The icon model of the unit is loaded only from the 17-bit display id of the message
////   (writer 0x140467f50, through SetUnitDisplayInfo 0x14047c210), and the toss 0x14045f080 reads
////   that model with no null check: a pickup unit sent with display 0 crashes the client at
////   WildStar64+0x45ff52.
//// - The client's chooser 0x1403da850 gives Item2 7439 the creature 29195 (LootPinataInfo row 82,
////   the item's type 237), and Creature2 29195's group gives the display 26493.
//// - The unit's id is the drop's loot id, the item and count are the drop's (`opcode.0x7f2`,
////   `0x140096540`), the unit stands where the corpse lies (`player_unit.standing`), and the loot
////   type 0 is an item.
//// - The factions are open: the creature rows say 219 for every chest creature, which no trace
////   shows the client reads for a pickup unit, so 0 is sent (schema.toml's `tail` text).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_pinata
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/shared/unit/pinata_look.{Item, Look}
import genesis_prime/shared/unit/pinata_unit
import genesis_prime/shared/unit/player_unit
import support/fixture_tables
import support/place_support
import tools/owned_test

pub fn a_pickup_unit_for_item_7439_names_creature_29195_and_display_26493_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let look = pinata_look.choose(tables:, loot: Item(Item2Id(7439)))
  let message =
    pinata_unit.create(
      item_id: 7439,
      loot_type: 0,
      count: 1,
      loot_id: 0xC000_0001,
      place: place_support.live_character_place(),
      look:,
    )
  assert message.creature_id == 29_195
    as "0x1403da850: LootPinataInfo row 82 names type 237, which is Item2 7439's type"
  assert message.tail.display_info_id == 26_493
    as "Creature2 29195's group gives the display 26493, the model the toss reads (0x140467f50)"
  // The frame is what the client's reader reads back: the same two ids.
  let encoded = bit_stream.must(message, unit_create_pinata.encode)
  let assert Ok(read) = unit_create_pinata.decode(encoded)
    as "the client's reader reads the body"
  assert read.creature_id == 29_195 && read.tail.display_info_id == 26_493
    as "the ids survive the wire"
}

pub fn a_pickup_unit_keeps_its_item_count_loot_id_and_place_and_sends_faction_zero_marked_open_test() -> Nil {
  use <- owned_test.run(10_000)
  let place = place_support.live_character_place()
  let message =
    pinata_unit.create(
      item_id: 14_838,
      loot_type: 0,
      count: 3,
      loot_id: 0xC000_0007,
      place:,
      look: Look(creature_id: 17_512, display_info_id: 23_902),
    )
  assert message.unit_id == 0xC000_0007
    as "0x1403a64f0: the pickup is looked up by its loot id"
  assert message.item_id == 14_838 && message.item_count == 3
    as "0x140096540: the unit stands for the item and its count"
  assert message.loot_type == 0 as "loot type 0 is an item"
  assert message.tail.faction_id == 0 && message.tail.base_faction_id == 0
    as "open: the factions are sent as 0 (the creature rows say 219; no trace shows the client reads it)"
  assert message.tail.outfit_info_id == 0 as "open: no outfit"
  assert message.tail.movement_commands
    == [
      start_movement.Position(player_unit.standing(place:).0),
      start_movement.Rotation(player_unit.standing(place:).1),
    ]
    as "the unit stands where the corpse lies"
  assert message.creature_id == 17_512 && message.tail.display_info_id == 23_902
    as "the look is the one given"
}
