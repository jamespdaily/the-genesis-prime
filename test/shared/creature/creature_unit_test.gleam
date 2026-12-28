//// A creature's 0x262 (`genesis_prime/shared/creature/creature_unit`). Expected values
//// come from the client's vector of message 0x262 for a creature
//// (`opcode.0x262.creature`, `0x140095fb0`), which `combat_message_vector_test`
//// pins to the codec: unit 0x1001, type 0, Creature2 73464, checklist 0, stats 0
//// = 52 and 10 = 1, kind 2 at (-131.5, -875.25, 333.5), kind 14 with yaw 1.5,
//// both factions 1441, display 26565.

import bots/game_client
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_creature.{UnitCreateCreature}
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{Facing}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{
  Destructible, NonPlayer, Turret,
}
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import gleam/list
import gleam/option
import map/map_support
import shared/creature/spawn_support
import support/character_tables
import support/creature_set_support
import support/message_support
import support/place_support
import support/unit_support
import tools/owned_test

pub fn a_creature_is_created_as_the_clients_vector_of_a_battle_beast_is_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x: -131.5,
      y: -875.25,
      z: 333.5,
      facing: Facing(yaw: 1.5, pitch: 0.0, roll: 0.0),
    )
    as "World 3460 is a world"
  let beast =
    Spawn(
      id: SpawnId(1),
      creature_id: Creature2Id(73_464),
      place:,
      level: 1,
      health: 52,
      max_health: 52,
      health_source: creature_spawn.ClientDefault,
      faction_id: 1441,
      base_faction_id: 1441,
      display_info_id: 26_565,
      outfit_info_id: 0,
      vendor: False,
      unit_type: NonPlayer,
      world_object_id: 0,
      visibility: option.None,
      combat: spawn_support.beast_combat(),
      bases: spawn_support.loaded_beast().bases,
      context: spawn_support.loaded_beast().context,
      checklist_index: 0,
      set_id: 0,
    )
  // The vector holds no stat 15, which every creature the server creates carries
  // (`unit.weapon_sheathed`), and no property, while the server sends every creature its
  // maximum health as property 7, so the vector is compared with the create less those.
  let created =
    creature_unit.create(
      spawn: beast,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  assert unit_create_creature.encode(
      UnitCreateCreature(
        ..created,
        tail: UnitCreateTail(
          ..created.tail,
          stats: list.filter(created.tail.stats, fn(stat) {
            stat.stat_id != unit_fields.sheathed_stat
          }),
          properties: [],
        ),
      ),
    )
    == Ok(message_support.hex(
      "01 10 00 00 00 be 47 00 00 02 40 03 00 00 a0 08 00 00 00 00 00 00 00 10 02 00 70 60 18 00 5a 8b 18 00 d8 74 88 03 00 00 fe 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 10 5a 84 16 00 00 00 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 a0 f8 0c 00 00",
    ))
    as "opcode.0x262.creature: the creature's 0x262 is the client's vector"
  assert created.tail.properties
    == [UnitProperty(property_id: 7, base: 0x42500000, value: 0x42500000)]
    as "Base Health 52.0, the Beast's maximum in this spawn, in both words"
}

