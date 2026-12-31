//// A player's unit as message 0x262 creates it (`genesis_prime/shared/unit/player_unit`).
//// Expected values come from these places.
//// - The client's own bytes for a live character: `vector.opcode.0x262.roxo_alive`
////   (the fact file), message 0x262's body for Roxo Stompstone (unit id 1,
////   type 20, character id 1, realm 1, race 3, class 1, gender 0, path 0,
////   faction 167 and base faction 167, every other value 0) with one kind 2
////   command at (4605.65, -7.571, 494.996), stat 0 (health) 136 and property 7
////   (Base Health) 136.0 twice, which the client's reader takes in all 1120
////   bits. The path is 0 there, as the PvP flags are, so the vector fits the
////   unit this module builds.
//// - The place: a kind 2 command at the saved position with its bit clear, then
////   a kind 14 command with the saved yaw, pitch and roll (0x1404586e0,
////   0x140715350); 0.5 is the 32 bits 0x3F000000, -0.25 is 0xBE800000 and 1.5
////   is 0x3FC00000 (IEEE 754 binary32).
//// - The health: the unit `create` makes holds no health and no gear property; the
////   health as stat 0 (`with_integer_stat`) and the gear as properties 7 (Base Health)
////   and the rest (`with_gear`) are put in by the connection's entry. The vector's 136
////   is the client's level-1 creature Base Health (0x1404585c0), which
////   `unit_support.bare_health` stands in for here. What a Novice set's gear adds
////   (ratings, armor, shield) is `world_entry_loadout_test`'s and `step_b_unit_test`'s.
//// - The title: the unit's title is the character's saved shown title, 0 for none
////   (`opcode.0x262.player_fields`: the client shows the title of a created unit as the 0x262
////   gives it), and a viewer that sees the unit later is created with the title the unit holds.
//// - The level: stat 10 of the unit's stats is its level, and a unit created
////   without it is level 1 (0x140458140, 0x1404543c1).

import character/world_entry_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/id.{ClassId, RaceId, UnitProperty2Id}
import genesis_prime/data/world/start_place.{Facing}
import genesis_prime/platform/store/store.{Character, NameStands}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/unit/sight/frames
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/message_support
import support/place_support
import support/unit_support
import tools/owned_test

/// Roxo Stompstone as the live character of the vector.
fn roxo() -> store.Character {
  Character(
    character_id: store.character_id(1),
    name: "Roxo Stompstone",
    gender: 0,
    race_id: RaceId(3),
    class_id: ClassId(1),
    faction_id: 167,
    level: 1,
    path: 0,
    place: Some(place_support.live_character_place()),
    look: [],
    bones: [],
    naming: NameStands,
    shown_title_id: 0,
    input_key_set: 3,
    pvp_flags: 0,
  )
}

pub fn the_unit_of_the_live_character_is_the_clients_1120_bits_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: roxo(),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  let unit =
    player_unit.with_gear(
      record: unit,
      replacing: [],
      item_visuals: [],
      bases: [#(UnitProperty2Id(7), 136.0)],
      defaults: [],
      shield: None,
    )
  let assert Ok(body) =
    unit_create_player.encode(
      UnitCreatePlayer(
        ..unit,
        // The vector was taken with premium tier 0; the tier sent is `premium_tier_test`'s.
        premium_tier: 0,
        tail: UnitCreateTail(
          ..unit.tail,
          stats: [unit_fields.integer_stat(stat_id: 0, value: 136)],
          movement_commands: list.take(unit.tail.movement_commands, 1),
        ),
      ),
    )
    as "the unit encodes, with the vector's one stat, its one property and its one kind 2 command: the vector holds no stat 10, no kind 14 and no rating or armor property, and those are tested apart"
  assert body
    == message_support.hex(
      "0100000054000000000000004000e02105f0068007f006000230054007f006d006000730074007f006e006500630020000000000000000000000000000000001800800000000000010c44cfb639168913c70dfdffd908003000084210000842100000000008053e0140000000000000000000000004000000000000000000040000000000000000000000000",
    )
    as "vector.opcode.0x262.roxo_alive: the client's reader takes these 140 bytes for the live character, alive at its place, with Base Health"
}

pub fn the_unit_is_placed_at_its_position_and_turned_the_way_the_place_faces_test() -> Nil {
  use <- owned_test.run(10_000)
  let turned =
    start_place.turned(
      place_support.live_character_place(),
      Facing(yaw: 0.5, pitch: -0.25, roll: 1.5),
    )
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: roxo(),
        place: turned,
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  assert unit.tail.movement_commands
    == [
      start_movement.Position(UnitPositionCommand(
        x: float32.to_bits(4605.65),
        y: float32.to_bits(-7.571),
        z: float32.to_bits(494.996),
        blends: 0,
      )),
      start_movement.Rotation(MovementRotation(
        yaw: 0x3F000000,
        pitch: 0xBE800000,
        roll: 0x3FC00000,
        blends: 0,
      )),
    ]
    as "kind 2 places the unit at once (its bit is clear) and kind 14 turns it by the place's facing"
}

pub fn the_unit_carries_the_visuals_and_bones_it_is_given_and_the_path_never_reaches_its_pvp_flags_test() -> Nil {
  use <- owned_test.run(10_000)
  let visual =
    ItemVisual(slot: 25, display_id: 137, item_color_set_id: 0, dye: 0)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: Character(..roxo(), path: 3, bones: [0x3F800001, 0x3F800002]),
        place: place_support.live_character_place(),
        unit_id: 9,
        body: [visual],
      ),
      realm_id: 4,
    )
  assert unit.tail.item_visuals == [visual]
    as "opcode.0x262: the body is the character list's visuals, as given"
  assert unit.bone_values == [0x3F800001, 0x3F800002]
    as "opcode.0x262.player_fields: the stored bone values"
  assert unit.pvp_flags == 0
    as "0x1403b48b0: the 3 bits are the unit's PvP flags, not the path 3, which would PvP-flag a Settler or an Explorer"
  assert unit.unit_id == 9 && unit.realm_id == 4
}

pub fn create_writes_no_gear_and_the_connection_puts_in_health_as_stat_0_and_base_health_as_property_7_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: roxo(),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  assert unit.tail.properties == []
    as "create writes no property: the gear's come only through with_gear"
  let unit =
    player_unit.with_gear(
      record: player_unit.with_integer_stat(
        record: unit,
        stat_id: unit_fields.health_stat,
        value: 777,
      ),
      replacing: [],
      item_visuals: [],
      bases: [#(UnitProperty2Id(7), 777.0)],
      defaults: [],
      shield: None,
    )
  assert list.contains(
    unit.tail.stats,
    unit_fields.integer_stat(stat_id: 0, value: 777),
  )
    as "0x140458140: stat 0 is the unit's health; it is above 0, so the creation check (0x140457bc5) does not create the unit dead"
  assert list.contains(
    unit.tail.properties,
    UnitProperty(
      property_id: 7,
      base: float32.to_bits(777.0),
      value: float32.to_bits(777.0),
    ),
  )
    as "0x1404584b0: property 7 (Base Health) is what Unit:GetMaxHealth reads, base and value alike"
}

pub fn the_unit_carries_its_characters_level_as_stat_10_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: Character(..roxo(), level: 3),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  assert list.contains(
    unit.tail.stats,
    unit_fields.integer_stat(stat_id: 10, value: 3),
  )
    as "0x140458140: stat 10, in the integer form, is the unit's level; a unit created without it is level 1 (0x1404543c1), so a level 3 character needs it"
  assert unit.tail.stats
    == [
      unit_fields.integer_stat(stat_id: 10, value: 3),
      unit_fields.integer_stat(stat_id: 15, value: 1),
    ]
    as "create writes the level and the sheathed stat and no other: the health is the connection's (with_integer_stat)"
}

pub fn a_players_own_create_carries_stat_15_as_the_integer_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: roxo(),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  let assert [sheathed] =
    list.filter(unit.tail.stats, fn(stat) { stat.stat_id == 15 })
    as "unit.weapon_sheathed: the list holds stat 15 once"
  assert sheathed == unit_fields.integer_stat(stat_id: 15, value: 1)
    as "unit.weapon_sheathed (0x140458302): only the integer form (tag 0) of a non-zero value sets the unit sheathed; a float reads 0 and no stat leaves it drawn"
}