pub fn a_turret_creature_is_created_as_unit_type_13_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x262.simple`: the client reads a type 0 and a type 13 unit's type data
  // alike, the Creature2 id and the checklist index, then the common tail, so the
  // turret's 0x262 is the creature's with the type number 13 (Turret).
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let sim_turret =
    Spawn(..beast, creature_id: Creature2Id(73_494), unit_type: Turret)
  let unit =
    creature_unit.create(
      spawn: sim_turret,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let assert Ok(bytes) = creature_unit.body(unit, unit_type: Turret)
    as "the turret's 0x262 encodes"
  let assert Ok(decoded) = unit_create_static.decode(bytes)
    as "the bytes read as a static unit's 0x262, whose type number is the unit type"
  assert decoded.unit_type == static_unit_type.Turret
    as "the unit type is 13 (Turret)"
  assert static_unit_type.to_value(decoded.unit_type) == 13
  assert decoded.creature_id == 73_494 && decoded.checklist_index == 0
    as "followed by the Creature2 id and the checklist index"
  assert decoded.tail == unit.tail
    as "and the creature's tail: health, factions, display and place are the creature's"
  assert creature_unit.body(unit, unit_type: NonPlayer)
    == unit_create_creature.encode(unit)
    as "a creature that is no turret's is of type 0 as before"
}

pub fn a_destructibles_create_carries_its_creature_id_alone_test() -> Nil {
  use <- owned_test.run(5000)
  // The Hive Pod, Creature2 23514, as unit 0x1001. The header is the client's layout
  // (opcode.0x262.type_data, 0x140080d30): a 32-bit unit id, the 6-bit unit type 2 and
  // the 18-bit Creature2 id, with no checklist index.
  let pod =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 0.0),
      creature_id: Creature2Id(23_514),
      unit_type: Destructible,
    )
  let unit =
    creature_unit.create(
      spawn: pod,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let assert Ok(bytes) = creature_unit.body(unit, unit_type: Destructible)
    as "the destructible's 0x262 encodes"
  let assert <<header:bytes-size(7), _:bits>> = bytes as "the body has a header"
  assert header == <<0x01, 0x10, 0x00, 0x00, 0x82, 0xf6, 0x16>>
  let assert Ok(game_client.DestructibleCreated(unit: read)) =
    game_client.created_unit(body: bytes)
    as "the bot's client reads it as a destructible"
  assert read.creature_id == 23_514
  assert read.unit_id == 0x1001
  assert read.tail == unit.tail
    as "and the creature's tail: health, factions, display and place are the creature's"
}

pub fn a_turret_create_carries_stat_15_like_any_creature_test() -> Nil {
  use <- owned_test.run(5000)
  let sim_turret =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 0.0),
      creature_id: Creature2Id(73_494),
      unit_type: Turret,
    )
  let unit =
    creature_unit.create(
      spawn: sim_turret,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let assert Ok(bytes) = creature_unit.body(unit, unit_type: Turret)
    as "the turret's 0x262 encodes"
  let assert Ok(decoded) = unit_create_static.decode(bytes)
    as "the bytes read as a static unit's 0x262"
  assert list.contains(
    decoded.tail.stats,
    unit_fields.integer_stat(stat_id: 15, value: 1),
  )
    as "opcode.0x262.simple: the client reads a type 13 unit's stats as a creature's, so the turret is created sheathed"
}

pub fn a_recorded_health_is_sent_as_stat_0_and_as_base_health_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x262.creature`: the property list sets property 7, which
  // Unit:GetMaxHealth reads; the player's vector (`opcode.0x262.health`) sends the
  // id 7 with the one float in both words. 442.0 is 0x43DD0000 as a 32-bit float
  // (sign 0, exponent 135, mantissa 0x5D0000). A viewer who comes while the creature
  // is hurt gets the current health in stat 0 and the same maximum.
  let beast =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 0.0),
      health: 442,
      max_health: 442,
      health_source: creature_spawn.Recorded,
    )
  let unit =
    creature_unit.create(
      spawn: beast,
      unit_id: 0x1001,
      health: 300,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let assert Ok(bytes) = unit_create_creature.encode(unit)
    as "the creature's 0x262 encodes"
  let assert Ok(read) = unit_create_creature.decode(bytes)
    as "the client's reader reads it back"
  assert creature_unit.health_of(unit: read) == 300
  assert read.tail.properties
    == [
      UnitProperty(property_id: 7, base: 0x43DD0000, value: 0x43DD0000),
    ]
    as "Base Health 442.0 in both words"
}

pub fn a_creatures_current_armor_is_stat_21_of_its_0x262_and_no_armor_adds_no_stat_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x938.interrupt_armor`: the create's stat list sets stat 21, the same stat
  // a 0x938 changes, after stat 0 (health) and stat 10 (level) as the client reads them.
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let create = fn(armor) {
    creature_unit.create(
      spawn: beast,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: armor,
      server_time_estimate_start: 0,
    )
  }
  let assert Ok(body) = unit_create_creature.encode(create(option.Some(3)))
    as "the creature's 0x262 encodes"
  let assert Ok(decoded) = unit_create_creature.decode(body) as "and decodes"
  assert unit_fields.stat(tail: decoded.tail, stat_id: 21) == Ok(3)
  assert unit_fields.stat(tail: decoded.tail, stat_id: 0) == Ok(52)
    && unit_fields.stat(tail: decoded.tail, stat_id: 10) == Ok(beast.level)
    as "health and level are still sent"
  assert unit_fields.stat(tail: create(option.None).tail, stat_id: 21)
    == Error(Nil)
    as "a creature with no armor or infinite armor sends no stat 21"
}

pub fn a_creature_created_in_a_fight_carries_its_tagger_in_the_create_tail_test() -> Nil {
  use <- owned_test.run(5000)
  // The tail's `tagged_by_unit_id` is the unit id of the player that tagged the creature and
  // `tagged_by_group_id` is its group (0x140456960 reads both and calls SetUnitTagger 0x14045bcd0);
  // 0 and 0 is a creature nobody tagged. The group id is 0 in every row: groups do not exist yet.
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let untagged =
    creature_unit.create(
      spawn: beast,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let rows = [
    #(0x2001, "a creature tagged by the player of unit 0x2001"),
    #(0xffff_ffff, "the largest unit id"),
    #(0, "a creature nobody tagged"),
  ]
  list.each(rows, fn(row) {
    let #(tagger, reason) = row
    let tagged =
      creature_unit.with_tagger(
        unit: untagged,
        tagger_unit_id: tagger,
        group_id: 0,
      )
    let assert Ok(body) = unit_create_creature.encode(tagged)
      as "the creature's 0x262 encodes"
    let assert Ok(decoded) = unit_create_creature.decode(body) as "and decodes"
    assert decoded.tail.tagged_by_unit_id == tagger as reason
    assert decoded.tail.tagged_by_group_id == 0
      as { reason <> ": the group id is 0" }
    assert UnitCreateTail(
        ..decoded.tail,
        tagged_by_unit_id: 0,
        tagged_by_group_id: 0,
      )
      == untagged.tail
      as { reason <> ": nothing else of the tail changes" }
  })
}

pub fn a_creatures_current_shield_is_stat_20_of_its_0x262_and_no_shield_adds_no_stat_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x938`: the create's stat list sets stat 20, the same stat a 0x938 changes (the
  // player's create sends it the same way, `unit_fields.shield_stat`). The client's own start is
  // 0 (`creature.shield_max`), so a creature with a shield must send it.
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let create = fn(shield) {
    creature_unit.create(
      spawn: beast,
      unit_id: 0x1001,
      health: 52,
      shield:,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  }
  let read = fn(shield) {
    let assert Ok(body) = unit_create_creature.encode(create(shield))
      as "the creature's 0x262 encodes"
    let assert Ok(decoded) = unit_create_creature.decode(body) as "and decodes"
    decoded
  }
  assert unit_fields.stat(tail: read(option.Some(58)).tail, stat_id: 20)
    == Ok(58)
    as "a shield of 58 is stat 20"
  assert unit_fields.stat(tail: read(option.Some(58)).tail, stat_id: 0)
    == Ok(52)
    as "health is still sent"
  assert unit_fields.stat(tail: read(option.Some(0)).tail, stat_id: 20) == Ok(0)
    as "a corpse of a creature with a shield sends stat 20 of 0"
  assert unit_fields.stat(tail: create(option.None).tail, stat_id: 20)
    == Error(Nil)
    as "a creature with no shield adds no stat"
}