pub fn the_players_own_record_can_show_less_health_than_the_maximum_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.with_gear(
      record: player_unit.with_integer_stat(
        record: player_unit.create(
          unit: unit_support.bare_unit(
            character: roxo(),
            place: place_support.live_character_place(),
            unit_id: 1,
            body: [],
          ),
          realm_id: 1,
        ),
        stat_id: unit_fields.health_stat,
        value: unit_support.bare_health,
      ),
      replacing: [],
      item_visuals: [],
      bases: [#(UnitProperty2Id(7), 136.0)],
      defaults: [],
      shield: None,
    )
  let hurt =
    player_unit.with_integer_stat(
      record: unit,
      stat_id: unit_fields.health_stat,
      value: 100,
    )
  assert unit_fields.stat(tail: hurt.tail, stat_id: unit_fields.health_stat)
    == Ok(100)
    as "opcode.0x262: stat 0 is the health the client shows"
  assert hurt.tail.properties == unit.tail.properties
    as "property 7, Base Health, stays the maximum Unit:GetMaxHealth reads (vector.opcode.0x262.health)"
  assert unit_fields.stat(tail: hurt.tail, stat_id: unit_fields.level_stat)
    == unit_fields.stat(tail: unit.tail, stat_id: unit_fields.level_stat)
    as "the other stats stand"
  assert player_unit.with_integer_stat(
      record: unit,
      stat_id: unit_fields.health_stat,
      value: unit_support.bare_health,
    )
    == unit
    as "at the health it already shows the record is the same"
}

/// 0x1404584b0 starts every property at its UnitProperty2 default and keeps no count, so
/// an entry equal to its default changes nothing and the record leaves it out. The held
/// entries of the gear's ids go first, so a worn item taken off leaves its property at
/// the default, not at its old value.
pub fn a_gear_property_at_its_default_is_left_out_and_a_taken_off_value_is_restored_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: roxo(),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  let defaults = [
    #(UnitProperty2Id(7), 0.0),
    #(UnitProperty2Id(34), 0.0),
    #(UnitProperty2Id(176), 0.25),
  ]
  let worn =
    player_unit.with_gear(
      record: unit,
      replacing: [],
      item_visuals: [],
      bases: [
        #(UnitProperty2Id(7), 136.0),
        #(UnitProperty2Id(34), 64.125),
        #(UnitProperty2Id(176), 0.25),
      ],
      defaults:,
      shield: None,
    )
  assert list.map(worn.tail.properties, fn(held) { held.property_id })
    == [7, 34]
    as "176 is at its default 0.25 and is left out; 34 is worn at 64.125 and 7 is 136.0"
  let taken_off =
    player_unit.with_gear(
      record: worn,
      replacing: [],
      item_visuals: [],
      bases: [
        #(UnitProperty2Id(7), 136.0),
        #(UnitProperty2Id(34), 0.0),
        #(UnitProperty2Id(176), 0.25),
      ],
      defaults:,
      shield: None,
    )
  assert list.map(taken_off.tail.properties, fn(held) { held.property_id })
    == [7]
    as "34 is back at its default 0.0, so the record lists no entry that would hold 64.125"
}

pub fn a_unit_is_created_with_the_saved_title_test() -> Nil {
  use <- owned_test.run(10_000)
  let create_for = fn(shown_title_id) {
    player_unit.create(
      unit: unit_support.bare_unit(
        character: Character(..roxo(), shown_title_id:),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  }
  assert create_for(7).title_id == 7
    as "the unit carries the character's saved title"
  assert create_for(16_383).title_id == 16_383
    as "the largest title of the client's 14 bits is carried whole"
  assert create_for(0).title_id == 0 as "a character with no title shows none"
  // A viewer that first sees the unit after a title was taken is created with it.
  let entered = unit_take_support.entered()
  let titled =
    unit_state.State(
      ..entered,
      unit: unit_create_player.UnitCreatePlayer(..entered.unit, title_id: 5),
    )
  let place = place_support.live_character_place()
  assert frames.appearance_at(
      entered: titled,
      place:,
      now: world_entry_support.now(),
    ).title_id
    == 5
    as "the record a later viewer's 0x262 is made from holds the unit's title"
}