pub fn a_vendor_is_created_with_create_flag_4_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x262.vendor_flag`: bit 4 of the flags byte marks a vendor, and the
  // vendor's prerequisite is the first tagged value, which the codec writes as
  // none (`first_tag`, a constant 0), so the client reads it as met. A creature
  // with no stock carries 0.
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let created = fn(spawn) {
    creature_unit.create(
      spawn:,
      unit_id: 0x1001,
      health: 52,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  }
  let plain = created(beast)
  let selling = created(Spawn(..beast, vendor: True))
  assert plain.tail.create_flags == 0
    as "a spawn whose creature has no stock carries no flag"
  assert selling.tail.create_flags == 4
    as "opcode.0x262.vendor_flag: a vendor carries bit 4"
  assert selling
    == UnitCreateCreature(
      ..plain,
      tail: UnitCreateTail(..plain.tail, create_flags: 4),
    )
    as "the flag is the only difference, and first_tag stays the constant 0"
}

pub fn a_creature_with_a_set_row_is_created_with_its_set_value_test() -> Nil {
  use <- owned_test.run(60_000)
  // `opcode.0x262.unit_fields`: the third tagged entry of the 0x262 is the cluster id
  // (32 bits, 0) and `field_20` (18 bits), which `InitUnitFromCreate` `0x140457ec1` stores
  // at unit+0x140, the value TargetGroup type 9 tests (`TargetGroup.type.9`). The creature
  // set table gives Creature2 23302 (QuestObjective 7898's Toxic Fraz Ripper) 22680, a word of
  // TargetGroup 2351; the battle beast (Creature2 73464) has no row.
  let tables = character_tables.content_tables()
  let sets =
    creature_set.taken_of(rows: creature_set_support.migrated_rows(), tables:)
  let assert [toxic, beast] =
    spawn_support.started_with_sets(
      tables:,
      kinds: spawn_support.kinds(),
      sets:,
      rows: [
        spawn_support.creature_row_of(tables:, number: 1, creature_id: 23_302),
        spawn_support.beast_row(number: 2),
      ],
    )
    as "both rows start"
  assert toxic.set_id == 22_680
    as "the start gives the spawn of a creature with a set row that set"
  assert beast.set_id == 0 as "a creature with no row starts with set 0"
  let read_back = fn(spawn) {
    let created =
      creature_unit.create(
        spawn:,
        unit_id: 0x1001,
        health: 52,
        shield: option.None,
        interrupt_armor: option.None,
        server_time_estimate_start: 0,
      )
    let assert Ok(bytes) = unit_create_creature.encode(created)
      as "the creature's 0x262 encodes"
    let assert Ok(decoded) = unit_create_creature.decode(bytes)
      as "the bytes read back as a creature's 0x262"
    decoded.tail
  }
  assert read_back(toxic).field_20 == 22_680
    as "the 0x262 of a creature with a set row carries its set as field_20"
  assert read_back(toxic).cluster_id == 0 as "the cluster id before it stays 0"
  assert read_back(beast).field_20 == 0
    as "a creature with no row carries 0, which no type 9 group holds"
  assert read_back(Spawn(..toxic, set_id: 262_143)).field_20 == 262_143
    as "field_20 is 18 bits: the largest value reads back whole"
  let assert static_object.CreatedWithChecklist(object) =
    static_object.create(
      object: spawn_support.holoring(
        number: 3,
        place: place_support.live_character_place(),
      ),
      unit_id: 3,
      stand: option.None,
      server_time_estimate_start: 0,
    )
    as "a simple static object is created as the checklist message"
  assert object.tail.field_20 == 0 as "a static object carries no set"
  let player =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: map_support.character(number: 1),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  assert player.tail.field_20 == 0 as "a player carries no set"
}

pub fn a_creature_without_a_capture_is_sent_its_maximum_health_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's Unit:GetMaxHealth reads property 7, so a creature the world
  // database captured no health for is sent it too (`opcode.0x262.health`):
  // Creature2 17921 at level 17 has 7076, which is 0x45DD2000 as a 32-bit float.
  let spawn = spawn_support.loaded(creature_id: 17_921, level: 17)
  let unit =
    creature_unit.create(
      spawn:,
      unit_id: 0x1001,
      health: spawn.health,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    )
  let assert Ok(bytes) = unit_create_creature.encode(unit)
    as "the creature's 0x262 encodes"
  let assert Ok(read) = unit_create_creature.decode(bytes)
    as "the client's reader reads it back"
  assert creature_unit.health_of(unit: read) == 7076 as "stat 0"
  assert read.tail.properties
    == [
      UnitProperty(property_id: 7, base: 0x45DD2000, value: 0x45DD2000),
    ]
    as "property 7, both words, equal to stat 0"
}
