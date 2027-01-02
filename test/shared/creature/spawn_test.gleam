//// The selection and the checks of the spawn table's rows
//// (`genesis_prime/shared/creature/spawn`, `select`), run as the pure function it is:
//// rows and the client's tables in, the spawns that start, the refusals and the
//// coverage out. Expected values come from these places.
//// - The decode of the world spawns (its facts `world_data.entity_type`,
////   `world_data.creature_disposition`, `world_data.spawn_checks`, `0x140649e20`,
////   `0x140787760`, `0x140717560`, `0x1403ad540`): only NonPlayer rows start; a
////   row Friendly to both player factions, a row whose creature
////   has only a portal link and a row whose maximum health is 0 do not; a creature
////   that gives or receives a quest or has a taxi node starts, Friendly to both included;
////   a row with no stats starts, with the creature's own level and health.
//// - A creature with no faction (faction 0) starts and is Neutral to both player
////   factions (`0x14045a950.faction_zero`: level 5 when no faction row is found,
////   `0x140787760`, `0x140787830`).
//// - The client's faction levels: faction 219 is level 10 to 165 through the
////   parent walk (Friendly to both), faction 1441 is level 0 to 167 and 10 to 166
////   (Hostile to Exile, Friendly to Dominion), faction 189 relates only to 165
////   (Hostile to both) and faction 174 has no relationship (level 5, Neutral).
//// - The client's Creature2 validity rules (`0x140485790`, `0x140483d20`): a row
////   whose creature the client would not load is refused, naming the rule.
//// - The creature trace of the combat core (facts `Creature2.73464` and
////   `Creature2.73465`, `0x1404585c0`): the Virtual Battle Beast is level 1 with
////   Base Health 135.97028 x 1.0 x 0.387 x 1.0 = 52.6205; the Virtual Defense Dagun
////   is level 1 with the archetype's 0.96, Base Health 50.5157. Each has an override of
////   Stamina (property 40) of 1.0, so their formulas are 66 and 64.
//// - The health rule (the module's doc comment): property 7 + 14 x property 40,
////   truncated, is the formula; the maximum is the greater of it and a captured stat 0.
//// - The rule of the creature's values (the module's doc comment): an override
////   of property 7 is Base Health; a difficulty or resist id of 0 needs no row, and
////   the difficulty multiplies by 1.0 but for health, which takes difficulty 1.
//// Every test loads the client's committed rows, so it runs in CI.

import data/world/terrain_support
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/vendor/vendor
import genesis_prime/data/content/refusal.{Refusal}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_outfit_group_entry
import genesis_prime/data/table/id.{
  Creature2Id, PrerequisiteId, Spell4EffectsId, Spell4Id, UnitProperty2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/combatant
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/platform/address/spawn_source.{Summoned}
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/hit.{Blow, Worked}
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_combat.{
  Attackable, Charged, Hostile, TargetAlone,
}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind.{type Kinds, Kinds}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/creature_unit_type.{Destructible, Turret}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/spawn.{
  type Row, type Selection, Dead, FriendlyToBoth,
}
import genesis_prime/shared/creature/static_object.{StaticObject}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_properties
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/content_support
import support/fixture_tables
import support/literal_area
import support/place_support
import support/planted_table.{Float, Integer}
import support/vendor_support
import support/whole_data
import tools/owned_test
import unitest

/// The selection of the rows against the client's rows.
fn selected(rows rows: List(Row)) -> Selection {
  spawn_support.selected_from_client(rows:, vendor_creatures: set.new())
}

/// The selection of the rows against the client's rows with these vendors.
fn selected_selling(
  rows rows: List(Row),
  vendors vendors: vendor.Vendors,
) -> Selection {
  spawn_support.selected_from_client(
    rows:,
    vendor_creatures: set.from_list(vendor.creatures(vendors:)),
  )
}

/// The selection of the rows against the content load over these tables, a
/// test's edit of the client's rows.
fn selected_over(
  tables tables: store.Tables,
  rows rows: List(Row),
) -> Selection {
  spawn.select(
    kills: set.new(),
    rows:,
    tables: character_tables.content_over(tables:),
    formulas: rating_support.formulas(),
    kinds: spawn_support.kinds(),
    vendor_creatures: set.new(),
    factions: creature_faction.none(),
  )
}

/// The selection when the Battle Beast's maximum health is 0: its override of Stamina
/// (property 40, 1.0) set to 0 and its override of property 42 made one of property 7
/// at 0, with `changes` to its Creature2 row.
fn selected_beast_without_health(
  changes changes: List(#(String, planted_table.Cell)),
  rows rows: List(Row),
) -> Selection {
  use tables <- fixture_tables.changes(edits: [
    #("Creature2OverrideProperties", 25_965, [
      #("unitPropertyValue", Float(0.0)),
    ]),
    #("Creature2OverrideProperties", 26_167, [
      #("unitPropertyIndex", Integer(7)),
    ]),
    #("Creature2", 73_464, changes),
  ])
  selected_over(tables:, rows:)
}

/// The selection of the rows when the client's Creature2 73464, the Virtual
/// Battle Beast, holds these cells in place of its own.
fn selected_beast_changed(
  changes changes: List(#(String, planted_table.Cell)),
  rows rows: List(Row),
) -> Selection {
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: 73_464,
    with: changes,
  )
  selected_over(tables:, rows:)
}

/// The ids of the spawns that start, in id order.
fn started(selection: Selection) -> List(Int) {
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) { dict.keys(world.by_id) })
  |> list.map(fn(id) {
    let SpawnId(number) = id
    number
  })
  |> list.sort(int.compare)
}

/// How many NonPlayer rows of the world were left out for the reason.
fn left_out(
  selection selection: Selection,
  reason reason: spawn.LeftOut,
) -> Int {
  let assert Ok(coverage) =
    list.find(selection.coverage, fn(world) { world.world_id == 3460 })
    as "the world has a coverage"
  let assert Ok(found) =
    list.find(coverage.left_out, fn(entry) { entry.0 == reason })
    as "the coverage counts the reason"
  found.1
}

pub fn a_stored_destructible_starts_with_health_and_no_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 23514, a Hive Pod. Its health is a creature's: that of the same row
  // standing as a NonPlayer (the game rule).
  let pod = spawn_support.stored_hive_pod()
  let row = spawn_support.hive_pod_row(number: 1)
  let assert [as_nonplayer] =
    spawn_support.started_spawns(
      selected(rows: [spawn.Row(..row, entity_type: 0)]),
    )
    as "the row starts as a NonPlayer"
  assert pod.unit_type == Destructible
  assert pod.health > 0
  assert pod.health == pod.max_health
  assert pod.max_health == as_nonplayer.max_health
  assert pod.health_source == creature_spawn.ClientDefault
  assert !pod.combat.fights as "it picks no fight and strikes nobody"
  assert pod.combat.alternates == []
  assert pod.combat.specials == []
  assert pod.combat.attackable == as_nonplayer.combat.attackable
  // Named by a kill objective, so the guess would judge it were it a NonPlayer.
  let derived =
    creature_attack_guess.plan_of_rows(
      names: dict.new(),
      tables: character_tables.content_tables(),
      kills: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawn_rows: [row],
      named: set.from_list([23_514]),
      factions: creature_faction.none(),
    )
  assert derived.guesses == [] as "it gets no guessed attack"
  assert list.any(derived.no_strike, fn(punch) {
    punch.creature_id == 23_514
    && punch.reason
    == creature_attack_guess.NoStrike(class: creature_attack_guess.Destructible)
  })
    as "it is counted as a destructible, which never strikes"
}

pub fn only_creature_and_node_rows_start_and_every_other_type_is_counted_for_the_coverage_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x140649e20: type 0 is NonPlayer, 5 Harvest, 9 Taxi (`world_data.entity_type`).
  // The Battle Beast names no TradeskillHarvestingInfo row, so a Harvest row of it is no node.
  let selection =
    selected(rows: [
      spawn_support.beast_row(number: 1),
      spawn.Row(..spawn_support.beast_row(number: 2), entity_type: 9),
      spawn.Row(..spawn_support.beast_row(number: 3), entity_type: 5),
      spawn.Row(..spawn_support.beast_row(number: 4), entity_type: 5),
    ])
  assert started(selection) == [1] as "the NonPlayer row starts and no other"
  let assert [coverage] = selection.coverage as "one world"
  assert coverage.started == 1
  assert list.sort(coverage.other_types, fn(first, second) {
      int.compare(first.0, second.0)
    })
    == [#(9, 1)]
    as "each other type counted: one Taxi"
  assert left_out(
      selection:,
      reason: spawn.UnservedNode(why: harvest_node.NoHarvestingInfo),
    )
    == 2
    as "the two Harvest rows are counted as nodes the server does not serve"
}

// ------------------------------------------- static objects
//
// The rows of unit types 4 (Door), 8 (Collectible), 10 (Simple), 11 (Platform),
// 12 (Mailbox), 13 (Turret), 14 (InstancePortal) and 32 (SimpleCollidable), which
// load as static objects (`genesis_prime/shared/creature/static_object`).
// Expected values come from these places.
// - The trace's field table (the issue's "Client trace" of the static objects,
//   `opcode.0x262.simple`): an object carries its row's entity type, Creature2 id,
//   place and facing, both factions (0 included), display, outfit, quest checklist
//   index, `active_prop_id` and WorldSocket id. Types 10 and 11 carry stat 0 and
//   stat 10 when the row records them, truncated, and nothing else; type 32's level
//   and health follow the creature rule (this file's creature tests: minLevel 1
//   and Base Health 52 for the Battle Beast's row, a recorded stat truncated), the
//   coordinator's settlement of the trace's question 1.
// - `0x140485790` and `0x14047c210`, checks 2 and 3 of the trace: a static row whose
//   creature the client would not load, or whose display or outfit has no row,
//   fails the load as a creature row does, naming the rule.
// - `0x140457a53` (check 4, opcode.0x262.simple (2)): type 32 is created dead
//   with health 0, so such a row is left out and counted; types 10 and 11 never
//   are, so a recorded 0 is sent as it stands.
// - `0x140457bc5`: types 4, 8, 12 and 14 are never created dead, as 10 and 11 are,
//   so they carry only the stats their row records; type 13 is not in that set, so
//   a turret follows type 32's rule: the creature's level and Base Health, and one
//   with health 0 is left out and counted.
// - Check 11 and `world_data.entity_type`: types 2, 5, 9 and 19 are other units,
//   counted by type.

/// Each static object of the selection, in id order, as `#(number, level, health)`.
fn object_healths(
  selection selection: Selection,
) -> List(#(Int, option.Option(Int), option.Option(static_object.Health))) {
  list.map(spawn_support.objects_in(selection), fn(object) {
    let SpawnId(number) = object.id
    #(number, object.level, object.health)
  })
}

pub fn rows_of_types_10_11_and_32_load_as_static_objects_with_every_field_of_the_trace_test() -> Nil {
  use <- owned_test.run(5000)
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        entity_type: 10,
        area_id: 5967,
        x: 10.5,
        y: 20.25,
        z: -30.0,
        rotation_x: 1.5,
        faction_id: 0,
        base_faction_id: 0,
        world_object_id: 0x369123456789,
        world_socket_id: 0x1234,
        health: Some(442.9),
        level: Some(3.0),
      ),
      spawn.Row(..spawn_support.beast_row(number: 2), entity_type: 11),
      spawn.Row(
        ..spawn_support.beast_row(number: 3),
        entity_type: 32,
        faction_id: 1441,
        base_faction_id: 1442,
        health: Some(50.0),
      ),
    ])
  assert selection.refusals == []
    as "every static row passes the client's checks"
  assert started(selection) == [] as "no static object starts a creature"
  let at = fn(x, y, z, yaw) {
    let assert Ok(place) =
      start_place.place(
        world_id: 3460,
        world_zone_id: 5967,
        x:,
        y:,
        z:,
        facing: start_place.Facing(yaw:, pitch: 0.0, roll: 0.0),
      )
      as "World 3460 is a world"
    place
  }
  let origin = fn() {
    place_support.at(world_id: 3460, world_zone_id: 0, x: 0.0, y: 0.0, z: 0.0)
  }
  assert spawn_support.objects_in(selection)
    == [
      StaticObject(
        id: SpawnId(1),
        unit_type: static_object.Simple,
        creature_id: Creature2Id(73_464),
        place: at(10.5, 20.25, -30.0, 1.5),
        level: Some(3),
        health: Some(static_object.Health(value: 442, max: 442)),
        faction_id: 0,
        base_faction_id: 0,
        display_info_id: 26_565,
        outfit_info_id: 0,
        checklist_index: 0,
        world_object_id: 0x369123456789,
        world_socket_id: 0x1234,
        visibility: option.None,
      ),
      StaticObject(
        id: SpawnId(2),
        unit_type: static_object.Platform,
        creature_id: Creature2Id(73_464),
        place: origin(),
        level: option.None,
        health: option.None,
        faction_id: 1441,
        base_faction_id: 1441,
        display_info_id: 26_565,
        outfit_info_id: 0,
        checklist_index: 0,
        world_object_id: 0,
        world_socket_id: 0,
        visibility: option.None,
      ),
      StaticObject(
        id: SpawnId(3),
        unit_type: static_object.SimpleCollidable,
        creature_id: Creature2Id(73_464),
        place: origin(),
        level: Some(1),
        // Its only capture, 50, is under the Beast's formula of 66: as captured.
        health: Some(static_object.Health(value: 50, max: 66)),
        faction_id: 1441,
        base_faction_id: 1442,
        display_info_id: 26_565,
        outfit_info_id: 0,
        checklist_index: 0,
        world_object_id: 0,
        world_socket_id: 0,
        visibility: option.None,
      ),
    ]
    as "each object holds its row's type, creature, place, factions (0 kept), display, outfit, checklist index and world object link; types 10 and 11 the stats the row records, type 32 the creature rule's level (minLevel 1) and health"
}

pub fn a_static_row_whose_creature_has_no_row_or_is_not_loaded_by_the_client_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection =
    selected(
      rows: list.map([10, 11, 32], fn(entity_type) {
        spawn.Row(
          ..spawn_support.beast_row(number: entity_type),
          entity_type:,
          creature_id: 200_002,
        )
      }),
    )
  assert selection.refusals
    == list.map([10, 11, 32], fn(number) {
      Refusal(
        table: "spawn",
        row: refusal.RowId(number),
        rule: "Creature2 200002 has no row",
      )
    })
    as "type 10 would be an invisible unit with no report, 11 and 32 refused by the client: each fails the load"
  list.each([10, 11, 32], fn(entity_type) {
    let selection =
      selected_beast_changed(changes: [#("modelScale", Float(0.0))], rows: [
        spawn.Row(..spawn_support.beast_row(number: 1), entity_type:),
      ])
    let assert [Refusal(table: "spawn", row: refusal.RowId(1), rule:)] =
      selection.refusals
      as "a creature the client would not load refuses the static row"
    assert string.contains(rule, "Creature2 73464")
      && string.contains(rule, "modelScale is not above 0")
      as { "the rule names the creature and the client's rule: " <> rule }
  })
}

pub fn a_static_rows_display_must_be_its_creatures_and_have_a_row_and_its_outfit_a_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let not_in_group =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        entity_type: 10,
        display_info_id: 12_345,
      ),
      spawn.Row(
        ..spawn_support.beast_row(number: 2),
        entity_type: 32,
        outfit_info_id: 999,
      ),
    ])
  assert not_in_group.refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(1),
        rule: "display 12345 is not in the display group of Creature2 73464",
      ),
      Refusal(
        table: "spawn",
        row: refusal.RowId(2),
        rule: "Creature2OutfitInfo 999 has no row",
      ),
    ]
    as "a display outside the creature's group and an outfit with no row each fail the load"
  // The client's rows hold no Creature2DisplayInfo 99999: the beast's display
  // group, 28793, gets one more entry (a copy of its own, 27192) naming it.
  let no_display_row = {
    use tables <- fixture_tables.added(
      table: "Creature2DisplayGroupEntry",
      copy_of: 27_192,
      id: 1,
      with: [#("creature2DisplayInfoId", Integer(99_999))],
    )
    selected_over(tables:, rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 3),
        entity_type: 11,
        display_info_id: 99_999,
      ),
    ])
  }
  assert no_display_row.refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(3),
        rule: "Creature2DisplayInfo 99999 has no row",
      ),
    ]
    as "a display in the group with no Creature2DisplayInfo row draws no model: the load fails"
}

pub fn a_type_32_objects_health_follows_the_creature_rule_and_a_maximum_of_0_is_left_out_test() -> Nil {
  use <- owned_test.run(5000)
  let row = fn(number, health) {
    spawn.Row(..spawn_support.beast_row(number:), entity_type: 32, health:)
  }
  let selection =
    selected(rows: [
      row(1, option.None),
      row(2, Some(50.0)),
      row(3, Some(0.0)),
      row(4, Some(0.9)),
    ])
  let full = Some(static_object.Health(value: 66, max: 66))
  assert object_healths(selection:)
    == [
      #(1, Some(1), full),
      #(2, Some(1), full),
      #(3, Some(1), full),
      #(4, Some(1), full),
    ]
    as "the Beast's formula 66 at minLevel 1: with no captured health, a captured 50 beside captured 0s, a captured 0 and a captured 0.9"
  let none =
    selected_beast_without_health(changes: [], rows: [row(1, option.None)])
  assert object_healths(selection: none) == [] as "a maximum of 0 is not sent"
  let assert [coverage] = none.coverage as "one world"
  assert coverage.objects_dead == 1
    as "the type 32 row the client would create dead is counted"
}

pub fn a_type_10_or_11_object_carries_only_the_stats_its_row_records_test() -> Nil {
  use <- owned_test.run(60_000)
  // The 107 world database spawns of types 10 and 11 whose creatures have minLevel
  // 0 (Creature2 15187 and 13 others, CreationTypeEnum 10) record no stats, and
  // CreatureLevel has no row 0: such a row loads, with no stat to send. The
  // Battle Beast's row stands in, with minLevel and maxLevel 0.
  let selection =
    selected_beast_changed(
      changes: [#("minLevel", Integer(0)), #("maxLevel", Integer(0))],
      rows: [
        spawn.Row(..spawn_support.beast_row(number: 1), entity_type: 10),
        spawn.Row(..spawn_support.beast_row(number: 2), entity_type: 11),
        spawn.Row(
          ..spawn_support.beast_row(number: 3),
          entity_type: 10,
          health: Some(0.0),
        ),
        spawn.Row(
          ..spawn_support.beast_row(number: 4),
          entity_type: 11,
          health: Some(442.9),
          level: Some(3.0),
        ),
      ],
    )
  assert selection.refusals == [] as "every row loads"
  assert list.map(spawn_support.objects_in(selection), fn(object) {
      let SpawnId(number) = object.id
      #(number, object.level, object.health)
    })
    == [
      #(1, option.None, option.None),
      #(2, option.None, option.None),
      #(3, option.None, Some(static_object.Health(value: 0, max: 0))),
      #(4, Some(3), Some(static_object.Health(value: 442, max: 442))),
    ]
    as "no recorded stat: none; a recorded health or level as recorded, 0 included, since types 10 and 11 are never created dead"
  let assert [coverage] = selection.coverage as "one world"
  assert coverage.objects_dead == 0 as "no type 10 or 11 object is left out"
}

pub fn other_unit_types_stay_out_and_the_coverage_counts_static_objects_by_type_and_world_test() -> Nil {
  use <- owned_test.run(5000)
  // Types 1 and 9 are served as neither a creature nor a static object; 2, a
  // destructible, is a creature's.
  let others = [1, 5, 9]
  let selection =
    selected(
      rows: list.flatten([
        list.map(others, fn(entity_type) {
          spawn.Row(
            ..spawn_support.beast_row(number: entity_type),
            entity_type:,
          )
        }),
        [
          spawn.Row(..spawn_support.beast_row(number: 100), entity_type: 10),
          spawn.Row(..spawn_support.beast_row(number: 101), entity_type: 10),
          spawn.Row(..spawn_support.beast_row(number: 102), entity_type: 11),
          spawn.Row(..spawn_support.beast_row(number: 103), entity_type: 32),
          spawn.Row(
            ..spawn_support.beast_row(number: 104),
            entity_type: 32,
            world_id: 22,
          ),
          spawn.Row(..spawn_support.beast_row(number: 105), entity_type: 19),
        ],
      ]),
    )
  assert list.map(spawn_support.objects_in(selection), fn(object) { object.id })
    == list.map([100, 101, 102, 103, 104, 105], SpawnId)
    as "only the static types load as objects"
  let assert [world_22, world_3460] = selection.coverage
    as "two worlds, in world order"
  assert world_3460.other_types == [#(1, 1), #(9, 1)]
    as "each other type counted, by type"
  assert list.key_find(
      world_3460.left_out,
      spawn.UnservedNode(why: harvest_node.NoHarvestingInfo),
    )
    == Ok(1)
    as "the type 5 row of a creature that is no node is left out with its reason"
  assert world_3460.objects_sent
    == list.zip(spawn.object_types, [0, 0, 2, 1, 0, 0, 0, 1, 1])
    as "world 3460's objects sent, by type"
  assert world_22.objects_sent
    == list.zip(spawn.object_types, [0, 0, 0, 0, 0, 0, 0, 0, 1])
    as "world 22's"
  assert spawn.describe_coverage(coverage: world_22)
    == "world 22: 0 spawns start; left out: friendly to both 0, a service link 0, health 0 0; static objects sent: type 4 0, type 8 0, type 10 0, type 11 0, type 12 0, type 13 0, type 14 0, type 19 0, type 32 1, left out dead 0; other entity types: none"
    as "the coverage line counts the static objects by type"
}

pub fn turret_health_follows_creature_rule_test() -> Nil {
  use <- owned_test.run(5000)
  let row = fn(number, entity_type, health, level) {
    spawn.Row(..spawn_support.beast_row(number:), entity_type:, health:, level:)
  }
  let selection =
    selected(rows: [
      row(1, 13, option.None, option.None),
      row(2, 13, Some(50.0), option.None),
      row(3, 13, Some(0.0), option.None),
      row(4, 4, option.None, option.None),
      row(5, 8, Some(0.0), Some(3.0)),
      row(6, 12, Some(442.9), option.None),
      row(7, 14, option.None, Some(2.0)),
    ])
  assert selection.refusals == [] as "every row passes the client's checks"
  let full = Some(static_object.Health(value: 66, max: 66))
  assert object_healths(selection:)
    == [
      #(1, Some(1), full),
      #(2, Some(1), full),
      #(3, Some(1), full),
      #(4, option.None, option.None),
      #(5, Some(3), Some(static_object.Health(value: 0, max: 0))),
      #(6, option.None, Some(static_object.Health(value: 442, max: 442))),
      #(7, Some(2), option.None),
    ]
    as "a turret: the creature's formula at minLevel 1 (captured 50 and 0 stand at full); a door, collectible, mailbox or portal only what its row records, a recorded 0 included"
  let none =
    selected_beast_without_health(changes: [], rows: [
      row(1, 13, option.None, option.None),
    ])
  assert object_healths(selection: none) == []
    as "a turret with a maximum of 0 is left out (0x140457bc5: type 13 is created dead)"
  let assert [coverage] = none.coverage as "one world"
  assert coverage.objects_dead == 1 as "and is counted, as no other type is"
}

pub fn unsent_types_are_sent_and_counted_test() -> Nil {
  use <- owned_test.run(5000)
  let types = [4, 8, 12, 13, 14]
  let selection =
    selected(
      rows: list.map(types, fn(entity_type) {
        spawn.Row(
          ..spawn_support.beast_row(number: entity_type),
          entity_type:,
          world_id: 426,
        )
      }),
    )
  assert selection.refusals == [] as "every row passes the client's checks"
  assert list.map(spawn_support.objects_in(selection), fn(object) { object.id })
    == list.map(types, SpawnId)
    as "each row of types 4, 8, 12, 13 and 14 is sent as an object"
  let assert [coverage] = selection.coverage as "one world"
  assert coverage.world_id == 426
  assert coverage.objects_sent
    == list.zip(spawn.object_types, [1, 1, 0, 0, 1, 1, 1, 0, 0])
    as "each counted by its type, in the coverage's order of the unit types' numbers"
  assert coverage.other_types == []
    as "none of these types is an other type any more"
  assert spawn.describe_coverage(coverage:)
    == "world 426: 0 spawns start; left out: friendly to both 0, a service link 0, health 0 0; static objects sent: type 4 1, type 8 1, type 10 0, type 11 0, type 12 1, type 13 1, type 14 1, type 19 0, type 32 0, left out dead 0; other entity types: none"
    as "the coverage line counts them by type"
}

pub fn a_row_whose_creature_has_no_row_or_whose_display_is_not_its_creatures_is_refused_naming_the_rule_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x140485790: the client loads no creature without a Creature2 row; the
  // row's own display must be one of the creature's display group's.
  let selection =
    selected(rows: [
      spawn.Row(..spawn_support.beast_row(number: 7), creature_id: 200_002),
      spawn.Row(..spawn_support.beast_row(number: 8), display_info_id: 12_345),
    ])
  assert selection.refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(7),
        rule: "Creature2 200002 has no row",
      ),
      Refusal(
        table: "spawn",
        row: refusal.RowId(8),
        rule: "display 12345 is not in the display group of Creature2 73464",
      ),
    ]
    as "each refusal names the table, the row and the rule"
}

/// The refusal the selection gives the row of the beast when its Creature2 row
/// holds these cells.
fn refused_by(changes changes: List(#(String, planted_table.Cell))) -> String {
  let selection =
    selected_beast_changed(changes:, rows: [spawn_support.beast_row(number: 1)])
  let assert [Refusal(table: "spawn", row: refusal.RowId(1), rule:)] =
    selection.refusals
    as {
      "a creature row the client would not load refuses the spawn: "
      <> string.inspect(changes)
    }
  rule
}

// T3c-1 test 4
pub fn a_creature_row_the_client_would_not_load_refuses_its_spawns_naming_the_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x140485790: a row is a creature the client loads only when its modelScale
  // is above 0, its CreationTypeEnum is below 26, its archetype row exists, its
  // difficulty and resist are 0 or have a row, and its display group is not 0;
  // 0x140483d20: a soldier mission or an instance portal with no row and an
  // outfit group with no entries fail it too.
  list.each(
    [
      #(
        [#("modelScale", planted_table.Float(0.0))],
        "modelScale is not above 0",
      ),
      #(
        [#("CreationTypeEnum", planted_table.Integer(26))],
        "CreationTypeEnum is not below 26",
      ),
      #(
        [#("creature2ArcheTypeId", planted_table.Integer(99))],
        "Creature2ArcheType row does not exist",
      ),
      #(
        [#("creature2DifficultyId", planted_table.Integer(99))],
        "Creature2Difficulty row does not exist",
      ),
      #(
        [#("creature2ResistId", planted_table.Integer(99))],
        "Creature2Resist row does not exist",
      ),
      #(
        [#("creature2DisplayGroupId", planted_table.Integer(0))],
        "display group is 0",
      ),
      #(
        [#("pathMissionIdSoldier", planted_table.Integer(99))],
        "pathMissionIdSoldier row does not exist",
      ),
      #(
        // The client's InstancePortal holds a row 99 and none of 2.
        [#("instancePortalId", planted_table.Integer(2))],
        "instancePortalId row does not exist",
      ),
      #(
        [#("creature2OutfitGroupId", planted_table.Integer(99))],
        "outfit group has no entries",
      ),
    ],
    fn(case_) {
      let #(changes, words) = case_
      let rule = refused_by(changes:)
      assert string.contains(rule, "Creature2 73464")
        && string.contains(rule, words)
        as { "the rule names the creature and the client's rule: " <> rule }
    },
  )
}

pub fn a_creature_row_with_no_faction_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x262`: a 0x262 with base faction 0 is read, and the unit has no faction
  // object; `0x14045a950.faction_zero`: such a unit is Neutral, so nothing leaves it out.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        faction_id: 0,
        base_faction_id: 0,
      ),
    ])
  assert started(selection) == [1] as "faction 0 starts"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(standing) = dict.get(world.by_id, SpawnId(1))
    as "the creature stands"
  assert standing.faction_id == 0 && standing.base_faction_id == 0
    as "the unit carries faction 0 and base faction 0, as its row gives them"
  assert standing.combat.attackable == Attackable(exile: True, dominion: True)
    as "Neutral to both player factions, it is attackable by both"
  assert standing.combat.hostile_to == Hostile(exile: False, dominion: False)
    as "and it fights neither on sight"
  assert left_out(selection:, reason: FriendlyToBoth) == 0
    && left_out(selection:, reason: spawn.ServiceLink) == 0
    && left_out(selection:, reason: Dead) == 0
    as "no reason leaves it out"
}

pub fn a_creature_with_no_faction_is_neutral_to_both_player_factions_test() -> Nil {
  use <- owned_test.run(5000)
  // GetFactionLevelTo `0x140787760` returns 5 when FindFactionEntry finds nothing
  // for faction 0; FactionDispositionFromLevel `0x140787830` reads 5 as Neutral,
  // which is no Hostile level (0 to 2).
  let tables = character_tables.content_tables()
  assert spawn.faction_levels(tables:, faction: 0) == #(5, 5)
    as "level 5 from the Exile faction 167 and from the Dominion faction 166"
  assert faction_level.hostile_to_players(
      levels: faction_level.build(tables:),
      faction_id: 0,
    )
    == Hostile(exile: False, dominion: False)
    as "level 5 is no Hostile level, 0 to 2"
}

pub fn a_row_friendly_to_both_player_factions_is_left_out_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x140787760`, Faction2Relationship (165, 219): faction 219 is level 10 with
  // the parent 165 of both player factions, Friendly to Exile and Dominion
  // (spawn 42, creature 11254).
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 42),
        faction_id: 219,
        base_faction_id: 219,
      ),
    ])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 219,
    )
    == #(10, 10)
    as "Faction2Relationship 726 (165, 219): level 10 to the parent of both, Friendly"
  assert started(selection) == [] as "Friendly to both does not start"
  assert left_out(selection:, reason: FriendlyToBoth) == 1
}

pub fn a_linked_creature_friendly_to_both_factions_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // Creature2 13814 (world 51 row 262 of the world database) has faction 219,
  // Friendly to both player factions, and links to quest 3915 through
  // questAnimStateId (objective index 0). The client keeps and draws a unit sent
  // in 0x262 whatever its faction (`0x140456960.faction`) and makes no faction
  // test on its activation (`0x14039d4a0.faction`). The Dagun, also faction 219
  // and with no link column, is left out as a Friendly creature is.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 262),
        creature_id: 13_814,
        world_id: 51,
        display_info_id: 24_207,
        faction_id: 219,
        base_faction_id: 219,
      ),
      spawn.Row(
        ..spawn_support.beast_row(number: 2),
        creature_id: 73_465,
        display_info_id: 26_578,
        faction_id: 219,
        base_faction_id: 219,
      ),
    ])
  assert started(selection) == [262]
    as "the linked creature starts and the unlinked one does not"
  assert left_out(selection:, reason: FriendlyToBoth) == 1
}

pub fn a_converter_friendly_to_both_factions_still_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // Creature2 69025 (world database spawn 70326, faction 363) and 70419 (spawn 32196, faction
  // 219) name a ResourceConversionGroup and no quest, vendor or taxi link, and both player
  // factions are Friendly to them. The window such a creature opens is the only place its
  // conversions are made (`Creature2.resourceConversionGroupId`); starting it is the server's
  // choice, as for the other creatures that serve a player.
  let converter = fn(number, creature_id, faction, display_info_id) {
    spawn.Row(
      ..spawn_support.beast_row(number:),
      creature_id:,
      display_info_id:,
      faction_id: faction,
      base_faction_id: faction,
    )
  }
  let selection =
    selected(rows: [
      converter(1, 69_025, 363, 28_129),
      converter(2, 70_419, 219, 32_830),
    ])
  assert started(selection) == [1, 2] as "both start"
  assert left_out(selection:, reason: FriendlyToBoth) == 0
}

pub fn a_row_hostile_to_one_faction_and_friendly_to_the_other_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // Faction2Relationship.factionLevel rows 2943 and 2944: faction 1441 is level 0
  // to 167 (Exile) and 10 to 166 (Dominion), so a player of one faction can
  // attack it (`0x1403ad540`): spawn 73464 of world 3460.
  let selection = selected(rows: [spawn_support.beast_row(number: 73_464)])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 1441,
    )
    == #(0, 10)
    as "Faction2Relationship 2943 and 2944: level 0 to Exile 167, 10 to Dominion 166"
  assert started(selection) == [73_464]
}

pub fn whom_a_creature_fights_on_sight_is_its_factions_hostile_level_to_each_player_faction_test() -> Nil {
  use <- owned_test.run(5000)
  // Faction2Relationship 2943 and 2944: the Beast's faction 1441 is level 0,
  // Hostile, to Exile 167 and 10, Friendly, to Dominion 166; 2946 and 2947: the
  // Dagun's faction 1442 is level 0 to Dominion 166 and 10 to Exile 167
  // (`world_data.creature_disposition`: Hostile is 0 to 2).
  let selection =
    selected(rows: [
      spawn_support.beast_row(number: 1),
      spawn.Row(
        ..spawn_support.beast_row(number: 2),
        creature_id: 73_465,
        display_info_id: 26_578,
        faction_id: 1442,
        base_faction_id: 1442,
      ),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let hostility = fn(number) {
    let assert Ok(found) = dict.get(world.by_id, SpawnId(number))
      as "the spawn starts"
    found.combat.hostile_to
  }
  assert hostility(1) == Hostile(exile: True, dominion: False)
    as "the Beast (Creature2 73464, faction 1441) fights Exiles on sight, not the Dominion"
  assert hostility(2) == Hostile(exile: False, dominion: True)
    as "the Dagun (Creature2 73465, faction 1442) fights the Dominion on sight, not Exiles"
}

pub fn a_row_whose_faction_relates_only_to_the_players_parent_faction_is_hostile_to_both_and_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x140787760`, `0x140717560`: the walk takes the relationship of 165, the
  // parent of Dominion 166 and Exile 167: faction 189 (spawn 14, creature 4148).
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 14),
        faction_id: 189,
        base_faction_id: 189,
      ),
    ])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 189,
    )
    == #(0, 0)
    as "Faction2Relationship 691 (189, 165) is level 0, Hostile, to the parent both player factions have"
  assert started(selection) == [14]
}

pub fn a_row_whose_faction_has_no_relationship_is_neutral_and_starts_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x140787760`'s fallback: with no relationship at all the level is 5, which is
  // Neutral, and a player may attack it: faction 174 (spawn 556).
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 556),
        faction_id: 174,
        base_faction_id: 174,
      ),
    ])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 174,
    )
    == #(5, 5)
    as "no relationship at all: level 5, Neutral, to both"
  assert started(selection) == [556]
}

pub fn a_quest_creature_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // `0x1405a8d40`, called by the chooser at `0x14047993c`, offers quest kinds from
  // the creature's own Creature2 quest lists, and a click on one sends 0x7ea
  // {unit, 37} (`0x14039d5d0`): a creature that gives or receives a quest stands.
  let gives =
    selected_beast_changed(changes: [#("questIdGiven00", Integer(5))], rows: [
      spawn_support.beast_row(number: 1),
    ])
  assert started(gives) == [1] as "a creature that gives a quest starts"
  let receives =
    selected_beast_changed(changes: [#("questIdReceive00", Integer(5))], rows: [
      spawn_support.beast_row(number: 1),
    ])
  assert started(receives) == [1] as "a creature that receives a quest starts"
  assert left_out(selection: gives, reason: spawn.ServiceLink) == 0
  assert left_out(selection: receives, reason: spawn.ServiceLink) == 0
  // A quest does not bring back a creature the client would create dead (health
  // 0, `opcode.0x262.creature`): it stays out whatever the creature's quest list
  // holds, while a creature with no faction starts as any other does.
  let quest_selection =
    selected_beast_without_health(
      changes: [#("questIdGiven00", Integer(5))],
      rows: [
        spawn_support.beast_row(number: 1),
        spawn.Row(
          ..spawn_support.beast_row(number: 2),
          faction_id: 0,
          base_faction_id: 0,
          health: Some(10.0),
        ),
        spawn.Row(
          ..spawn_support.beast_row(number: 3),
          faction_id: 255,
          base_faction_id: 255,
        ),
      ],
    )
  assert started(quest_selection) == [2]
    as "a quest does not start a dead row, and the row with no faction starts"
  assert left_out(selection: quest_selection, reason: Dead) == 2
    as "the dead rows, the second of them Friendly to both"
}

pub fn a_quest_creature_friendly_to_both_starts_and_no_player_may_attack_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction2Relationship 803 (255, 165): faction 255 is level 10 to the parent of
  // both player factions, Friendly to Exile and Dominion, as Phineas T. Rotostar
  // (Creature2 73421, world 3460 row 29213) is. The Dagun's row, with no quest,
  // is left out as a Friendly creature is; the Beast's, with a quest, stands.
  let selection =
    selected_beast_changed(changes: [#("questIdGiven00", Integer(5))], rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        faction_id: 255,
        base_faction_id: 255,
      ),
      spawn.Row(
        ..spawn_support.beast_row(number: 2),
        creature_id: 73_465,
        display_info_id: 26_578,
        faction_id: 255,
        base_faction_id: 255,
      ),
    ])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 255,
    )
    == #(10, 10)
    as "Faction2Relationship 803 (255, 165): level 10 to the parent of both, Friendly"
  assert started(selection) == [1]
    as "the quest creature starts and the other does not"
  assert left_out(selection:, reason: FriendlyToBoth) == 1
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(giver) = dict.get(world.by_id, SpawnId(1)) as "the giver starts"
  assert giver.combat.attackable == Attackable(exile: False, dominion: False)
    as "Friendly (8 to 10) to both player factions is no target (0x1403ad540)"
  assert giver.combat.hostile_to == Hostile(exile: False, dominion: False)
    as "a Friendly creature fights no one on sight"
}

pub fn a_quest_creature_with_a_tradeskill_trainer_link_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Crafting Trainer Thorpe (Creature2 36404, world 426) gives quests and trains a
  // tradeskill. The trainer kind, 43, only sends 0x7ea (kind table `0x140c48150`),
  // and the quest kinds work as for any giver. A trainer link leaves no row out, so the
  // quest creature starts with it as it does without it.
  let selection =
    selected_beast_changed(
      changes: [
        #("questIdGiven00", Integer(5)),
        #("tradeSkillIdTrainer", Integer(1)),
      ],
      rows: [spawn_support.beast_row(number: 1)],
    )
  assert started(selection) == [1]
    as "a creature that gives a quest and trains a tradeskill starts"
  assert left_out(selection:, reason: spawn.ServiceLink) == 0
}

/// A beast row of faction 170 or 171, the factions of the eight stored trainer rows no quest
/// names: Hostile to one player faction and Friendly to the other (Faction2Relationship 686
/// and 770 for 170, 685 and 771 for 171).
fn trainer_row(number number: Int, faction faction: Int) -> Row {
  spawn.Row(
    ..spawn_support.beast_row(number:),
    faction_id: faction,
    base_faction_id: faction,
  )
}

pub fn a_trade_skill_trainer_with_no_quest_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 tradeSkillIdTrainer is -1 on 28 rows, the Crafting Trainers among them
  // (`FillCreatureInfoBase` 0x1404852b0 copies it into the record `Unit:GetTrainerTradeskills`
  // reads, 0x14065efc0). A server choice (approved 2026-12-06): a trainer that no quest names
  // starts when a player faction may attack it, like any creature that is no service link.
  let tables = character_tables.content_tables()
  assert spawn.faction_levels(tables:, faction: 170) == #(0, 10)
    as "faction 170 is level 0 to Exile (686) and 10 to Dominion (770): Hostile to Exile, Friendly to Dominion"
  assert spawn.faction_levels(tables:, faction: 171) == #(10, 0)
    as "faction 171 is level 10 to Exile (771) and 0 to Dominion (685): Friendly to Exile, Hostile to Dominion"
  let selection =
    selected_beast_changed(
      changes: [#("tradeSkillIdTrainer", Integer(-1))],
      rows: [
        trainer_row(number: 1, faction: 170),
        trainer_row(number: 2, faction: 171),
      ],
    )
  assert started(selection) == [1, 2]
    as "a trainer of each faction starts, though it has a trade skill link and no quest"
  assert left_out(selection:, reason: spawn.ServiceLink) == 0
    as "a trainer link is no service link"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(exile_foe) = dict.get(world.by_id, SpawnId(1))
    as "the faction 170 trainer stands"
  assert exile_foe.combat.attackable == Attackable(exile: True, dominion: False)
    as "only Exile may attack the unit Hostile to it"
  let assert Ok(dominion_foe) = dict.get(world.by_id, SpawnId(2))
    as "the faction 171 trainer stands"
  assert dominion_foe.combat.attackable
    == Attackable(exile: False, dominion: True)
    as "only Dominion may attack the unit Hostile to it"
}

pub fn a_class_trainer_with_no_quest_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 trainerClassIdMask sits beside tradeSkillIdTrainer in the record
  // `FillCreatureInfoBase` 0x1404852b0 fills. No stored spawn row has a creature with it set
  // and no quest, so this is the rule alone: a class trainer is no service link either.
  let selection =
    selected_beast_changed(
      changes: [#("trainerClassIdMask", Integer(1))],
      rows: [trainer_row(number: 1, faction: 170)],
    )
  assert started(selection) == [1]
    as "a creature with a class trainer mask and no quest starts"
  assert left_out(selection:, reason: spawn.ServiceLink) == 0
    as "a class trainer link is no service link"
}

pub fn a_creature_with_a_station_and_no_portal_link_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 `tradeSkillIdStation` (offset 120) marks kind 44 on the client
  // (`0x140479560.station_kind`) and the click opens the client's own window
  // (`0x14039d880`), which the server holds as the step's window, so a station is no
  // service link. A portal link stays one: the portal has its own system.
  let station = [#("tradeSkillIdStation", Integer(1))]
  let started_with = fn(changes, faction) {
    selected_beast_changed(changes:, rows: [trainer_row(number: 1, faction:)])
  }
  let starts = started_with(station, 170)
  assert started(starts) == [1]
    as "a station and no link: a creature a player faction may attack starts"
  assert left_out(selection: starts, reason: spawn.ServiceLink) == 0
    as "a station is no service link"
  let taxi = started_with([#("taxiNodeId", Integer(1)), ..station], 170)
  assert started(taxi) == [1] as "a station with a taxi node starts"
  assert left_out(selection: taxi, reason: spawn.ServiceLink) == 0
    as "a taxi node is no service link"
  let portal = started_with([#("instancePortalId", Integer(1)), ..station], 170)
  assert left_out(selection: portal, reason: spawn.ServiceLink) == 1
    as "a station with a portal link is left out the same way"
  let plain = started_with([], 170)
  assert started(plain) == [1] as "no station and no link: unchanged, starts"
  assert left_out(selection: plain, reason: spawn.ServiceLink) == 0
  let friendly = started_with(station, 255)
  assert started(friendly) == []
    as "a station creature no player faction may attack, with no quest, does not start"
  assert left_out(selection: friendly, reason: FriendlyToBoth) == 1
    as "it is left out as Friendly to both, the case the station gap counts"
  assert left_out(selection: friendly, reason: spawn.ServiceLink) == 0
    as "and not as a service link"
  assert string.contains(spawn.service_link_gap, "portal")
    && !string.contains(spawn.service_link_gap, "taxi")
    as "the service-link gap names the portal and no taxi"
  assert !string.contains(spawn.service_link_gap, "station") as "and no station"
}

pub fn a_creature_with_only_a_portal_link_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  // The portal has its own system, which it waits for. A station is no service link (the
  // test of the station above) and neither is the bind click: a Transmat Terminal is a unit
  // of type 19 with its own cast (`interaction.kind_4.offer`).
  let columns = ["instancePortalId"]
  let selections =
    list.map(columns, fn(column) {
      #(
        column,
        selected_beast_changed(changes: [#(column, Integer(1))], rows: [
          spawn_support.beast_row(number: 1),
        ]),
      )
    })
  list.each(selections, fn(entry) {
    assert started(entry.1) == [] as { entry.0 <> " alone does not start" }
    assert left_out(selection: entry.1, reason: spawn.ServiceLink) == 1
      as { entry.0 <> " alone is a service link" }
  })
  assert list.length(selections) == 1
  let bind =
    selected_beast_changed(changes: [#("bindPointId", Integer(1))], rows: [
      spawn_support.beast_row(number: 1),
    ])
  assert left_out(selection: bind, reason: spawn.ServiceLink) == 0
    as "a bind point alone is no service link"
}

pub fn a_trainer_friendly_to_both_factions_is_left_out_as_friendly_to_both_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction2Relationship 803 (255, 165): faction 255 is level 10 to the parent of both
  // player factions, so no player may attack the unit, and with no quest and no objective
  // link the first arm of `left_out_for` leaves it out as Friendly to both. The trainer of
  // faction 170 in the same selection is Hostile to Exile and starts.
  let selection =
    selected_beast_changed(
      changes: [#("tradeSkillIdTrainer", Integer(-1))],
      rows: [
        trainer_row(number: 1, faction: 255),
        trainer_row(number: 2, faction: 170),
      ],
    )
  assert started(selection) == [2]
    as "the trainer a player faction may attack starts and the other does not"
  assert left_out(selection:, reason: FriendlyToBoth) == 1
    as "the trainer Friendly to both is left out for that, as a Friendly creature is"
  assert left_out(selection:, reason: spawn.ServiceLink) == 0
    as "and no trainer is left out as a service link"
}

pub fn a_dead_trainer_is_left_out_as_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature of health 0 is one the client would create dead (`opcode.0x262.creature`),
  // so it stays out. A trainer link stops no row before that, so the trainer row with a
  // maximum of 0 is left out as Dead, and the trainer with a captured health starts.
  let selection =
    selected_beast_without_health(
      changes: [#("tradeSkillIdTrainer", Integer(-1))],
      rows: [
        trainer_row(number: 1, faction: 170),
        spawn.Row(..trainer_row(number: 2, faction: 170), health: Some(50.0)),
      ],
    )
  assert started(selection) == [2]
    as "the live trainer starts and the dead one does not"
  assert left_out(selection:, reason: Dead) == 1
    as "the trainer row of health 0 is left out as Dead"
  assert left_out(selection:, reason: spawn.ServiceLink) == 0
    as "and not as a service link"
}

pub fn dorian_walker_s_row_starts_with_the_values_the_world_tests_give_him_test() -> Nil {
  use <- owned_test.run(5000)
  // World 3460's row of Creature2 74812 (world database row 29395): faction 171,
  // display 25510, outfit 8952. Faction2Relationship 771 (167, 171) is level 10
  // and 685 (166, 171) is level 0, so the Dominion may attack him and fights him
  // on sight, and Exiles do neither.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 29_395),
        creature_id: 74_812,
        display_info_id: 25_510,
        outfit_info_id: 8952,
        faction_id: 171,
        base_faction_id: 171,
      ),
    ])
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 171,
    )
    == #(10, 0)
    as "Faction2Relationship 771 (167, 171) is level 10 and 685 (166, 171) is level 0"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(standing) = dict.get(world.by_id, SpawnId(29_395))
    as "Dorian Walker starts"
  let walker =
    spawn_support.dorian_walker(number: 29_395, place: standing.place)
  assert standing.creature_id == walker.creature_id
  assert standing.faction_id == walker.faction_id
    && standing.base_faction_id == walker.base_faction_id
  assert standing.display_info_id == walker.display_info_id
    && standing.outfit_info_id == walker.outfit_info_id
  assert standing.combat.attackable == Attackable(exile: False, dominion: True)
  assert standing.combat.hostile_to == Hostile(exile: False, dominion: True)
  assert walker.combat.attackable == standing.combat.attackable
    as "the hand-made giver of the world tests is attackable as the selection makes him"
  assert walker.combat.hostile_to == standing.combat.hostile_to
    as "and as hostile"
}

pub fn a_captured_0_stands_at_full_and_only_a_maximum_of_0_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  // A captured stat 0 of 0, or of 0.9, which truncates to it, is a creature that had
  // just been killed: it stands at full. `Creature2.creature2ArcheTypeId` and
  // `0x1404585c0`: a row with no stats takes the creature's minLevel, and the Battle
  // Beast's formula there is 66 (and 146 at level 3). A creature whose maximum is 0
  // would be created dead (`opcode.0x262.creature`), so it stays out.
  let selection =
    selected(rows: [
      spawn.Row(..spawn_support.beast_row(number: 1), health: Some(0.0)),
      spawn_support.beast_row(number: 2),
      spawn.Row(
        ..spawn_support.beast_row(number: 3),
        health: Some(0.9),
        level: Some(3.0),
      ),
    ])
  assert healths(selection:) == [#(1, 66, 66), #(2, 66, 66), #(3, 146, 146)]
    as "each stands at full"
  let none =
    selected_beast_without_health(changes: [], rows: [
      spawn_support.beast_row(number: 1),
    ])
  assert started(none) == [] as "a maximum of 0 is not started"
  assert left_out(selection: none, reason: Dead) == 1
    as "and is counted as dead"
}

pub fn a_spawn_with_no_recorded_health_has_the_base_health_of_its_own_level_not_its_rows_minimum_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x1404585c0`: Base Health is the CreatureLevel row of the level times the
  // difficulty's multiplier, plus 14 x Stamina. The Battle Beast's row has minLevel 1 (66); a spawn
  // of stat 10 = 3 has the client's CreatureLevel 3 (342.0863)
  // times Creature2Difficulty 1's 0.387 = 132.3874, plus 14 x the Beast's Stamina
  // override of 1.0, truncated to 146, and one of level 8 (663.7667) 677.
  let selection =
    selected(rows: [
      spawn.Row(..spawn_support.beast_row(number: 1), level: Some(3.0)),
      spawn.Row(..spawn_support.beast_row(number: 2), level: Some(8.0)),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(third) = dict.get(world.by_id, SpawnId(1))
  assert #(third.level, third.health, third.health_source)
    == #(3, 146, creature_spawn.ClientDefault)
    as "level 3: the formula at the spawn's own level"
  let assert Ok(eighth) = dict.get(world.by_id, SpawnId(2))
  assert #(eighth.level, eighth.health, eighth.health_source)
    == #(8, 677, creature_spawn.ClientDefault)
    as "level 8"
}

pub fn a_level_outside_its_rows_range_is_kept_and_listed_test() -> Nil {
  use <- owned_test.run(5000)
  // `world_data.spawn_checks`: the 6 spawns of world 426 with level 1 on rows with
  // range 0..0 start with the spawn's level; whether the client compares them is
  // not read.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        health: Some(50.0),
        level: Some(9.0),
      ),
    ])
  assert started(selection) == [1] as "the spawn starts"
  assert selection.out_of_range_levels == [SpawnId(1)]
    as "and is listed for the info line"
}

pub fn the_beast_has_the_creature_traces_numbers_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection = selected(rows: [spawn_support.beast_row(number: 1)])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1))
  assert #(beast.level, beast.health, beast.faction_id, beast.display_info_id)
    == #(1, 66, 1441, 26_565)
    as "Creature2.73464: level 1, Base Health 52.6205 plus 14 x Stamina 1.0 truncated, faction 1441, display 26565"
}

pub fn a_creatures_override_of_property_7_is_its_base_health_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2OverrideProperties row 2866 is the client's: creature 11467,
  // property 7 (base health), 5000.0. Creature2 11467 has no other override.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        creature_id: 11_467,
        display_info_id: 26_051,
        faction_id: 171,
        base_faction_id: 171,
      ),
    ])
  assert selection.refusals == [] as "the creature is one the client loads"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(creature) = dict.get(world.by_id, SpawnId(1))
  assert creature.health == 5112
    as "the override's 5000.0 in place of the CreatureLevel value, plus 14 x its Stamina 8.06"
}

pub fn a_difficulty_and_a_resist_of_0_need_no_row_and_health_takes_difficulty_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection =
    selected_beast_changed(
      changes: [
        #("creature2DifficultyId", Integer(0)),
        #("creature2ResistId", Integer(0)),
      ],
      rows: [spawn_support.beast_row(number: 1)],
    )
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1))
  assert beast.health == 66
    as "difficulty 0 takes row 1 for health: 135.97028 x 0.387 (52.62) plus 14 x the override of Stamina, 1.0, truncated"
}

pub fn a_soldier_mission_an_instance_portal_and_an_outfit_group_with_rows_are_loaded_by_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's rows hold PathMission 33, InstancePortal 6 and the outfit
  // group 8170 (Creature2OutfitGroupEntry 8170), all roots of the fixture.
  let selection =
    selected_beast_changed(
      changes: [
        #("pathMissionIdSoldier", Integer(33)),
        #("instancePortalId", Integer(6)),
        #("creature2OutfitGroupId", Integer(8170)),
      ],
      rows: [spawn_support.beast_row(number: 1)],
    )
  assert selection.refusals == []
    as "the creature with a mission and a portal that have rows is one the client loads"
}

// ------------------------------------------- a creature's own attack
//
// A creature's own attack as the content load works it out
// (`genesis_prime/shared/creature/creature_attack`, `genesis_prime/shared/creature/spawn`
// `Attack`), on the client's committed rows of the Virtual Battle Beast and of Spell4
// 5649. Expected values come from these places.
// - `Spell4Effects.184741`: spell 5649's two Physical damage effects, 184741
//   (Strength 0.55, Assault Power 0.55) for a caster of difficulty at most 6 and
//   184777 (0.8 each) for difficulty at least 7, each threatMultiplier 1.0; the
//   prerequisite type 179 is the caster's difficulty (`0x14049eeb0`).
// - The creature formula (`0x140565600`, GameFormula 712: 70, 100, 1, 1): the stat
//   part S rounded, held under c = (level x 70 + 100) x the mean of the stat
//   parameters. A level-1 Beast of difficulty 1 has Strength 15.392292 x 0.68 =
//   10.4668 and AssaultRating 61.569168 x 0.68 = 41.867, Assault Power 10.4668
//   (CreatureLevel 1, Creature2Difficulty 1, GameFormula 1266): 0.55 x 10.4668 x 2
//   = 11.51, rounded to 12, under c = 93.5. At difficulty 7 (multipliers 0.7)
//   both are 10.7746: 0.8 x 10.7746 x 2 = 17.24, rounded to 17, under c = 136.
// - Its run speed is runLand 10.0 times MoveSpeedMultiplier 1.0 (`0x1405b45e0`,
//   `Creature2.73464`), its reach the spell's targetMaxRange 5.0 (`Spell4.5649`)
//   plus its hit radius 3.0, a server choice.
// - Its critical hit chance is BaseCritChance (CreatureLevel 101's 0.05 x
//   difficulty 1's 0.32 = 0.016), its severity CriticalHitSeverityMultiplier (1.5
//   x tier 1's 0.85 = 1.275), its strikethrough 0 (CreatureLevel 101's 0.0), each
//   with no rating (274's damage trace, `0x140453b60`).

/// The Beast of spawn 1 as the content load over these tables selects it.
fn attack_beast_over(tables tables: store.Tables) -> creature_spawn.Spawn {
  let selection = beast_selection_over(tables:)
  let assert [] = selection.refusals as "the Beast's row is taken"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1)) as "spawn 1 starts"
  beast
}

/// The selection of the Beast's row, spawn 1, over the content load of these tables.
fn beast_selection_over(tables tables: store.Tables) -> spawn.Selection {
  selected_over(tables:, rows: [spawn_support.beast_row(number: 1)])
}

pub fn an_attack_effect_whose_multiplier_is_not_a_finite_float_refuses_the_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: the client's effect 184741 has dataBits00 1.0; 0x7F800000 is the
  // 32-bit float's infinity, which the VM cannot hold.
  let selection = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 184_741,
      with: [#("dataBits00", Integer(0x7F800000))],
    )
    beast_selection_over(tables:)
  }
  assert selection.refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(1),
        rule: "Creature2 73464's attack: Spell4Effects 184741 has a multiplier, dataBits00 2139095040, that is not a finite 32-bit float",
      ),
    ]
    as "the load names the effect, where a multiplier read as 0 would strike for the stat part alone"
}

// T3c-1 test 3
pub fn a_creature_of_difficulty_1_strikes_with_effect_184741_for_12_test() -> Nil {
  use <- owned_test.run(60_000)
  let attack =
    { attack_beast_over(tables: fixture_tables.shared()) }.combat.attack
  assert attack.spell4_id == Spell4Id(5649)
    as "the kind's spell (migration 0010)"
  assert attack.offence.blows
    == [
      Blow(
        spell4_effects_id: 184_741,
        damage_type: 1,
        damage: Worked(12),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]
    as "difficulty 1 passes prerequisite 30526 (at most 6) and fails 30527 (at least 7): effect 184741 alone, Physical, 12 by the creature formula"
  assert attack.run_speed == 10.0 && attack.reach == 8.0
    as "runLand 10.0 x 1.0; targetMaxRange 5.0 plus hit radius 3.0"
  assert float.loosely_equals(
      attack.offence.crit_chance,
      with: 0.016,
      tolerating: 0.000001,
    )
    && float.loosely_equals(
      attack.offence.crit_severity,
      with: 1.275,
      tolerating: 0.000001,
    )
    && attack.offence.strikethrough == 0.0
    as "BaseCritChance 0.05 x 0.32, severity 1.5 x 0.85, no strikethrough"
}

pub fn a_creature_of_difficulty_7_strikes_with_effect_184777_for_17_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2Difficulty 7 is the client's row (whole in the fixture): 0.7 for
  // Strength and AssaultRating, 2.5 for Base Health.
  let beast = {
    use tables <- fixture_tables.changed(table: "Creature2", id: 73_464, with: [
      #("creature2DifficultyId", Integer(7)),
    ])
    attack_beast_over(tables:)
  }
  let attack = beast.combat.attack
  assert beast.health == 353
    as "CreatureLevel 1's base health 135.97028 x difficulty 7's 2.5 (x archetype 1's 1.0 x tier 1's 1.0), plus 14 x the override of Stamina, 1.0, truncated"
  assert attack.offence.blows
    == [
      Blow(
        spell4_effects_id: 184_777,
        damage_type: 1,
        damage: Worked(17),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]
    as "difficulty 7 (Creature2Difficulty 7, multipliers 0.7) fails 30526 and passes 30527: effect 184777 alone, 17"
}

pub fn an_attack_reads_its_caster_condition_mask_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's Spell4 5649 names Spell4CCConditions row 1 for its caster
  // (spell4CCConditionsIdCaster), whose ccStateMask is 218960739: Stun, Sleep,
  // Polymorph, Fear, Knockdown, Vulnerability, Disable, Knockback, Pull, PositionSwitch,
  // Subdue, DisableCinematic and AbilityRestriction (`Spell4CCConditions` in the fact file).
  let attack =
    { attack_beast_over(tables: fixture_tables.shared()) }.combat.attack
  assert attack.caster_cc_mask == 218_960_739
    as "Spell4 5649's caster row, Spell4CCConditions 1, holds ccStateMask 218960739"
  assert attack.run_stopped_by == 68_096_391
    as "the states whose CCStates flags hold the value 2: 0, 1, 2, 7, 8, 12, 16, 17, 18, 19 and 26"
  // Synthetic: the mask is the row's own, not a constant of the server.
  let changed = {
    use tables <- fixture_tables.changed(
      table: "Spell4CCConditions",
      id: 1,
      with: [#("ccStateMask", Integer(5))],
    )
    { attack_beast_over(tables:) }.combat.attack
  }
  assert changed.caster_cc_mask == 5
    as "the load reads the mask from the row the spell names"
  let selection = {
    use tables <- fixture_tables.changed(table: "Spell4", id: 5649, with: [
      #("spell4CCConditionsIdCaster", Integer(999_999)),
    ])
    beast_selection_over(tables:)
  }
  assert selection.refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(1),
        rule: "Creature2 73464 has no Spell4CCConditions row 999999 for its properties",
      ),
    ]
    as "a conditions id with no row fails the spawn, never a mask of 0 that would let a held creature attack"
}

pub fn a_spawn_is_a_vendor_when_its_creature_has_stock_test() -> Nil {
  use <- owned_test.run(5000)
  // The client has no vendor column (`vendor.stock_gap`), so the server marks the
  // vendors: every spawn of a creature that has stock is one, both of a creature
  // with two spawns included, and no spawn of any other creature is.
  let walker =
    spawn.Row(
      ..spawn_support.beast_row(number: 3),
      creature_id: 74_812,
      display_info_id: 25_510,
      outfit_info_id: 8952,
      faction_id: 171,
      base_faction_id: 171,
    )
  let selection =
    selected_selling(
      rows: [
        spawn_support.beast_row(number: 1),
        spawn_support.beast_row(number: 2),
        walker,
      ],
      vendors: vendor_support.stocking(creature_ids: [73_464]),
    )
  assert started(selection) == [1, 2, 3] as "all three rows start"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let vendor_of = fn(number) {
    let assert Ok(spawn) = dict.get(world.by_id, SpawnId(number))
    spawn.vendor
  }
  assert vendor_of(1) && vendor_of(2)
    as "both spawns of the creature with stock are vendors"
  assert !vendor_of(3) as "a spawn of a creature with no stock is not"
}

/// The ids of the prerequisites in the world's visibility index, in order.
fn visibility_ids(selection selection: Selection) -> List(Int) {
  dict.get(selection.visibility, 3460)
  |> result.unwrap([])
  |> list.map(fn(one) { prerequisite.id(one.prerequisite).value })
}

pub fn a_started_spawn_whose_visibility_prerequisite_has_no_row_fails_the_spawn_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // `Creature2.prerequisiteIdVisibility`: the client never tests it, so the server
  // keeps each started spawn's prerequisite and every one must load. Prerequisite
  // 41803 has a row (`table_rows -- Prerequisite 41803`), 999999 has none.
  let two_beasts = [
    spawn_support.beast_row(number: 1),
    spawn_support.beast_row(number: 2),
  ]
  let held =
    selected_beast_changed(
      changes: [#("prerequisiteIdVisibility", Integer(41_803))],
      rows: two_beasts,
    )
  assert held.refusals == [] as "a prerequisite with a row loads"
  assert visibility_ids(selection: held) == [41_803]
    as "two started spawns of one prerequisite hold it once in their world's index"
  // A row left out (Friendly to both player factions, so it never starts) names no
  // prerequisite: its creature's prerequisite is neither loaded nor required.
  let dead = fn(number) {
    spawn.Row(
      ..spawn_support.beast_row(number:),
      faction_id: 219,
      base_faction_id: 219,
    )
  }
  let left_out_only =
    selected_beast_changed(
      changes: [#("prerequisiteIdVisibility", Integer(999_999))],
      rows: [dead(1)],
    )
  assert left_out_only.refusals == []
    as "a left-out spawn whose prerequisite has no row does not fail the load"
  assert visibility_ids(selection: left_out_only) == []
    as "and its prerequisite is not in the index"
  let missing =
    selected_beast_changed(
      changes: [#("prerequisiteIdVisibility", Integer(999_999))],
      rows: [spawn_support.beast_row(number: 1), dead(2)],
    )
  let assert [Refusal(table: "spawn", row: refusal.RowId(1), rule:)] =
    missing.refusals
    as "the started spawn is refused, the left-out one is not"
  assert string.contains(rule, "Creature2 73464")
    && string.contains(rule, "the table Prerequisite has no row 999999")
    as {
      "the rule names the creature, the prerequisite and the missing row: "
      <> rule
    }
  assert started(missing) == [] as "the refused spawn does not start"
  assert visibility_ids(selection: missing) == []
    as "a refused spawn's prerequisite is not in the index"
}

/// The creature_faction rows the server seeds: the boss 73499 stands with faction 233
/// (Faction2Relationship 746).
fn the_boss_is_given_233() -> Factions {
  spawn_support.the_boss_is_given_233(tables: character_tables.content_tables())
}

/// The row of Creature2 73499, the tutorial boss, as the content load builds it
/// from its Creature2 row with these chosen factions.
fn the_boss_row(number number: Int, factions factions: Factions) -> Row {
  let tables = character_tables.content_tables()
  let assert Ok(creature) = creature2.get(tables, Creature2Id(73_499))
    as "the client holds the boss"
  spawn.creature_row(
    looks: spawn.looks(tables:),
    id: SpawnId(number),
    creature:,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5968,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
    level: option.None,
    factions:,
  )
}

/// The selection of the rows with these chosen factions.
fn selected_choosing(
  rows rows: List(Row),
  factions factions: Factions,
) -> Selection {
  spawn.select(
    kills: set.new(),
    rows:,
    tables: character_tables.content_tables(),
    formulas: rating_support.formulas(),
    kinds: spawn_support.kinds(),
    vendor_creatures: set.new(),
    factions:,
  )
}

pub fn a_chosen_faction_is_applied_before_the_left_out_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73499 gives faction 219, Friendly to both player factions. It is
  // kill-named and targetable, so with no chosen faction it starts as a creature
  // that fights on sight at faction 219; creature_faction 73499 -> 233 stands it
  // with 233, Hostile to both (Faction2Relationship 746).
  let boss = the_boss_row(number: 1, factions: creature_faction.none())
  assert boss.faction_id == 219 && boss.base_faction_id == 219
    as "Creature2 73499's own faction"
  assert started(selected(rows: [boss])) == [1]
    as "with no chosen faction the boss starts as a creature that fights on sight"
  let selection =
    selected_choosing(rows: [boss], factions: the_boss_is_given_233())
  assert started(selection) == [1] as "with the chosen faction it starts"
  assert left_out(selection:, reason: FriendlyToBoth) == 0
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(started_boss) = dict.get(world.by_id, SpawnId(1))
    as "the boss starts"
  assert started_boss.faction_id == 233 && started_boss.base_faction_id == 233
    as "the unit stands with faction 233 as both its faction and its base faction"
}

pub fn the_boss_is_attackable_and_hostile_to_both_sides_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction2Relationship 746 (233, 165) is level 0 to the parent of both player
  // factions; FactionDispositionFromLevel `0x140787830` reads 0 to 2 as Hostile.
  let factions = the_boss_is_given_233()
  let selection =
    selected_choosing(rows: [the_boss_row(number: 1, factions:)], factions:)
  assert spawn.faction_levels(
      tables: character_tables.content_tables(),
      faction: 233,
    )
    == #(0, 0)
    as "Faction2Relationship 746 (233, 165): level 0 to the parent both player factions have"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(boss) = dict.get(world.by_id, SpawnId(1)) as "the boss starts"
  assert boss.combat.attackable == Attackable(exile: True, dominion: True)
    as "an Exile and a Dominion player may attack it (0x1403ad540)"
  assert boss.combat.hostile_to == Hostile(exile: True, dominion: True)
    as "it fights both sides on sight"
}

/// The row of Creature2 73494 or 74862, a Sim-Turret, as the world database stores it
/// (entity type 13, `world_data.entity_type`): the creature's own faction, 219, and
/// its first display.
fn turret_row(number number: Int, creature creature: Int) -> Row {
  let tables = character_tables.content_tables()
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the client holds the Sim-Turret"
  spawn.Row(
    ..spawn.creature_row(
      looks: spawn.looks(tables:),
      id: SpawnId(number),
      creature: row,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5968,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      level: option.None,
      factions: creature_faction.none(),
    ),
    entity_type: 13,
  )
}

/// The selection of the rows with the Sim-Turrets' kinds and chosen factions.
fn selected_with_the_turrets_kinds(rows rows: List(Row)) -> Selection {
  spawn.select(
    kills: set.new(),
    rows:,
    tables: character_tables.content_tables(),
    formulas: rating_support.formulas(),
    kinds: spawn_support.turret_kinds(),
    vendor_creatures: set.new(),
    factions: spawn_support.the_turrets_are_given_their_factions(
      tables: character_tables.content_tables(),
    ),
  )
}

pub fn a_turret_row_with_its_own_kind_starts_as_a_creature_of_type_13_test() -> Nil {
  use <- owned_test.run(60_000)
  // World database rows 29178 and 29179 are type 13 rows of Creature2 73494; the
  // creature gives faction 219, Friendly to both player factions, which leaves a
  // row out, so creature_faction 73494 -> 1441 stands it.
  let rows = [
    turret_row(number: 1, creature: 73_494),
    turret_row(number: 2, creature: 73_494),
  ]
  assert list.all(rows, fn(row) { row.faction_id == 219 })
    as "Creature2 73494's own faction is 219"
  let selection = selected_with_the_turrets_kinds(rows:)
  assert selection.refusals == [] as "the rows pass the client's checks"
  assert started(selection) == [1, 2]
    as "a type 13 row with a creature_kind row of its own starts as a creature"
  assert spawn_support.objects_in(selection) == []
    as "and is not sent as an object"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(turret) = dict.get(world.by_id, SpawnId(1))
    as "the turret starts"
  assert turret.unit_type == Turret as "it is created as unit type 13"
  assert turret.faction_id == 1441 && turret.base_faction_id == 1441
    as "creature_faction 73494 -> 1441"
  assert turret.combat.attack.spell4_id == Spell4Id(85_469)
    as "its kind's charge, Spell4 85469"
  // The charge's area, Spell4AoeTargetConstraints 335 and TelegraphDamage 16212, is read
  // with its cast time: a `Charged` attack holds both.
  let assert Charged(cast_ms:, ..) = turret.combat.attack.cast
    as "the spell is a charge, which has its area"
  assert cast_ms == 8000 as "Spell4 85469 has castTime 8000"
  assert turret.combat.attack.run_speed == 0.0
    as "a turret never moves, though a turret display may carry a run speed"
}

pub fn the_exile_turret_is_attackable_by_exiles_only_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction2Relationship 2943 (1441 to 167, Exile) is level 0 and 2944 (1441 to 166,
  // Dominion) level 10; `0x1403ad540` lets a player attack a unit up to level 7 and
  // `FactionDispositionFromLevel` reads 0 to 2 as Hostile.
  let selection =
    selected_with_the_turrets_kinds(rows: [
      turret_row(number: 1, creature: 73_494),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(turret) = dict.get(world.by_id, SpawnId(1))
    as "the turret starts"
  assert turret.combat.attackable == Attackable(exile: True, dominion: False)
    as "an Exile may attack it and a Dominion player may not"
  assert turret.combat.hostile_to == Hostile(exile: True, dominion: False)
    as "it fights an Exile on sight and leaves a Dominion player alone"
  // Faction2Relationship 2946 (1442 to 166) is level 0 and 2947 (1442 to 167) level 10.
  let selection =
    selected_with_the_turrets_kinds(rows: [
      turret_row(number: 1, creature: 74_862),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(turret) = dict.get(world.by_id, SpawnId(1))
    as "the Dominion's turret starts"
  assert turret.combat.attackable == Attackable(exile: False, dominion: True)
    as "the other turret is the Dominion's to attack"
  assert turret.combat.hostile_to == Hostile(exile: False, dominion: True)
    as "and fights a Dominion player on sight"
}

pub fn a_turret_row_without_its_own_kind_stays_an_object_test() -> Nil {
  use <- owned_test.run(60_000)
  // The world database holds 241 type 13 rows, 40 of faction 170; a creature with no
  // creature_kind row keeps being sent as an object, which is not built.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        entity_type: 13,
        faction_id: 170,
        base_faction_id: 170,
      ),
    ])
  assert selection.refusals == [] as "the row passes the client's checks"
  assert started(selection) == [] as "no creature starts"
  assert list.map(spawn_support.objects_in(selection), fn(object) { object.id })
    == [SpawnId(1)]
    as "the row is sent as an object"
  let assert [coverage] = selection.coverage as "one world"
  assert coverage.objects_sent
    == list.zip(spawn.object_types, [0, 0, 0, 0, 0, 1, 0, 0, 0])
    as "counted as a type 13 object"
}

pub fn a_creature_without_a_chosen_faction_keeps_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73464, the Virtual Battle Beast, has factionId 1441; the only chosen
  // faction is the boss's.
  let selection =
    selected_choosing(
      rows: [spawn_support.beast_row(number: 1)],
      factions: the_boss_is_given_233(),
    )
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1)) as "the beast starts"
  assert beast.faction_id == 1441 && beast.base_faction_id == 1441
    as "no creature_faction row for 73464, so its own faction stands"
}

pub fn a_summoned_creature_takes_its_chosen_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  // The summon is checked as a start is. The boss's own faction 219 is Friendly to
  // both player factions; with no chosen faction it is a creature that fights on
  // sight, and with its chosen 233 it takes that faction.
  let tables = character_tables.content_tables()
  let checks = fn(factions) {
    spawn.summon_checks(
      kills: set.new(),
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      factions:,
      vendor_creatures: set.new(),
    )
  }
  let summon = fn(factions) {
    spawn.summoned(
      checks: checks(factions),
      summoned: Summoned(
        id: SpawnId(-1),
        creature_id: Creature2Id(73_499),
        level: option.None,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 5968,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
      ),
    )
  }
  let assert Ok(unchosen) = summon(creature_faction.none())
    as "with no chosen faction the boss is summoned as a creature that fights on sight"
  assert unchosen.faction_id == 219
    && unchosen.combat.hostile_to
    == creature_combat.Hostile(exile: True, dominion: True)
    as "it keeps faction 219 and fights both factions on sight"
  let assert Ok(summoned) = summon(the_boss_is_given_233())
    as "with the chosen faction the boss is summoned"
  assert summoned.faction_id == 233 && summoned.base_faction_id == 233
    as "Faction2Relationship 746 names 233 for the boss; its Creature2 row says 219"
}

pub fn a_chosen_faction_replaces_a_base_faction_that_differs_from_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // A row whose faction is already the chosen one but whose base faction is
  // another still takes the chosen one as both.
  let boss =
    spawn.Row(
      ..the_boss_row(number: 1, factions: creature_faction.none()),
      faction_id: 233,
      base_faction_id: 219,
    )
  let selection =
    selected_choosing(rows: [boss], factions: the_boss_is_given_233())
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(started_boss) = dict.get(world.by_id, SpawnId(1))
    as "the boss starts"
  assert started_boss.faction_id == 233 && started_boss.base_faction_id == 233
    as "the chosen faction is both the faction and the base faction"
}

pub fn a_creature_row_placed_as_part_of_a_map_object_starts_with_the_link_and_no_run_speed_test() -> Nil {
  use <- owned_test.run(60_000)
  // World database spawn 10663, a Thrasher Fern, is placed as part of the map object
  // 1238827 (`active_prop_id`). The second row is the same creature with no link and
  // shares its creature, level, display and faction, so the load must not hand it the
  // first row's combat values.
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        world_object_id: 1_238_827,
      ),
      spawn_support.beast_row(number: 2),
    ])
  assert selection.refusals == [] as "both rows pass the client's checks"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(linked) = dict.get(world.by_id, SpawnId(1))
    as "the linked row starts"
  let assert Ok(free) = dict.get(world.by_id, SpawnId(2))
    as "the unlinked row starts"
  assert linked.world_object_id == 1_238_827 && free.world_object_id == 0
    as "each spawn carries its row's link"
  assert linked.combat.attack.run_speed == 0.0
    as "a creature placed with a map object never moves, though its display's runLand is 10"
  assert free.combat.attack.run_speed == 10.0
    as "the same creature with no link runs at its display's runLand 10 (Creature2DisplayInfo 26565)"
}

/// QuestObjective 9659 (type 12) names Creature2 27768, 21324 and 21354 name 73419,
/// and 21325 and 21356 name 73735; Creature2 28112 and 73619 are named by no
/// objective (the fixture's `QuestObjective` rows). A captive is a spawn at the
/// key's x and z, within 0.01 m, whether a creature or a static object.
pub fn captives_key_on_static_objects_too_and_leave_out_a_neighbour_a_type_12_objective_names_test() -> Nil {
  use <- owned_test.run(5000)
  let at = fn(x: Float, z: Float, up: Float) {
    place_support.at(
      world_id: 3460,
      world_zone_id: spawn_support.warfare_woods,
      x:,
      y: up,
      z:,
    )
  }
  let creature = fn(number, creature, place) {
    creature_spawn.Spawn(
      ..spawn_support.battle_beast(number:, x: 0.0),
      creature_id: Creature2Id(creature),
      place:,
    )
  }
  let object = fn(number, creature, place) {
    StaticObject(
      ..spawn_support.holoring(number:, place:),
      creature_id: Creature2Id(creature),
    )
  }
  let world =
    spawn.world_spawns(
      spawns: [
        creature(2, 28_112, at(0.0, 0.0, 0.07)),
        creature(6, 27_768, at(5000.0, 0.0, 0.0)),
        creature(7, 28_112, at(5000.0, 0.0, 0.07)),
      ],
      objects: [
        object(1, 73_419, at(0.0, 0.0, 0.0)),
        object(3, 73_619, at(0.0, 0.0, 2.3)),
        object(4, 73_735, at(0.0, 0.0, 0.0)),
        object(5, 73_619, at(0.02, 0.0, 0.0)),
      ],
    )
  let found = spawn.captives(world:, tables: character_tables.shared())
  assert dict.get(found, SpawnId(1)) == Ok([SpawnId(2), SpawnId(3)])
    as "a static key has the creature and the static neighbour at its x and z, in spawn id order; 73735, which an objective names, is none, and 73619 0.02 m off in x is none"
  assert dict.get(found, SpawnId(6)) == Ok([SpawnId(7)])
    as "a creature key keeps its captive"
  assert dict.get(found, SpawnId(3)) == Error(Nil)
    as "a spawn whose creature no objective names is no key"
}

/// A quest's giver or receiver stands after the object beside it is used (Creature2
/// questIdGiven00 to 24 and questIdReceive00 to 24; the fixture's rows): 12321 gives quest
/// 3655 and receives none, 12737 receives quest 3668 and gives none, and 28112 and 73619 do
/// neither. 73419 is the used object's creature (QuestObjective type 12).
pub fn a_quest_person_beside_a_used_object_is_no_captive_test() -> Nil {
  use <- owned_test.run(5000)
  let place =
    place_support.at(
      world_id: 3460,
      world_zone_id: spawn_support.warfare_woods,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    )
  let trap =
    StaticObject(
      ..spawn_support.holoring(number: 1, place:),
      creature_id: Creature2Id(73_419),
    )
  let creature = fn(creature) {
    creature_spawn.Spawn(
      ..spawn_support.battle_beast(number: 2, x: 0.0),
      creature_id: Creature2Id(creature),
      place:,
    )
  }
  let static = fn(creature) {
    StaticObject(
      ..spawn_support.holoring(number: 2, place:),
      creature_id: Creature2Id(creature),
    )
  }
  let beside_a_creature = fn(number) {
    spawn.world_spawns(spawns: [creature(number)], objects: [trap])
  }
  let beside_an_object = fn(number) {
    spawn.world_spawns(spawns: [], objects: [trap, static(number)])
  }
  let goes = Ok([SpawnId(2)])
  let stays = Error(Nil)
  let rows = [
    #("a giver stays", beside_a_creature(12_321), stays),
    #("a receiver stays", beside_a_creature(12_737), stays),
    #("a person who is neither goes", beside_a_creature(28_112), goes),
    #("a static object that is neither goes", beside_an_object(73_619), goes),
  ]
  list.each(rows, fn(row) {
    let #(name, world, expected) = row
    let found = spawn.captives(world:, tables: character_tables.shared())
    assert dict.get(found, SpawnId(1)) == expected as name
  })
}

// ------------------------------------------ a creature's specials
//
// The spells a creature casts besides its attack, as the content load works them out
// (`genesis_prime/shared/creature/spawn`, `creature_combat.Special`), on the Virtual Battle Beast
// (Creature2 73464) given a kind with specials. Expected values come from these places.
// - Earthen Roar, Spell4 55317: castTime 3000; SpellPhase 11191 (phaseDelay 2500) and 11192
//   (500), so the gos fall at 2500 and 3000 ms; the one damage row 131967 has phaseFlags 2,
//   go 1, the last; the NpcExecutionDelay row 131968 (targetFlags 1, durationTime 1000,
//   phaseFlags 0xffff0002) names go 1. Its hit shape is TelegraphDamage 7880, a cone
//   (shape 4) from 0.0 to 5.5 over 40 degrees on the caster, under the area row
//   Spell4AoeTargetConstraints 116, maxRange 10.0.
// - Crash, Spell4 55296: SpellPhase delays 2800 and 200, so gos at 2800 and 3000 ms
//   (`table_rows -- SpellPhase spell4IdOwner=55296`).
// - Haymaker, Spell4 66285: castTime 3033, SpellPhase delays 0, 2500 and 200, so gos at 0,
//   2500 and 2700 ms; the damage row 166493 (phaseFlags 4) and the delay row 166492
//   (durationTime 1500, phaseFlags 0xffff0004) name go 2, the last.
// - The Beast is level 1 with Strength 10.4668 (the creature trace above): the damage row
//   131967 has Physical damage and weights Strength and Assault Power 1.0 each
//   (parameterType 1 and 12, parameterValue 1.0), so its stat part is 1.0 x 10.4668 x 2 =
//   20.93, rounded to 21, under c = 170 (GameFormula 712: level x 70 + 100), as the
//   attack's 12 is worked out from 0.55 x 10.4668 x 2 = 11.51.
// - Spell4 85469, the Sim-Turret's charge: castTime 8000, a rectangle 30 long
//   (TelegraphDamage 16212) under the area row 335, maxRange 30.0.

/// The Beast of spawn 1 with these specials in its kind.
fn special_beast(spell4_ids spell4_ids: List(Int)) -> creature_spawn.Spawn {
  let selection =
    spawn.select(
      kills: set.new(),
      rows: [spawn_support.beast_row(number: 1)],
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds_with_beast_specials(spell4_ids:),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert selection.refusals == [] as "the Beast's row is taken"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1)) as "spawn 1 starts"
  beast
}

/// The one special the Beast carries: its charge and its cooldown.
fn the_special_of(
  beast beast: creature_spawn.Spawn,
) -> creature_combat.Special {
  let assert [special] = beast.combat.specials
    as "the kind lists one special and the spawn carries it"
  special
}

pub fn a_special_carries_the_gos_of_its_phases_and_strikes_at_the_last_test() -> Nil {
  use <- owned_test.run(60_000)
  let roar = the_special_of(beast: special_beast(spell4_ids: [55_317]))
  assert roar.attack.spell4_id == Spell4Id(55_317)
  assert roar.cooldown_ms == 10_000 as "the kind's cooldown, a guess"
  let assert Charged(cast_ms:, gos:, hold_ms:, ..) = roar.attack.cast
    as "a spell with a cast time is a charge"
  assert cast_ms == 3000 as "Spell4 55317 has castTime 3000"
  assert go_blows(gos) == [#(2500, None), #(3000, Some([131_967]))]
    as "SpellPhase 11191 and 11192: delays 2500 and 500, the running sum; the damage row's phaseFlags 2 is go 1, the last"
  assert hold_ms == 1000
    as "Spell4Effects 131968: NpcExecutionDelay, delayTime 0, durationTime 1000, naming go 1"
  let assert Charged(gos: crash_gos, ..) =
    the_special_of(beast: special_beast(spell4_ids: [55_296])).attack.cast
  assert go_blows(crash_gos) == [#(2800, None), #(3000, Some([131_925]))]
    as "SpellPhase of Spell4 55296: delays 2800 and 200; its damage row 131925 has phaseFlags 2, go 1"
}

/// Each go's time and, for a go that strikes, the Spell4Effects ids it strikes with.
fn go_blows(
  gos: List(creature_combat.Go),
) -> List(#(Int, option.Option(List(Int)))) {
  list.map(gos, fn(go) {
    #(go.at_ms, option.map(go.strike, fn(strike) { strike.spell4_effects_ids }))
  })
}

pub fn a_special_follows_its_gos_when_they_end_before_the_cast_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let haymaker = the_special_of(beast: special_beast(spell4_ids: [66_285]))
  let assert Charged(cast_ms:, gos:, hold_ms:, ..) = haymaker.attack.cast
  assert cast_ms == 3033 as "Spell4 66285 has castTime 3033"
  assert go_blows(gos) == [#(0, None), #(2500, None), #(2700, Some([166_493]))]
    as "the delays 0, 2500 and 200 sum to 2700, below the cast time; the damage row 166493 (phaseFlags 4) is go 2"
  assert hold_ms == 1500
    as "Spell4Effects 166492: durationTime 1500, phaseFlags 0xffff0004 names go 2"
}

pub fn a_cast_with_no_area_row_keeps_its_gos_hold_and_cast_time_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each spell has spell4AoeTargetConstraintsId 0 and loads as a cast at its target; its gos, hold
  // and cast time are the plan's, as for an area cast: the running sum of the SpellPhase delays
  // (`table_rows -- SpellPhase spell4IdOwner=N`), the hold of the NpcExecutionDelay rows (none
  // of the three has one), and the Spell4 castTime. The row of a go that strikes is the one
  // whose phaseFlags names it.
  let stun = the_special_of(beast: special_beast(spell4_ids: [57_627]))
  let assert TargetAlone(cast_ms:, gos:, hold_ms:) = stun.attack.cast
    as "a spell with no area row aimed at its target is a cast at it"
  assert cast_ms == 1000 as "Spell4 57627 has castTime 1000"
  assert go_blows(gos) == [#(0, None), #(400, Some([137_743])), #(1000, None)]
    as "SpellPhase delays 0, 400 and 600 sum to 0, 400 and 1000; damage row 137743 and the Stun state 138106 have phaseFlags 2, go 1"
  assert hold_ms == 0 as "Spell4 57627 has no NpcExecutionDelay row"
  assert stun.attack.reach >. 25.0 && stun.attack.adds_target_radius
    as "the reach is the spell's targetMaxRange 25 and the creature's radius, and the target's"
  let drag = the_special_of(beast: special_beast(spell4_ids: [57_057]))
  let assert TargetAlone(
    cast_ms: drag_cast_ms,
    gos: drag_gos,
    hold_ms: drag_hold,
  ) = drag.attack.cast
    as "Spell4 57057 is a cast at its target"
  assert drag_cast_ms == 2250 as "Spell4 57057 has castTime 2250"
  assert list.map(drag_gos, fn(go) { go.at_ms }) == [0, 100, 500, 1000, 2250]
    as "SpellPhase delays 0, 100, 400, 500 and 1250 sum to these"
  let assert [first, second, _, fourth, last] = drag_gos as "five gos"
  assert #(first.strike, last.strike) == #(None, None)
    as "no row names go 0 or the last go"
  assert option.map(second.strike, fn(strike) { strike.spell4_effects_ids })
    == Some([136_015])
    as "damage 136015 has phaseFlags 2, go 1"
  assert option.map(fourth.strike, fn(strike) {
      list.map(strike.states, fn(state) { state.effect_id })
    })
    == Some([136_418])
    as "state 136418 has phaseFlags 8, go 3"
  assert drag_hold == 0 as "Spell4 57057 has no NpcExecutionDelay row"
  let attack = the_special_of(beast: special_beast(spell4_ids: [79_582]))
  let assert TargetAlone(
    cast_ms: attack_cast_ms,
    gos: attack_gos,
    hold_ms: attack_hold,
  ) = attack.attack.cast
    as "Spell4 79582 is a cast at its target"
  assert attack_cast_ms == 0 as "Spell4 79582 has castTime 0"
  assert go_blows(attack_gos) == [#(0, Some([209_642]))]
    as "no SpellPhase row: one go at 0, named by damage row 209642 (phaseFlags 1) and state 209644 (-1)"
  assert attack_hold == 0 as "Spell4 79582 has no NpcExecutionDelay row"
  // A kind built without `creature_attack.special_checked` (this one lists the special
  // directly) still gets the aim checked by the load: 42588 has no area row and draws a telegraph.
  let unchecked =
    spawn.select(
      kills: set.new(),
      rows: [spawn_support.beast_row(number: 1)],
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds_with_beast_specials(spell4_ids: [42_588]),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert list.map(unchecked.refusals, fn(refusal) { refusal.rule })
    == [
      "Creature2 73464's attack: Spell4 42588 has no area row (spell4AoeTargetConstraintsId 0), so its telegraph selects nobody, and it is not aimed at its cast's own target alone: Spell4Telegraph 6458 draws a telegraph the load does not place",
    ]
    as "a special with no area row that is not aimed at its target alone fails the load, checked or not"
}

pub fn a_special_with_a_cast_time_of_0_is_charged_with_the_gos_of_its_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each case is a spell with castTime 0 (`table_rows -- Spell4 N`) as the Beast's special: its
  // gos from `table_rows -- SpellPhase spell4IdOwner=N` (the running sum of the delays; the
  // pulses of a channel: channelInitialDelay 250, channelMaxTime 2000, channelPulseTime 250; the
  // cast time, 0, when it has neither), the blows each strikes with from `-- Spell4Effects
  // spellId=N` (the damage rows' phaseFlags name the gos), and the hold from the
  // NpcExecutionDelay row at the last go.
  [
    #(
      "Savage Shred: delays 0, 1, 199, 500, 500, 500 and 1100, the first go at 0; 67447 to 67451 name gos 2 to 6",
      34_252,
      [
        #(0, None),
        #(1, None),
        #(200, Some([67_447])),
        #(700, Some([67_448])),
        #(1200, Some([67_449])),
        #(1700, Some([67_450])),
        #(2800, Some([67_451])),
      ],
      1200,
    ),
    #(
      "Ground Pound: delays 200, 466, 434 and 500; 67504 to 67507 name gos 0 to 3",
      34_262,
      [
        #(200, Some([67_504])),
        #(666, Some([67_505])),
        #(1100, Some([67_506])),
        #(1600, Some([67_507])),
      ],
      1000,
    ),
    #(
      "Suppressing Fire: eight pulses 250 ms apart; 123152 (phaseFlags -1) names all, and its one hit row, 7108 (0 to 1,500 ms), is drawn at the first six",
      52_150,
      [
        #(250, Some([123_152])),
        #(500, Some([123_152])),
        #(750, Some([123_152])),
        #(1000, Some([123_152])),
        #(1250, Some([123_152])),
        #(1500, Some([123_152])),
        #(1750, None),
        #(2000, None),
      ],
      0,
    ),
    #(
      "Fighting Dirty: no SpellPhase row, so one go at the cast time, 0, with 177440",
      70_136,
      [#(0, Some([177_440]))],
      0,
    ),
  ]
  |> list.each(fn(found) {
    let #(reason, spell4_id, expected_gos, expected_hold_ms) = found
    let assert Charged(cast_ms:, gos:, hold_ms:, ..) =
      the_special_of(beast: special_beast(spell4_ids: [spell4_id])).attack.cast
      as { reason <> ": a special is a charge whatever its cast time" }
    assert cast_ms == 0 as { reason <> ": castTime 0" }
    assert go_blows(gos) == expected_gos as { reason <> ": gos" }
    assert hold_ms == expected_hold_ms as { reason <> ": hold" }
  })
}

pub fn the_attacks_role_decides_whether_a_cast_time_of_0_is_instant_or_charged_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 34252 has castTime 0 and 33251 (`[AUTO-ATTACK]`) too. The kind's list decides: an
  // auto-attack or an alternate strikes at once, a special is a cast with its own gos.
  assert the_special_of(beast: special_beast(spell4_ids: [34_252])).attack.cast
    != creature_combat.Instant
    as "34252 listed as a special is a charge"
  assert autos_beast(spell4_ids: [34_252]).combat.attack.cast
    == creature_combat.Instant
    as "34252 listed as the kind's auto-attack is instant"
  let assert [alternate] =
    autos_beast(spell4_ids: [33_251, 34_252]).combat.alternates
    as "the kind lists one alternate and the spawn carries it"
  assert alternate.cast == creature_combat.Instant
    as "34252 listed as an alternate auto-attack is instant"
  assert autos_beast(spell4_ids: [33_251]).combat.attack.cast
    == creature_combat.Instant
    as "the kind's auto-attack 33251 is instant"
}

pub fn an_auto_attack_with_a_cast_time_has_one_go_though_another_kind_lists_its_spell_as_a_special_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 55317 has castTime 3000 and a plan of two gos, 2500 and 3000 ms
  // (`table_rows -- SpellPhase spell4IdOwner=55317`). One kind lists it as a special; the
  // Beast's kind lists it as the auto-attack, which has the one go at its cast time and
  // strikes with every applied row.
  let autos = spawn_support.kinds_with_beast_autos(spell4_ids: [55_317])
  let specials =
    spawn_support.kinds_with_specials(creature_id: 1, spell4_ids: [55_317])
  let selection =
    spawn.select(
      kills: set.new(),
      rows: [spawn_support.beast_row(number: 1)],
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: Kinds(
        ..autos,
        by_creature: dict.merge(autos.by_creature, specials.by_creature),
      ),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert selection.refusals == [] as "the Beast's row is taken"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1)) as "spawn 1 starts"
  let assert Charged(gos:, ..) = beast.combat.attack.cast
    as "a cast time above 0 is a charge"
  assert go_blows(gos) == [#(3000, Some([131_967]))]
    as "one go at the cast time, striking with the row 131967"
}

pub fn a_charge_carries_the_draws_the_anchor_and_the_aim_bit_of_its_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each case is a spell as a creature's charge, read from its rows: its anchor is how the
  // client places its hit rows (flag 0x4000 or 0x1000: fixed where the 0x7ff puts them; neither:
  // on the caster each frame), its aim bit is Spell4.propertyFlags 0x2 (55317: 0x800000,
  // 85469: 0x40002, 52448: 0xc00000, 44466: 0xc00002), and its draws are the rows of
  // Spell4Telegraph the client makes (TelegraphDamage 7880; 16212; 7178 and 7182, both 0x1000;
  // 3985, flags 0x1000000).
  let turret_charge =
    spawn_support.sim_turret(
      number: 1,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    ).combat.attack.cast
  let charge_of = fn(spell4_id) {
    the_special_of(beast: special_beast(spell4_ids: [spell4_id])).attack.cast
  }
  [
    #(
      "Earthen Roar: a 0x4000 caster row, the aim not followed",
      charge_of(55_317),
      area.FixedAtCaster,
      False,
      [7880],
    ),
    #(
      "the Sim-Turret's charge: a client-placed row, the aim followed",
      turret_charge,
      area.FollowsCaster,
      True,
      [16_212],
    ),
    #("52448: 0x1000 rows only", charge_of(52_448), area.FixedAtCaster, False, [
      7178,
      7182,
    ]),
    #(
      "44466: a client-placed row, the aim followed",
      charge_of(44_466),
      area.FollowsCaster,
      True,
      [3985],
    ),
  ]
  |> list.each(fn(found) {
    let #(reason, cast, anchor, aims_at_target, draws) = found
    let assert Charged(anchor: held, aims_at_target: aims, draws: drawn, ..) =
      cast
      as { reason <> ": the spell is a charge" }
    assert held == anchor as { reason <> ": anchor" }
    assert aims == aims_at_target as { reason <> ": aim bit" }
    assert list.map(drawn, fn(draw) { draw.telegraph_damage_id }) == draws
      as { reason <> ": draws" }
  })
}

/// The charge of the Yeti Snowstalker (Creature2 51126) with the special `spell4_id`.
fn yeti_charge(spell4_id: Int) -> creature_combat.Cast {
  yeti_charge_over(tables: character_tables.content_tables(), spell4_id:)
}

/// The charge of the Yeti Snowstalker with the special `spell4_id` over these content tables.
fn yeti_charge_over(
  tables tables: store.Tables,
  spell4_id spell4_id: Int,
) -> creature_combat.Cast {
  let assert Ok(yeti) =
    spawn_support.special_creature_over(
      tables:,
      number: 1,
      creature_id: 51_126,
      spell4_id:,
    )
    as "the Yeti Snowstalker takes the special"
  the_special_of(beast: yeti).attack.cast
}

/// A cone of 5.5 metres over 20 degrees from the caster, turned `turn` degrees: Ice Breath's
/// TelegraphDamage rows 7956 (+10) and 7957 (-10).
fn ice_breath_cone(turn turn: Float) -> area.Placement {
  area.Placement(
    shape: area.Cone(inner: 0.0, outer: 5.5, degrees: 20.0),
    ahead: 0.0,
    aside: 0.0,
    turn_degrees: turn,
  )
}

pub fn a_special_charge_carries_each_gos_blows_and_hit_shapes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Ice Breath 55635: the damage row 132757 (phaseFlags 6) names gos 1 and 2 of four, the delay
  // row 132758 the last, for 500 ms; its rows 7956 and 7957 are the cone turned +10, then -10.
  let assert Charged(gos:, hold_ms:, inside:, anchor:, ..) = yeti_charge(55_635)
    as "Ice Breath is a charge"
  assert gos
    == [
      creature_combat.Go(
        at_ms: 2600,
        strike: None,
        move: None,
        phase: 0,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 3000,
        strike: Some(creature_combat.GoStrike(
          spell4_effects_ids: [132_757],
          inside: area.InsideShapes([ice_breath_cone(turn: 10.0)]),
          states: [],
          faced: None,
        )),
        move: None,
        phase: 1,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 3500,
        strike: Some(creature_combat.GoStrike(
          spell4_effects_ids: [132_757],
          inside: area.InsideShapes([ice_breath_cone(turn: -10.0)]),
          states: [],
          faced: None,
        )),
        move: None,
        phase: 2,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 3800,
        strike: None,
        move: None,
        phase: 3,
        turn: None,
        starts: [],
      ),
    ]
    as "the blow of row 132757 at gos 1 and 2, each with its own cone, and no strike at gos 0 and 3"
  assert hold_ms == 500 as "Spell4Effects 132758 holds 500 ms"
  assert inside
    == area.InsideShapes([
      ice_breath_cone(turn: 10.0),
      ice_breath_cone(turn: -10.0),
    ])
    as "the charge's own shape is the union of the cast's cones"
  assert anchor == area.FixedAtCaster as "both rows have flag 0x1000"
  let assert Charged(gos: other_gos, ..) = yeti_charge(45_951)
    as "Spell4 45951 is a charge"
  assert other_gos
    == [
      creature_combat.Go(
        at_ms: 200,
        strike: None,
        move: None,
        phase: 0,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 1000,
        strike: Some(creature_combat.GoStrike(
          spell4_effects_ids: [107_436],
          inside: area.InsideShapes([
            area.Placement(
              shape: area.Box(width: 2.0, length: 4.0),
              ahead: 4.0,
              aside: 0.0,
              turn_degrees: 0.0,
            ),
          ]),
          states: [],
          faced: None,
        )),
        move: None,
        phase: 1,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 1200,
        strike: None,
        move: None,
        phase: 2,
        turn: None,
        starts: [],
      ),
      creature_combat.Go(
        at_ms: 1800,
        strike: Some(creature_combat.GoStrike(
          spell4_effects_ids: [107_454],
          inside: area.InsideShapes([
            area.Placement(
              shape: area.Circle(radius: 4.0),
              ahead: 0.0,
              aside: 0.0,
              turn_degrees: 0.0,
            ),
          ]),
          states: [],
          faced: None,
        )),
        move: None,
        phase: 3,
        turn: None,
        starts: [],
      ),
    ]
    as "Spell4Effects 107436 (phaseFlags 2) strikes go 1 inside row 4664's box and 107454 (phaseFlags 8) go 3 inside row 4665's circle"
  // A charge that is not a special has one go, at its cast time, that strikes with every blow
  // and the charge's own shape: the Sim-Turret's Spell4 85469 has the one damage row 224644
  // (`table_rows -- Spell4Effects spellId=85469`).
  let assert Charged(cast_ms:, gos: turret_gos, inside: turret_inside, ..) =
    spawn_support.sim_turret(
      number: 1,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    ).combat.attack.cast
    as "the turret's attack is a charge"
  assert turret_gos
    == [
      creature_combat.Go(
        at_ms: cast_ms,
        strike: Some(creature_combat.GoStrike(
          spell4_effects_ids: [224_644],
          inside: turret_inside,
          states: [],
          faced: None,
        )),
        move: None,
        phase: 0,
        turn: None,
        starts: [],
      ),
    ]
    as "one go at the cast time, with the attack's blow and the charge's own shape"
}

/// The Sim-Turret's Spell4 85469 with a state row added beside its damage row 224644: a copy of
/// that row made a Knockdown (effectType 4, state 8, aimed at a foe, 2,000 ms) with the given
/// `delayTime`. Synthetic: no retail auto-attack spell with a cast time holds a state row
/// (`table_rows -- Spell4Effects spellId=85469`, 86978 and 5649: types 8 and 17 only).
fn turret_with_a_state_row(
  delay_ms delay_ms: Int,
  body body: fn(creature_spawn.Spawn) -> a,
) -> a {
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 224_644,
    id: 224_699,
    with: [
      #("effectType", Integer(4)),
      #("targetFlags", Integer(4)),
      #("dataBits00", Integer(8)),
      #("durationTime", Integer(2000)),
      #("delayTime", Integer(delay_ms)),
    ],
  )
  body(spawn_support.sim_turret_over(
    tables: character_tables.content_over(tables),
    number: 1,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    ),
  ))
}

pub fn an_auto_attack_with_a_cast_time_carries_no_state_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature's states are a special's (`creature_attack.special_checked` reads them at
  // load); an auto-attack's strike carries its damage rows alone.
  use turret <- turret_with_a_state_row(delay_ms: 0)
  let assert Charged(gos:, ..) = turret.combat.attack.cast
    as "the turret's attack is a charge"
  assert list.flat_map(gos, fn(go) {
      case go.strike {
        Some(strike) -> strike.states
        None -> []
      }
    })
    == []
    as "a state row of an auto-attack's spell is not told"
}

pub fn an_auto_attack_whose_spell_holds_a_refused_state_row_still_spawns_test() -> Nil {
  use <- owned_test.run(60_000)
  // A state row with a delay is one the load refuses on a special (`StateDelayed`); on an
  // auto-attack it is not read, so the spawn does not fail on it.
  use turret <- turret_with_a_state_row(delay_ms: 1000)
  assert turret.combat.attack.spell4_id == Spell4Id(85_469)
    as "the turret spawns with its attack"
}

pub fn a_go_whose_damage_rows_all_fail_the_creatures_difficulty_strikes_no_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 132757 (Ice Breath's damage row) is given the caster prerequisite
  // 30527, the one of Spell4Effects 184777: a type 179 condition of difficulty at least 7, which
  // the Yeti Snowstalker's difficulty 4 fails (`creature_attack.applying`, `0x14049eeb0`).
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 132_757,
    with: [#("prerequisiteIdCasterApply", Integer(30_527))],
  )
  let assert Charged(gos:, hold_ms:, ..) =
    yeti_charge_over(
      tables: character_tables.content_over(tables:),
      spell4_id: 55_635,
    )
    as "Ice Breath is still a charge"
  assert list.map(gos, fn(go) { #(go.at_ms, go.strike) })
    == [#(2600, None), #(3000, None), #(3500, None), #(3800, None)]
    as "both damage gos have no blow left, so no go strikes, and the cast still has its four gos"
  assert hold_ms == 500 as "and its hold"
}

/// The properties of the spawn's creature with the multiplier of its Physical damage
/// (UnitProperty2 141, DamageDealtMultiplier of damage type 1) doubled.
/// The creature's properties with UnitProperty2 `property` multiplied by `multiplier`, as an
/// effect on the creature would.
fn with_property_times(
  spawn spawn: creature_spawn.Spawn,
  property property: Int,
  multiplier multiplier: Float,
) -> unit_properties.Properties {
  let #(changed, _) =
    unit_properties.apply(
      properties: unit_properties.of_creature(
        bases: spawn.bases,
        level: spawn.level,
      ),
      source: unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(1)),
      modifier: unit_properties.Change(
        property: UnitProperty2Id(property),
        mode: 1,
        multiplier:,
        flat: 0.0,
        per_level: 0.0,
      ),
    )
  changed
}

/// The properties of the spawn's creature with the multiplier of its Physical damage
/// (UnitProperty2 141, DamageDealtMultiplier of damage type 1) doubled.
fn doubling_physical_damage(
  beast beast: creature_spawn.Spawn,
) -> unit_properties.Properties {
  with_property_times(spawn: beast, property: 141, multiplier: 2.0)
}

pub fn a_beast_without_deflect_keeps_no_deflect_after_its_properties_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let place =
    place_support.at(
      world_id: 3460,
      world_zone_id: spawn_support.warfare_woods,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    )
  let ordinary = spawn_support.beast_at(number: 1, place:)
  let never = spawn_support.beast_without_deflect_at(number: 1, place:)
  assert never.combat.defence.deflect_chance == 0.0
    as "the Beast that never deflects starts with a deflect chance of 0"
  assert spawn.values_of(
      spawn: ordinary,
      properties: doubling_physical_damage(beast: ordinary),
    ).combat.defence.deflect_chance
    >. 0.0
    as "an ordinary Beast's deflect chance is worked out again from its properties, to the client row's, above 0"
  assert spawn.values_of(
      spawn: never,
      properties: doubling_physical_damage(beast: never),
    ).combat.defence.deflect_chance
    == 0.0
    as "a property change works the never-deflecting Beast's deflect chance out again, and it is still 0"
}

/// The selection of the Beast of spawn 1 with these auto-attacks in turn in its kind.
fn autos_selection(spell4_ids spell4_ids: List(Int)) -> spawn.Selection {
  autos_selection_in(content: character_tables.content_tables(), spell4_ids:)
}

/// The same over these content tables.
fn autos_selection_in(
  content content: store.Tables,
  spell4_ids spell4_ids: List(Int),
) -> spawn.Selection {
  spawn.select(
    kills: set.new(),
    rows: [spawn_support.beast_row(number: 1)],
    tables: content,
    formulas: rating_support.formulas(),
    kinds: spawn_support.kinds_with_beast_autos(spell4_ids:),
    vendor_creatures: set.new(),
    factions: creature_faction.none(),
  )
}

/// The Beast of spawn 1 with these auto-attacks in turn in its kind.
fn autos_beast(spell4_ids spell4_ids: List(Int)) -> creature_spawn.Spawn {
  let selection = autos_selection(spell4_ids:)
  assert selection.refusals == [] as "the Beast's row is taken"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(beast) = dict.get(world.by_id, SpawnId(1)) as "spawn 1 starts"
  beast
}

/// The lead's one blow of the creature once its properties are worked out again from
/// `properties`: the effect's row, its damage type and its worked damage.
fn lead_blow(
  spawn spawn: creature_spawn.Spawn,
  properties properties: unit_properties.Properties,
) -> #(Int, Int, Int) {
  let assert [
    Blow(spell4_effects_id:, damage_type:, damage: Worked(damage), ..),
  ] = spawn.values_of(spawn:, properties:).combat.attack.offence.blows
    as "the lead's one blow is worked out"
  #(spell4_effects_id, damage_type, damage)
}

pub fn a_creature_strikes_with_the_stats_its_spawn_works_out_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24691 (difficulty 4) strikes with Plasma Shot 2764: row 185022 (Technology 0.3
  // and Assault Power 0.3, damage type 2), and Creature2 24176 (difficulty 3) with Slice
  // 2605: row 185020 (Dexterity and Assault Power 0.55, Physical). Each blow follows the
  // creature's own stat the row names, and no other: the punch 5649 reads Strength.
  let shooter =
    spawn_support.autos_creature(number: 1, creature_id: 24_691, spell4_ids: [
      2764,
    ])
  let #(effect, damage_type, plain) =
    lead_blow(
      spawn: shooter,
      properties: unit_properties.of_creature(
        bases: shooter.bases,
        level: shooter.level,
      ),
    )
  assert effect == 185_022 && damage_type == 2
    as "Plasma Shot's blow is row 185022, of damage type 2, as the client's table has it"
  assert plain > 0 as "and it strikes for something"
  let #(_, _, with_technology) =
    lead_blow(
      spawn: shooter,
      properties: with_property_times(
        spawn: shooter,
        property: 2,
        multiplier: 100.0,
      ),
    )
  assert with_technology > plain
    as "a hundredfold Technology (UnitProperty2 2) raises the blow: the row's stat is summed"
  let #(_, _, with_strength) =
    lead_blow(
      spawn: shooter,
      properties: with_property_times(
        spawn: shooter,
        property: 0,
        multiplier: 100.0,
      ),
    )
  assert with_strength == plain
    as "a hundredfold Strength does not: the row names no Strength"
  let reaper =
    spawn_support.autos_creature(number: 1, creature_id: 24_176, spell4_ids: [
      2605,
      2607,
    ])
  let #(slice, slice_type, slice_plain) =
    lead_blow(
      spawn: reaper,
      properties: unit_properties.of_creature(
        bases: reaper.bases,
        level: reaper.level,
      ),
    )
  assert slice == 185_020 && slice_type == 1
    as "Slice's blow is row 185020, Physical"
  let #(_, _, with_dexterity) =
    lead_blow(
      spawn: reaper,
      properties: with_property_times(
        spawn: reaper,
        property: 1,
        multiplier: 100.0,
      ),
    )
  assert with_dexterity > slice_plain
    as "a hundredfold Dexterity raises Slice's blow"
  let puncher =
    spawn_support.autos_creature(number: 1, creature_id: 24_691, spell4_ids: [
      5649,
    ])
  let #(punch, _, punch_plain) =
    lead_blow(
      spawn: puncher,
      properties: unit_properties.of_creature(
        bases: puncher.bases,
        level: puncher.level,
      ),
    )
  assert punch == 184_741 as "the punch of the same creature is row 184741"
  let #(_, _, punch_with_strength) =
    lead_blow(
      spawn: puncher,
      properties: with_property_times(
        spawn: puncher,
        property: 0,
        multiplier: 100.0,
      ),
    )
  assert punch_with_strength > punch_plain
    as "and it follows the creature's Strength, as before"
  let difficulty_4 =
    spawn_support.autos_creature(number: 1, creature_id: 24_691, spell4_ids: [
      34_361,
    ])
  let #(difficulty_4_effect, _, _) =
    lead_blow(
      spawn: difficulty_4,
      properties: unit_properties.of_creature(
        bases: difficulty_4.bases,
        level: difficulty_4.level,
      ),
    )
  assert difficulty_4_effect == 185_278
    as "Spell4 34361 takes row 185278 at difficulty 4 (185298 at difficulty 7: creature_attack_test)"
}

pub fn an_alternate_whose_damage_formula_follows_the_creatures_dexterity_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 6651's damage rows 185104 and 185116 read parameter types 2 (Dexterity) and 12
  // (Assault Power), so the spawn is taken in either order of 5649 and 6651, and the
  // alternate's blow is worked out again when the creature's Dexterity changes.
  assert autos_selection(spell4_ids: [5649, 6651]).refusals == []
    as "the spawn whose alternate reads Dexterity is taken"
  assert autos_selection(spell4_ids: [6651, 5649]).refusals == []
    as "and so is one whose lead reads it"
  let beast = autos_beast(spell4_ids: [5649, 6651])
  let blow_of = fn(spawn_values: creature_spawn.CreatureValues) {
    let assert [alternate] = spawn_values.combat.alternates
      as "the kind lists one alternate"
    assert alternate.spell4_id == Spell4Id(6651)
      as "the alternate is Spell4 6651"
    let assert [Blow(spell4_effects_id: 185_104, damage: Worked(damage), ..)] =
      alternate.offence.blows
      as "its blow is effect 185104"
    damage
  }
  let properties =
    unit_properties.of_creature(bases: beast.bases, level: beast.level)
  let before = blow_of(spawn.values_of(spawn: beast, properties:))
  let boosted =
    with_property_times(spawn: beast, property: 1, multiplier: 100.0)
  assert blow_of(spawn.values_of(spawn: beast, properties: boosted)) > before
    as "a hundredfold Dexterity (UnitProperty2 1) raises the blow: the sum reads it"
}

pub fn an_alternate_with_an_unread_damage_formula_refuses_the_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 6651's damage row 185104 (the Beast, difficulty 1, takes it) reads types 2 and
  // 12, both summed now; planted with type 8, the caster's maximum health, a vital kind the
  // creature formula does not read, it refuses the spawn.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_104,
    with: [#("parameterType00", Integer(8))],
  )
  let content = character_tables.content_over(tables:)
  let assert [Refusal(rule:, ..)] =
    autos_selection_in(content:, spell4_ids: [5649, 6651]).refusals
    as "the spawn whose alternate has an unread formula is refused"
  assert string.contains(rule, "185104")
    && string.contains(rule, "parameter type 8")
    as "the refusal names the effect and the parameter"
  let assert [Refusal(rule: lead_rule, ..)] =
    autos_selection_in(content:, spell4_ids: [6651, 5649]).refusals
    as "and so is one whose lead has it"
  assert lead_rule == rule
    as "the lead and an alternate are refused by one rule"
}

pub fn a_property_change_works_the_alternates_blows_out_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 5652's damage row for difficulty 1 is 184742, the same formula as 5649's 184741:
  // 12 at the Beast's level, 24 with the Physical damage multiplier doubled.
  let beast = autos_beast(spell4_ids: [5649, 5652])
  let blow = fn(damage) {
    Blow(
      spell4_effects_id: 184_742,
      damage_type: 1,
      damage: Worked(damage),
      delay_ms: 0,
      threat_multiplier: 1.0,
    )
  }
  let assert [alternate] = beast.combat.alternates
    as "the kind lists one alternate and the spawn carries it"
  assert alternate.spell4_id == Spell4Id(5652)
    && alternate.offence.blows == [blow(12)]
    as "the alternate's blow, beside the lead's 12"
  let values =
    spawn.values_of(spawn: beast, properties: doubling_physical_damage(beast:))
  let assert [doubled] = values.combat.alternates
  assert doubled.offence.blows == [blow(24)]
    as "the alternate's blow is worked out again from the doubled multiplier: 12 x 2"
  assert values.combat.attack.offence.blows
    == [
      Blow(
        spell4_effects_id: 184_741,
        damage_type: 1,
        damage: Worked(24),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]
    as "and the lead's too"
  assert doubled.reach == alternate.reach
    as "what no property sets stays the spawn's own"
}

pub fn a_property_change_works_the_special_blow_out_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let beast = special_beast(spell4_ids: [55_317])
  let blow = fn(damage) {
    Blow(
      spell4_effects_id: 131_967,
      damage_type: 1,
      damage: Worked(damage),
      delay_ms: 0,
      threat_multiplier: 1.0,
    )
  }
  assert the_special_of(beast:).attack.offence.blows == [blow(21)]
    as "1.0 x 10.4668 x 2 = 20.93, rounded to 21"
  assert beast.combat.attack.offence.blows
    == [
      Blow(
        spell4_effects_id: 184_741,
        damage_type: 1,
        damage: Worked(12),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]
    as "the attack's 12 beside it"
  let values =
    spawn.values_of(spawn: beast, properties: doubling_physical_damage(beast:))
  assert the_special_of(
      beast: creature_spawn.Spawn(..beast, combat: values.combat),
    ).attack.offence.blows
    == [blow(42)]
    as "the special's blow is worked out again from the doubled multiplier: 21 x 2"
  assert values.combat.attack.offence.blows
    == [
      Blow(
        spell4_effects_id: 184_741,
        damage_type: 1,
        damage: Worked(24),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]
    as "and the attack's blow too: 12 x 2"
  let assert Charged(gos:, ..) =
    the_special_of(beast: creature_spawn.Spawn(..beast, combat: values.combat)).attack.cast
  assert list.length(gos) == 2 as "what no property sets stays the spawn's own"
}

pub fn a_specials_reach_is_the_extent_of_its_hit_shapes_and_the_turrets_stays_30_test() -> Nil {
  use <- owned_test.run(60_000)
  let beast = special_beast(spell4_ids: [55_317, 85_469])
  let assert [roar, charge] = beast.combat.specials
  assert roar.attack.reach == 5.5
    as "TelegraphDamage 7880: a cone to 5.5, under the area row's maxRange 10.0"
  assert charge.attack.reach == 30.0
    as "the Sim-Turret's rectangle is 30 long, under the area row's maxRange 30.0"
  assert beast.combat.attack.reach == 8.0
    as "the attack's reach is the spell's targetMaxRange 5.0 plus the hit radius 3.0, as before"
  assert !beast.combat.attack.adds_target_radius
    as "an instant attack's reach never adds the target's radius"
  let turret =
    spawn_support.sim_turret(
      number: 1,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: spawn_support.warfare_woods,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  assert turret.combat.attack.reach == 30.0
    as "the turret's own charge keeps the area row's 30.0"
}

pub fn a_charge_on_its_target_reaches_as_far_as_the_spells_target_max_range_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client holds the gap between a caster's and a unit target's edges to
  // Spell4.targetMaxRange (`0x1403b2240`), so a cast on a unit starts within that range plus
  // both hit radii: the reach is that plus the caster's hit radius (the Eldan Security
  // Construct's display row 23881: 1.0), and the target's radius is added by the fight
  // (`adds_target_radius`). A targetMaxRange of 0 takes the area row's maxRange alone, a server
  // choice the client's check does not cover, with no radius of either unit. Rows by
  // `table_rows`: 55846 targetMaxRange 15; 55759 6; 46353 50 (area row 388, a circle of 5);
  // 61226 0 (area row 629, maxRange 60); 55317 a charge on its caster.
  [
    #(
      55_846,
      16.0,
      True,
      "15 plus the hit radius, over the area row 116's maxRange of 10",
    ),
    #(55_759, 7.0, True, "6 plus the hit radius"),
    #(
      46_353,
      51.0,
      True,
      "50 plus the hit radius, not capped by its area row or its shape",
    ),
    #(
      61_226,
      60.0,
      False,
      "targetMaxRange 0: the area row 629's maxRange, with no radius added",
    ),
    #(
      55_317,
      5.5,
      False,
      "a charge on its caster: the extent of its shapes, with no radius added",
    ),
  ]
  |> list.each(fn(found) {
    let #(spell4_id, reach, adds_target_radius, reason) = found
    let special =
      the_special_of(beast: spawn_support.special_creature(
        number: 1,
        creature_id: 25_986,
        spell4_id:,
      ))
    assert #(special.attack.reach, special.attack.adds_target_radius)
      == #(reach, adds_target_radius)
      as reason
  })
}

pub fn the_eldan_security_construct_loads_laser_bolt_with_its_circle_on_the_target_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Constructs share display group 26468 (47430, a vignette one, has faction 219, which is
  // friendly to both sides, so no spawn of it starts a fight). Laser Bolt (Spell4 55846):
  // castTime 3000, area row 116, one SpellPhase (11613, delay 3000, index 0) and one damage
  // row, so one strike go at 3000; its row 7874 is a circle of 4 (flags 0x905000, tt 2), fixed
  // at the target.
  list.each([25_986, 27_399], fn(creature_id) {
    let special =
      the_special_of(beast: spawn_support.special_creature(
        number: 1,
        creature_id:,
        spell4_id: 55_846,
      ))
    let assert Charged(
      cast_ms:,
      area: row,
      inside:,
      anchor:,
      draws:,
      gos:,
      aims_at_target:,
      ..,
    ) = special.attack.cast
      as "Laser Bolt is a charge"
    assert cast_ms == 3000
    assert anchor == area.FixedAtTarget as "tt 2 with 0x1000 and 0x4000"
    assert row.max_range == 10.0 as "area row 116"
    let circle_of_4 =
      area.InsideShapes(placements: [
        area.Placement(
          shape: area.Circle(radius: 4.0),
          ahead: 0.0,
          aside: 0.0,
          turn_degrees: 0.0,
        ),
      ])
    assert inside == circle_of_4
    assert draws
      == [
        telegraph_entries.Draw(
          telegraph_damage_id: 7874,
          placing: telegraph_entries.AtTelegraphPosition,
          target_type_flags: 2,
          ahead: 0.0,
          aside: 0.0,
          up: 0.0,
          turn_degrees: 0.0,
        ),
      ]
    assert gos
      == [
        creature_combat.Go(
          at_ms: 3000,
          strike: Some(creature_combat.GoStrike(
            spell4_effects_ids: [133_289],
            states: [],
            inside: circle_of_4,
            faced: None,
          )),
          move: None,
          phase: 0,
          turn: None,
          starts: [],
        ),
      ]
      as "SpellPhase 11613 at 3000 and the damage row 133289 (phaseFlags 1, go 0)"
    assert !aims_at_target as "propertyFlags 12582912 has no bit 0x2"
  })
}

/// The shared combat of Creature2 `creature_id`, started over these client rows and these
/// kinds.
fn combat_over(
  tables tables: store.Tables,
  creature_id creature_id: Int,
  kinds kinds: Kinds,
) -> creature_combat.Combat {
  let tables = character_tables.content_over(tables:)
  let assert [started] =
    spawn_support.started_over_kinds(
      tables:,
      rows: [spawn_support.creature_row_of(tables:, number: 1, creature_id:)],
      kinds:,
    )
    as "the creature starts"
  started.combat
}

/// Whether Creature2 `creature_id`, started over these client rows and these kinds, takes part
/// in combat.
fn fights_over(
  tables tables: store.Tables,
  creature_id creature_id: Int,
  kinds kinds: Kinds,
) -> Bool {
  combat_over(tables:, creature_id:, kinds:).fights
}

/// Whether the creature of Creature2 `creature_id`, standing as a started spawn over the client's
/// committed rows with these cells of its row changed and no row of its own in the kinds, takes
/// part in combat.
fn fights_with(
  creature_id creature_id: Int,
  changes changes: List(#(String, planted_table.Cell)),
) -> Bool {
  let kinds = spawn_support.kinds()
  case changes {
    [] -> fights_over(tables: character_tables.shared(), creature_id:, kinds:)
    _ -> {
      use tables <- fixture_tables.changed(
        table: "Creature2",
        id: creature_id,
        with: changes,
      )
      fights_over(tables:, creature_id:, kinds:)
    }
  }
}

pub fn a_creature_the_client_draws_dead_never_fights_unless_a_kill_objective_names_it_test() -> Nil {
  use <- owned_test.run(20_000)
  // The cells of uiFlags are the client's: 0x1AF holds bit 8 and 0xAF does not.
  let cases = [
    #(
      13_277,
      [],
      False,
      "uiFlags 0x1AF has bit 8: InitUnitFromCreate 0x140456960 draws it lying dead at health 0",
    ),
    #(50_716, [], False, "uiFlags 0x1AF, as 13277"),
    #(50_717, [], False, "uiFlags 0x1AF, as 13277"),
    #(
      13_277,
      [#("uiFlags", Integer(0xAF))],
      False,
      "bit 8 cleared with flags bit 0 and no attack row of its own: the creature never fights, a server choice",
    ),
    #(
      40_115,
      [],
      False,
      "Road Warrior: flags 0x6093 and activate spell 41294, uiFlags 0x12F with bit 8: the bit decides whatever the activate spell",
    ),
    #(
      8047,
      [],
      False,
      "Vault Data Crystal: flags bit 0 and uiFlags 47 without bit 8, and no attack row of its own: it never fights, a server choice",
    ),
    #(
      25_777,
      [],
      False,
      "the flavor spotlight: flags bit 0 (0x1403b44b0: a player cannot target it), faction 218 Hostile, no attack row: it never fights, a server choice",
    ),
    #(73_464, [], True, "the Virtual Battle Beast, an ordinary enemy"),
    #(73_465, [], True, "the Virtual Defense Dagun, an ordinary enemy"),
    #(
      37_723,
      [],
      True,
      "a kill target (QuestObjective 13958, type 2) with flags bit 0 (1073758225) and no attack row of its own: the kill objective keeps it fighting",
    ),
    #(
      37_723,
      [#("uiFlags", Integer(0x100))],
      True,
      "no client row holds a kill target with bit 8, so the row is edited to: the objective's kill rule keeps it in its fights",
    ),
  ]
  list.each(cases, fn(row) {
    let #(creature_id, changes, fights, reason) = row
    assert fights_with(creature_id:, changes:) == fights as reason
  })
}

pub fn a_creature_in_the_no_strike_set_starts_with_no_fight_whether_or_not_a_kill_objective_names_it_test() -> Nil {
  use <- owned_test.run(20_000)
  // The kinds hold the creatures the plan judges to never strike (a prop, a Jabbit or a
  // Splorg with no retail attack page); `combat_of` reads them for the fight. A stored, a
  // placed and an objective's row all start through the same check.
  let tables = character_tables.shared()
  let kinds_of = fn(no_strike) {
    Kinds(..spawn_support.kinds(), no_strike: set.from_list(no_strike))
  }
  assert fights_over(tables:, creature_id: 73_464, kinds: kinds_of([]))
    as "the Virtual Battle Beast fights when the set is empty"
  assert !fights_over(tables:, creature_id: 73_464, kinds: kinds_of([73_464]))
    as "a member starts with no fight"
  assert fights_over(tables:, creature_id: 73_464, kinds: kinds_of([73_465]))
    as "a creature that is not a member keeps its fight, whatever the set holds"
  assert fights_over(tables:, creature_id: 37_723, kinds: kinds_of([]))
    as "Creature2 37723, a kill target of QuestObjective 13958 with no attack row, fights today"
  assert !fights_over(tables:, creature_id: 37_723, kinds: kinds_of([37_723]))
    as "a kill-named member starts with no fight too (decision b of 2026-12-04)"
}

pub fn a_flavor_spotlight_with_flags_bit_0_and_no_recorded_strike_never_fights_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 25777: flags 16385 (bit 0, `0x1403b44b0`: a player cannot target it), faction
  // 218 (Hostile to both player factions), and no attack row of its own.
  assert !fights_over(
    tables: character_tables.shared(),
    creature_id: 25_777,
    kinds: spawn_support.kinds(),
  )
    as "bit 0 and no attack row of its own: no ring aggro, no approach, no strike"
}

pub fn a_creature_with_flags_bit_0_and_a_recorded_auto_attack_special_or_kind_row_still_fights_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 8047 has flags bit 0; each kinds value holds a row of its own for it, as the
  // retail record does (`creature_kind` `by_creature`). A kind row of its own is the
  // default's fields under its id.
  let cases = [
    #(
      spawn_support.kinds_with_autos(creature_id: 8047, spell4_ids: [5649]),
      "an auto-attack row",
    ),
    #(
      spawn_support.kinds_with_specials(creature_id: 8047, spell4_ids: [55_317]),
      "a special row",
    ),
    #(
      spawn_support.kinds_with_specials(creature_id: 8047, spell4_ids: []),
      "a kind row of its own",
    ),
  ]
  list.each(cases, fn(row) {
    let #(kinds, reason) = row
    assert fights_over(
      tables: character_tables.shared(),
      creature_id: 8047,
      kinds:,
    )
      as reason
  })
}

pub fn every_creature2_row_with_flags_bit_0_and_no_kind_row_or_kill_objective_stays_out_of_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = creature2.all(tables)
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  // Creature2 8047 is given a row of its own, so it is the one bit 0 creature with a row.
  let kinds =
    spawn_support.kinds_with_autos(creature_id: 8047, spell4_ids: [5649])
  let drawn_dead = fn(row: creature2.Creature2) {
    int.bitwise_and(row.ui_flags, 0x100) != 0
  }
  // The quest input is off: this property is about the bit 0 and lying-body cuts, and the cut of
  // a creature that gives or receives a quest has its own property below.
  let fights = fn(row: creature2.Creature2) {
    combatant.fights(
      kill_named:,
      has_attack_row: creature_kind.has_row(kinds:, creature2_id: row.id),
      no_strike: False,
      gives_or_receives_quest: False,
      creature: row,
    )
  }
  let with_bit_0 =
    list.filter(rows, fn(row) {
      int.bitwise_and(row.flags, 0x1) != 0 && !drawn_dead(row)
    })
  assert list.length(with_bit_0) == 30_954
    as "Creature2.tbl: 30,954 rows have flags bit 0 and not uiFlags bit 8"
  let stopped =
    list.filter(with_bit_0, fn(row) {
      !set.contains(kill_named, row.id) && row.id != 8047
    })
  let stopped_count = list.length(stopped)
  assert stopped_count == 30_892
    as "30,954 less the 61 a kill objective names and Creature2 8047, which has a row of its own"
  assert list.all(stopped, fn(row) { !fights(row) }) as "each stops fighting"
  let stopped_ids = set.from_list(list.map(stopped, fn(row) { row.id }))
  let others = list.filter(rows, fn(row) { !set.contains(stopped_ids, row.id) })
  assert list.all(others, fn(row) {
    fights(row)
    == {
      !combatant.refused_as_target(row)
      && { !drawn_dead(row) || set.contains(kill_named, row.id) }
    }
  })
    as "every other row fights as the lying-body rule decides, but for a row whose uiFlags have bit 0x4000, which never does"
  assert list.all(rows, fn(row) {
    combatant.area_pickable(kill_named:, creature: row)
    == {
      !list.contains([58_265, 58_281], row.id)
      && { !drawn_dead(row) || set.contains(kill_named, row.id) }
    }
  })
    as "no row's area pick follows its flags bit 0 or its attack row: the lying-body rule decides it, but for the two Ultraform Reapers, which no area picks"
}

pub fn a_creature_with_ui_flags_0x4000_keeps_its_area_pick_and_attackable_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client refuses a player's target click at such a creature (`SetPlayerTarget`,
  // 0x14055b0e0) and no rule read removes it from an area hit, so the load leaves who may
  // pick it or attack it as the lying-body rule and the faction have them (a stated gap in
  // `combatant.gaps`). The Virtual Battle Beast is an ordinary enemy.
  let combat_with = fn(ui_flags) {
    use tables <- fixture_tables.changed(table: "Creature2", id: 73_464, with: [
      #("uiFlags", Integer(ui_flags)),
    ])
    combat_over(tables:, creature_id: 73_464, kinds: spawn_support.kinds())
  }
  let plain = combat_with(0)
  let flagged = combat_with(0x4000)
  assert plain.fights && !flagged.fights
    as "the bit is the only difference: the flagged creature takes no part in combat"
  assert flagged.area_pickable == plain.area_pickable && flagged.area_pickable
    as "an area still picks it"
  assert flagged.attackable == plain.attackable
    as "its faction still says who may attack it"
  assert flagged.hostile_to == plain.hostile_to as "and who it is Hostile to"
  assert combat_with(0x4100).area_pickable == combat_with(0x100).area_pickable
    as "the bit changes no lying body's area pick: the lying-body rule alone decides it"
}

pub fn every_creature2_row_with_ui_flags_0x4000_stays_out_of_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  // The most arming inputs: an attack row of its own, and the row's own quest columns.
  let armed =
    creature2.all(tables)
    |> list.filter(combatant.refused_as_target)
    |> list.filter(fn(row) {
      combatant.fights(
        kill_named:,
        has_attack_row: True,
        no_strike: False,
        gives_or_receives_quest: creature_quest.gives_or_receives_quest(row),
        creature: row,
      )
    })
    |> list.map(fn(row) { row.id })
  assert armed == []
    as {
      "Creature2 rows with uiFlags bit 0x4000 that the server arms to fight: "
      <> string.join(list.map(armed, int.to_string), ", ")
    }
}

/// Whether `combatant.fights` lets the row in when a kill objective names it (`named`) or does not,
/// and when its creature has an attack row of its own (`armed`) or has none; the row's own quest
/// columns are read.
fn fights_in_combat_as(
  row row: creature2.Creature2,
  named named: Bool,
  armed armed: Bool,
) -> Bool {
  combatant.fights(
    kill_named: case named {
      True -> set.from_list([row.id])
      False -> set.new()
    },
    has_attack_row: armed,
    no_strike: False,
    gives_or_receives_quest: creature_quest.gives_or_receives_quest(row),
    creature: row,
  )
}

/// What a fixture row of Creature2 does in `combatant.fights` as the table holds it, with its
/// uiFlags bit 0x4000 set, and with it cleared where the row has it.
pub fn a_creature2_row_with_ui_flags_0x4000_stays_out_of_fights_over_the_fixture_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's SetPlayerTarget (0x14055b0e0, line 69 of its saved C) stops at a unit whose word at
  // 0x28 has 0x4000, the Creature2 uiFlags bit; `combatant.fights` reads that bit first, so the
  // inputs that arm a fight (an attack row of its own, a kill objective naming the creature, the
  // row's own quest columns) change nothing for a row that has it. `fights` is pure over the row
  // and these inputs, so a few rows of each kind decide it, where the sweep over every row of the
  // table (nightly) checks the table's own rows.
  let tables = fixture_tables.shared()
  let row_of = fn(id) {
    let assert Ok(row) =
      creature2.get(tables, Creature2Id(fixture_tables.root("Creature2", id)))
      as "the creature is a fixture row"
    row
  }
  let with_bit = fn(row: creature2.Creature2) {
    creature2.Creature2(..row, ui_flags: int.bitwise_or(row.ui_flags, 0x4000))
  }
  let without_bit = fn(row: creature2.Creature2) {
    creature2.Creature2(
      ..row,
      ui_flags: int.bitwise_and(row.ui_flags, int.bitwise_not(0x4000)),
    )
  }
  // Creature2 1939: flags bit 0 clear, no 0x4000, no quest column: with an attack row it fights.
  let plain = row_of(1939)
  assert fights_in_combat_as(row: plain, named: False, armed: True)
    as "a row with no uiFlags bit 0x4000 and an attack row fights"
  assert !fights_in_combat_as(row: with_bit(plain), named: False, armed: True)
    as "the bit is the only difference, so the row with it set never fights, attack row or not"
  // Creature2 4989: flags bit 0 set and no quest column, so only a kill objective keeps it in.
  let bystander = row_of(4989)
  assert !fights_in_combat_as(row: bystander, named: False, armed: False)
    as "a flags bit 0 row with no attack row and no kill objective stays out"
  assert fights_in_combat_as(row: bystander, named: True, armed: False)
    as "a kill objective that names it lets it in"
  assert !fights_in_combat_as(
    row: with_bit(bystander),
    named: True,
    armed: False,
  )
    as "the kill objective does not let in a row with uiFlags bit 0x4000"
  // Rows of the table that have the bit: 26326 (flags bit 0 clear), 4064 (flags bit 0 set) and
  // 19712 (flags bit 0 set, and it gives or receives a quest).
  list.each([26_326, 4064, 19_712], fn(id) {
    let row = row_of(id)
    assert int.bitwise_and(row.ui_flags, 0x4000) != 0
      as "the row has uiFlags bit 0x4000"
    assert !fights_in_combat_as(row:, named: True, armed: True)
      as "a row with uiFlags bit 0x4000 never fights, whatever names it or gives it an attack row"
    assert fights_in_combat_as(row: without_bit(row), named: True, armed: True)
      as "the same row with the bit cleared fights when a kill objective names it and it has an attack row"
  })
  assert creature_quest.gives_or_receives_quest(row_of(19_712))
    as "row 19712 gives or receives a quest, the arming input the sweep passes"
}

pub fn the_ui_flags_0x4000_sweep_covers_4221_creature2_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let rows = creature2.all(client_tables.shared())
  assert list.length(rows) == 56_369 as "Creature2.tbl holds 56,369 rows"
  assert list.count(rows, fn(row) { int.bitwise_and(row.ui_flags, 0x4000) != 0 })
    == 4221
    as "4,221 of them carry uiFlags bit 0x4000: the sweep never passes on an empty set"
}

pub fn every_creature2_row_that_gives_or_receives_a_quest_with_no_kind_row_or_kill_objective_stays_out_of_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  // No creature has a kind row here (`has_attack_row` is False for every row), so only a kill
  // objective keeps a creature that gives or receives a quest (a column questIdGiven00 to 24 or
  // questIdReceive00 to 24 that is not 0) in combat.
  let fights = fn(row: creature2.Creature2) {
    combatant.fights(
      kill_named:,
      has_attack_row: False,
      no_strike: False,
      gives_or_receives_quest: creature_quest.gives_or_receives_quest(row),
      creature: row,
    )
  }
  let #(givers, others) =
    list.partition(creature2.all(tables), fn(row) {
      list.any(creature_quest.quest_ids(row), fn(id) { id != 0 })
    })
  assert givers != []
    as "Creature2.tbl holds creatures that give or receive a quest"
  assert list.all(givers, fn(row) {
    fights(row)
    == { set.contains(kill_named, row.id) && !combatant.refused_as_target(row) }
  })
    as "a creature that gives or receives a quest fights only when a kill objective names it, and never with uiFlags bit 0x4000"
  assert list.all(others, fn(row) {
    let ordinary =
      int.bitwise_and(row.flags, 0x1) == 0
      && int.bitwise_and(row.ui_flags, 0x100) == 0
    !ordinary || combatant.refused_as_target(row) || fights(row)
  })
    as "a row that gives and receives no quest, has flags bit 0 clear and is not drawn dead fights, but for a row with uiFlags bit 0x4000: the cut widens to no other row"
}

pub fn a_bit_0_creature_the_retail_record_gives_a_row_fights_with_it_and_without_it_only_if_a_kill_objective_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  // The creatures of Creature2 flags bit 0 and no uiFlags bit 8 that the retail record gives a
  // row (the `retail_record` rows of the copy of the dev database taken after the import of the
  // deprecated auto attacks, `genesis_1762_measure`: `creature_kind` above row 0,
  // `creature_auto_attack` or `creature_special`, rows not retired) and that the world database
  // (its `spawn` table) spawns as a NonPlayer of a faction Hostile to a player
  // (`faction_level.hostile` over the client's Faction2 rows): 132 creatures, 384 spawns, 11 of
  // them kill-named. The ids are the ones the coverage run's line for these creatures prints
  // (`creature_attack_guess.strikers_report`); of them the 64 that hold a row in `genesis_929r`
  // are the ones this list held before the later retail imports.
  let retail_strikers = [
    12_655, 13_501, 17_055, 17_057, 17_058, 17_060, 17_429, 17_685, 17_690,
    19_824, 19_826, 19_995, 19_996, 19_998, 19_999, 20_001, 20_002, 20_003,
    20_004, 20_005, 20_072, 20_073, 20_234, 20_713, 20_895, 20_936, 21_676,
    21_749, 22_025, 22_026, 22_027, 22_028, 22_076, 22_387, 22_690, 22_759,
    23_344, 23_345, 23_346, 23_347, 23_349, 23_350, 23_367, 23_368, 23_587,
    23_679, 23_681, 25_279, 26_446, 26_974, 27_548, 29_856, 29_857, 29_870,
    29_873, 30_238, 30_256, 30_280, 30_281, 30_635, 30_902, 31_299, 31_508,
    31_921, 32_509, 34_278, 34_281, 34_746, 35_397, 36_030, 37_600, 37_603,
    37_723, 38_871, 39_135, 39_859, 40_386, 40_532, 40_566, 40_611, 40_633,
    40_637, 40_677, 40_714, 41_226, 41_253, 41_254, 41_256, 41_274, 41_301,
    43_075, 45_495, 45_556, 45_581, 45_709, 45_710, 45_711, 45_712, 47_085,
    47_432, 47_433, 47_946, 48_893, 49_548, 51_559, 51_771, 51_818, 51_819,
    51_823, 52_047, 52_071, 52_877, 56_341, 56_967, 57_141, 58_281, 59_214,
    59_543, 62_379, 62_387, 62_722, 62_723, 62_724, 62_726, 62_825, 63_302,
    63_304, 63_499, 63_501, 63_530, 75_201, 75_203,
  ]
  assert list.length(retail_strikers) == 132
    as "the retail record's strikers among the creatures a player cannot target"
  let row_of = fn(creature_id) {
    let assert Ok(row) = creature2.get(tables, Creature2Id(creature_id))
      as "the creature has a Creature2 row"
    row
  }
  let fights = fn(creature_id, kinds) {
    let row = row_of(creature_id)
    assert int.bitwise_and(row.flags, 0x1) != 0
      && int.bitwise_and(row.ui_flags, 0x100) == 0
      as "the creature has flags bit 0 and not uiFlags bit 8"
    // The quest input is off: a creature that gives or receives a quest has its own cut
    // (`every_creature2_row_that_gives_or_receives_a_quest_...`).
    combatant.fights(
      kill_named:,
      has_attack_row: creature_kind.has_row(kinds:, creature2_id: creature_id),
      no_strike: False,
      gives_or_receives_quest: False,
      creature: row,
    )
  }
  let refused = fn(creature_id) {
    combatant.refused_as_target(row_of(creature_id))
  }
  list.each(retail_strikers, fn(creature_id) {
    assert fights(
        creature_id,
        spawn_support.kinds_with_autos(creature_id:, spell4_ids: [5649]),
      )
      == !refused(creature_id)
      as "with its retail row it fights, but for a creature whose uiFlags have bit 0x4000"
    assert fights(creature_id, spawn_support.kinds())
      == { set.contains(kill_named, creature_id) && !refused(creature_id) }
      as "without it, only a kill objective keeps it fighting, and never with uiFlags bit 0x4000"
  })
  assert list.filter(retail_strikers, fn(creature_id) {
      set.contains(kill_named, creature_id)
    })
    == [
      37_723, 38_871, 40_386, 43_075, 51_559, 51_771, 51_818, 51_819, 51_823,
      58_281, 59_543,
    ]
    as "eleven of the 132 are named by a kill objective of the client's tables, so the other 121 strike no one in a database without the retail rows"
}

pub fn only_a_creature_the_client_draws_dead_and_no_kill_objective_names_stays_out_of_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = creature2.all(tables)
  let #(bodies, others) =
    list.partition(rows, fn(row) { int.bitwise_and(row.ui_flags, 0x100) != 0 })
  assert list.length(bodies) == 969
    as "Creature2.tbl: 969 of its 56,369 rows have uiFlags bit 8 (the bit the client draws a lying body by)"
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  let fights = fn(row: creature2.Creature2) {
    combatant.fights(
      kill_named:,
      has_attack_row: True,
      no_strike: False,
      gives_or_receives_quest: False,
      creature: row,
    )
  }
  assert list.map(list.filter(bodies, fights), fn(row) { row.id })
    == [37_640, 37_641, 37_642]
    as "of the 969, only the three Augmented XAS Scientists (Dead) are named by a kill objective of the client's tables (QuestObjective 16224 and 16231, types 8 and 16 over TargetGroups that list them); the world database spawns none of the three; the bodies a faction or race group names stay out of fights, as the \"[CORPSE] Nursery\" bodies (Creature2 54312 to 54314, QuestObjective 18873) and quest giver 11067 (QuestObjective 18988) do"
  assert list.all(others, fn(row) {
    fights(row) != combatant.refused_as_target(row)
  })
    as "no row with bit 8 clear is kept out of fights, but for a row with uiFlags bit 0x4000"
}

pub fn a_creature_that_never_fights_keeps_its_factions_hostility_and_who_may_attack_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spawn 18388, Dead Crash Survivor 13277, faction 171: level 0 to the Dominion 166
  // (Faction2Relationship 685, Hostile) and 10 to Exile 167 (771, Friendly), and a player
  // attacks a Hostile unit and not a Friendly one (`0x1403ad540`). A click, a quest offer and
  // the refusal codes read these two (CheckInteractionTarget `0x1403add00`), so a body that
  // fights no one still answers them as its faction does.
  let assert [body, ..] =
    spawn_support.started_of(spawn_support.crash_site_bodies())
    as "the bodies start"
  assert body.creature_id == Creature2Id(13_277)
  assert !body.combat.fights
  assert body.combat.hostile_to == Hostile(exile: False, dominion: True)
    as "the faction's disposition is not blanked"
  assert body.combat.attackable == Attackable(exile: False, dominion: True)
    as "who may attack it is the faction's"
  // A creature in the no-strike set (Virtual Battle Beast, a stand-in member) keeps both as
  // its faction gives them: a player's strike is still refused or allowed by them.
  let tables = character_tables.shared()
  let member =
    combat_over(
      tables:,
      creature_id: 73_464,
      kinds: Kinds(..spawn_support.kinds(), no_strike: set.from_list([73_464])),
    )
  let other =
    combat_over(tables:, creature_id: 73_464, kinds: spawn_support.kinds())
  assert !member.fights && other.fights
    as "the member never fights and the same creature outside the set does"
  assert member.hostile_to == other.hostile_to
    && member.attackable == other.attackable
    as "a member keeps hostile_to and attackable as its faction gives them"
}

pub fn a_quest_giver_with_no_attack_row_starts_with_fights_false_and_keeps_its_factions_hostility_test() -> Nil {
  use <- owned_test.run(20_000)
  // Creature2 11061, Commander Durek (spawned in world 426 of the world database, started here
  // in World 3460 like the crash site's bodies): faction 171 is level 0 to the Dominion 166
  // (Faction2Relationship 685, Hostile) and 10 to Exile 167 (771, Friendly). He gives quest 3480
  // and holds no attack row of his own, so he fights no one, but a click, a quest offer and the
  // refusal codes still read his faction (the client drops a Hostile giver's quest click itself,
  // `PickInteractionKind` `0x14047a060`).
  let tables = character_tables.content_over(tables: character_tables.shared())
  let assert [started] =
    spawn_support.started_over(tables:, rows: [
      spawn_support.creature_row_of(tables:, number: 1, creature_id: 11_061),
    ])
    as "the quest giver starts"
  assert started.creature_id == Creature2Id(11_061)
  assert started.health != 0
  assert !started.combat.fights
    as "no ring aggro, no approach, no strike starts a fight"
  assert started.combat.hostile_to == Hostile(exile: False, dominion: True)
    as "the faction's disposition is not blanked"
  assert started.combat.attackable == Attackable(exile: False, dominion: True)
    as "who may attack it is the faction's"
}

/// The creature's maximum shield and its shield numbers from its own properties, as its
/// process holds them (`values_of` over `unit_properties.of_creature`).
fn shield_values_of(
  spawn: creature_spawn.Spawn,
) -> creature_spawn.CreatureValues {
  spawn.values_of(
    spawn:,
    properties: unit_properties.of_creature(
      bases: spawn.bases,
      level: spawn.level,
    ),
  )
}

pub fn a_creatures_maximum_shield_is_its_level_row_times_its_archetype_difficulty_and_tier_test() -> Nil {
  use <- owned_test.run(10_000)
  // Property 41 is CreatureLevel[level].unitPropertyValue41 x the three multipliers (float32 at
  // each step, `0x1404585c0`), cut to a whole number (`LuaUnitGetShieldCapacityMax`):
  // `-- CreatureLevel 3 4 5` (342.0863, 569.6983, 735.8614), `-- Creature2ArcheType 11 13 29`
  // (0.23, 0.22, 0), `-- Creature2Difficulty 2 4` (0.52, 0.7717), `-- Creature2Tier 1` (1.0).
  list.each(
    [
      #(
        24_099,
        3,
        58,
        "342.0863 x 0.22 x 0.7717 = 58.08: the Megatech Battlebot of the live sighting",
      ),
      #(
        12_516,
        3,
        40,
        "342.0863 x 0.23 x 0.52 = 40.91 is cut to 40, not rounded to 41",
      ),
      #(11_388, 4, 101, "569.6983 x 0.23 x 0.7717 = 101.12"),
      #(11_950, 5, 84, "735.8614 x 0.22 x 0.52 = 84.18"),
      #(
        73_464,
        1,
        0,
        "an archetype whose multiplier 41 is 0 has no shield: the Beast",
      ),
    ],
    fn(row) {
      assert shield_values_of(spawn_support.loaded(
          creature_id: row.0,
          level: row.1,
        )).max_shield
        == row.2
        as row.3
    },
  )
  // An override row naming property 41 is the value (Creature2OverrideProperties; the client's
  // row 26156 gives Creature2 74878 a 0). A synthetic row gives Creature2 11950 a 0 where its
  // level row would give 84.
  let overridden = {
    use tables <- fixture_tables.added(
      table: "Creature2OverrideProperties",
      copy_of: 26_156,
      id: 26_255,
      with: [#("creature2Id", Integer(11_950))],
    )
    shield_values_of(spawn_support.loaded_over(
      checks: spawn_support.summon_checks_over(tables:),
      creature_id: 11_950,
      level: 5,
    ))
  }
  assert overridden.max_shield == 0
    as "an override of property 41 at 0 leaves no shield"
}

pub fn a_creatures_shield_properties_are_mitigation_half_regen_5_percent_tick_500_and_reboot_10000_test() -> Nil {
  use <- owned_test.run(10_000)
  // Properties 175 to 178 are 100 and above, so they read CreatureLevel row 101 columns 75
  // to 78 (0.5, 0.05, 500, 10000) times multipliers that are 1.0 in every archetype,
  // difficulty and tier row (`creature.shield_properties`).
  let values =
    shield_values_of(spawn_support.loaded(creature_id: 24_099, level: 3))
  assert values.combat.defence.shield_mitigation_max == 0.5
    as "ShieldMitigationMax 0.5"
  assert float.loosely_equals(values.regeneration.percent, 0.05, 0.000001)
    && #(values.regeneration.reboot_ms, values.regeneration.tick_ms)
    == #(10_000, 500)
    as "ShieldRegenPct 0.05 (a float32), ShieldRebootTime 10000, ShieldTickTime 500"
  // An override row changes one: a synthetic row names Creature2 11950's property 178 at 30000
  // (0x46ea6000; the client has such an override for another creature).
  let overridden = {
    use tables <- fixture_tables.added(
      table: "Creature2OverrideProperties",
      copy_of: 26_156,
      id: 26_256,
      with: [
        #("creature2Id", Integer(11_950)),
        #("unitPropertyIndex", Integer(178)),
        #("unitPropertyValue", Integer(0x46ea6000)),
      ],
    )
    shield_values_of(spawn_support.loaded_over(
      checks: spawn_support.summon_checks_over(tables:),
      creature_id: 11_950,
      level: 5,
    ))
  }
  assert overridden.regeneration.reboot_ms == 30_000
    && float.loosely_equals(overridden.regeneration.percent, 0.05, 0.000001)
    as "the override's 30000 is the reboot, and the others stay"
}

pub fn a_spawn_of_a_guessed_creature_carries_the_shared_attack_effects_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24691 holds a rifle (ItemDisplay 149, Rifle_2H) and Creature2 11061 holds
  // nothing; neither has a row of its own. Spell4 2764 is the rifle's shared attack: its row
  // 185022 is a damage row of damage type 2 (as `a_creature_strikes_with_the_stats_its_spawn_works_out_for_it_test`).
  let tables = character_tables.content_tables()
  let default_row =
    creature_kind.Row(
      creature_id: 0,
      respawn_ms: 60_000,
      attack_spell4_id: 5649,
      attack_interval_ms: 1500,
      guard: None,
    )
  let derived =
    creature_attack_guess.plan(
      names: dict.new(),
      tables:,
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [default_row],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [#(24_691, 218), #(11_061, 218)],
      factions: creature_faction.none(),
    )
  let assert Ok(kinds) =
    creature_kind.select(
      boss_rows: [],
      no_strike: set.new(),
      rows: [default_row],
      special_rows: [],
      auto_attack_rows: creature_attack_guess.guess_rows(derived:),
      tables:,
    )
    as "the kinds with the guess are taken"
  let attack_of = fn(creature_id) {
    let creature = spawn_support.summoned_with(number: 1, creature_id:, kinds:)
    let attack =
      spawn.values_of(
        spawn: creature,
        properties: unit_properties.of_creature(
          bases: creature.bases,
          level: creature.level,
        ),
      ).combat.attack
    #(
      attack.spell4_id,
      list.map(attack.offence.blows, fn(blow) { blow.spell4_effects_id }),
    )
  }
  assert attack_of(24_691) == #(Spell4Id(2764), [185_022])
    as "the rifle holder's spawn carries the effects of Plasma Shot 2764"
  assert creature_kind.kind_of(kinds:, creature2_id: 24_691).attack_interval_ms
    == 1500
    as "and the interval of the default kind"
  assert attack_of(11_061).0 == Spell4Id(5649)
    as "a creature with no guess holds the punch 5649 as before"
}

/// Whether the creature fights on sight over the committed rows, with or without a
/// `creature_faction` row of its own.
fn fights_on_sight_in(
  creature_id creature_id: Int,
  has_override has_override: Bool,
) -> Bool {
  let tables = fixture_tables.shared()
  let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    as "the committed rows hold the creature"
  combatant.fights_on_sight(
    kill_named: combatant.kill_named(tables, kills: set.new()),
    has_override:,
    creature:,
  )
}

pub fn a_kill_named_targetable_creature_of_faction_219_with_no_activate_spell_or_chosen_faction_fights_on_sight_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26326, 32983 and 8125 are faction 219 ("Friendly To All"), a flags bit 0 clear,
  // no activate spell and the creature of a kill objective (QuestObjective 17740, 12606 and 4034).
  // 11070 Trapped Survivor is not named by a kill objective, 27768 Bramble Trap (flags 0x11)
  // neither, 31320 Lifter is named but has flags bit 0 (a player cannot target it), and 33030,
  // 42140 and 48517 are named and targetable but each has an activate spell: a stated guess,
  // since a creature a player starts by an activate spell is not one that attacks. 28483 is
  // faction 709 (Hostile to both player factions) and 27760 faction 1013 (Neutral to both):
  // their factions already say what they do.
  let cases = [
    #(26_326, True, "Skeledroid Scrapper is kill-named, targetable and 219"),
    #(32_983, True, "Augmented Spider is kill-named, targetable and 219"),
    #(8125, True, "First Mate Krogu is kill-named, targetable and 219"),
    #(11_070, False, "Trapped Survivor is not named by a kill objective"),
    #(27_768, False, "Bramble Trap is not named by a kill objective"),
    #(31_320, False, "Lifter is named but a player cannot target it"),
    #(33_030, False, "true grimvoid spy has an activate spell"),
    #(42_140, False, "Dormant Securitybot has an activate spell"),
    #(48_517, False, "Professor Goldbough has an activate spell"),
    #(28_483, False, "Darkspur Destroyerbot is faction 709, not 219"),
    #(27_760, False, "Equalizer Security Probe is faction 1013, not 219"),
  ]
  list.each(cases, fn(row) {
    let #(creature_id, fights, reason) = row
    assert fights_on_sight_in(creature_id:, has_override: False) == fights
      as reason
  })
}

pub fn a_creature_with_a_chosen_faction_row_stays_out_and_keeps_that_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73494, 74862 and 73499 are faction 219 and kill-named; creature_faction (migrations
  // 0029 and 0027) gives them 1441, 1442 and 233.
  list.each([73_494, 74_862, 73_499], fn(creature_id) {
    assert fights_on_sight_in(creature_id:, has_override: False)
      as "without its chosen faction the creature would fight on sight"
    assert !fights_on_sight_in(creature_id:, has_override: True)
      as "with its chosen faction it is out"
  })
  let selection =
    selected_with_the_turrets_kinds(rows: [
      turret_row(number: 1, creature: 73_494),
      turret_row(number: 2, creature: 74_862),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(exile_turret) = dict.get(world.by_id, SpawnId(1))
    as "the Exile turret starts"
  let assert Ok(dominion_turret) = dict.get(world.by_id, SpawnId(2))
    as "the Dominion turret starts"
  assert exile_turret.faction_id == 1441 && dominion_turret.faction_id == 1442
    as "each keeps its chosen faction"
  assert exile_turret.combat.hostile_to
    == creature_combat.Hostile(exile: True, dominion: False)
    as "faction 1441 fights an Exile on sight and leaves a Dominion player alone"
  assert dominion_turret.combat.hostile_to
    == creature_combat.Hostile(exile: False, dominion: True)
    as "faction 1442 fights a Dominion player on sight and leaves an Exile alone"
  assert exile_turret.combat.attackable
    == creature_combat.Attackable(exile: True, dominion: False)
    as "only an Exile may attack the Exile turret"
  let assert Ok(boss) =
    spawn.summoned(
      checks: spawn.summon_checks(
        kills: set.new(),
        tables: character_tables.content_tables(),
        formulas: rating_support.formulas(),
        kinds: spawn_support.kinds(),
        factions: the_boss_is_given_233(),
        vendor_creatures: set.new(),
      ),
      summoned: Summoned(
        id: SpawnId(-1),
        creature_id: Creature2Id(73_499),
        level: Some(1),
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 0,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
      ),
    )
    as "the boss is summoned with its chosen faction"
  assert boss.faction_id == 233 && boss.base_faction_id == 233
    as "the boss keeps its chosen faction 233, whose own levels make it Hostile to both"
}

pub fn the_scrapper_stays_hostile_and_attackable_to_both_player_factions_and_never_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26326 is faction 219 (Friendly to both player factions), kill-named, with uiFlags
  // 0x4020: its bit 0x4000 takes it out of `combatant.fights`, so it starts no fight, but
  // `friendly_kill_target` is unchanged (a stated choice of Jim's, 2026-12-10), so the load
  // still makes it Hostile to and attackable by both player factions, as an area spell reaches it.
  let scrapper = spawn_support.loaded(creature_id: 26_326, level: 1)
  assert scrapper.faction_id == 219 && !scrapper.combat.fights
    as "the Scrapper keeps faction 219 and takes no part in combat"
  assert scrapper.combat.hostile_to
    == creature_combat.Hostile(exile: True, dominion: True)
    as "it stays Hostile to both player factions"
  assert scrapper.combat.attackable
    == creature_combat.Attackable(exile: True, dominion: True)
    as "and attackable by both"
}

pub fn a_creature_that_fights_on_sight_is_loaded_hostile_to_and_attackable_by_both_player_factions_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction 219 is level 10 to both player factions (Friendly to both), so its own levels
  // make a creature neither Hostile nor attackable.
  let creature = spawn_support.loaded(creature_id: 26_326, level: 1)
  assert creature.faction_id == 219 as "Skeledroid Scrapper keeps faction 219"
  assert creature.combat.hostile_to
    == creature_combat.Hostile(exile: True, dominion: True)
    as "it fights a player of either faction on sight"
  assert creature.combat.attackable
    == creature_combat.Attackable(exile: True, dominion: True)
    as "a player of either faction may attack it"
  let neutral = spawn_support.loaded(creature_id: 27_760, level: 1)
  assert neutral.combat.hostile_to
    == creature_combat.Hostile(exile: False, dominion: False)
    as "a kill-named creature of a Neutral faction is unchanged"
  let hostile = spawn_support.loaded(creature_id: 28_483, level: 1)
  assert hostile.combat.hostile_to
    == creature_combat.Hostile(exile: True, dominion: True)
    as "a kill-named creature of a Hostile faction is unchanged"
  assert hostile.faction_id == 709 as "Darkspur Destroyerbot keeps faction 709"
}

pub fn over_the_clients_tables_only_twenty_creatures_change_and_each_is_hostile_and_attackable_to_both_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let levels = faction_level.build(tables:)
  let kill_named =
    combatant.kill_named(
      tables,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  let chosen = [73_494, 74_862, 73_499]
  let own = fn(creature: creature2.Creature2) {
    spawn.reach_of(
      levels:,
      kill_named: set.new(),
      has_override: False,
      creature:,
      faction_id: creature.faction_id,
    )
  }
  let changed =
    list.filter(creature2.all(tables), fn(creature) {
      spawn.reach_of(
        levels:,
        kill_named:,
        has_override: list.contains(chosen, creature.id),
        creature:,
        faction_id: creature.faction_id,
      )
      != own(creature)
    })
  let ids = list.map(changed, fn(creature) { creature.id })
  assert list.length(changed) == 20
    as "20 of Creature2.tbl's rows change: kill-named, targetable, faction 219, no activate spell, no chosen faction"
  assert list.all(changed, fn(creature) {
    creature.faction_id == 219 && set.contains(kill_named, creature.id)
  })
    as "each is faction 219 and kill-named"
  assert list.all(changed, fn(creature) {
    spawn.reach_of(
      levels:,
      kill_named:,
      has_override: False,
      creature:,
      faction_id: 219,
    )
    == #(
      creature_combat.Attackable(exile: True, dominion: True),
      creature_combat.Hostile(exile: True, dominion: True),
    )
  })
    as "each is attackable by and hostile to both player factions"
  assert list.all([26_326, 32_983, 8125], list.contains(ids, _))
    as "the Skeledroid Scrapper, the Augmented Spider and First Mate Krogu are among them"
  assert !list.any(
    [73_494, 74_862, 73_499, 33_030, 42_140, 48_517, 38_780, 11_070, 27_768],
    list.contains(ids, _),
  )
    as "the three with a chosen faction, the four with an activate spell, Trapped Survivor and Bramble Trap are not"
}

pub fn a_creature_that_fights_on_sight_starts_and_one_left_out_by_the_activate_spell_guess_is_still_left_out_as_friendly_to_both_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26326 is Friendly To All with no quest, no service link and no objective link, so
  // the load's left-out check read its faction alone and left it out. 33030 is the same but for
  // an activate spell.
  let summon = fn(creature_id) {
    spawn.summoned(
      checks: spawn_support.summon_checks(),
      summoned: Summoned(
        id: SpawnId(-1),
        creature_id: Creature2Id(creature_id),
        level: option.Some(1),
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 5968,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
      ),
    )
  }
  let assert Ok(scrapper) = summon(26_326)
    as "the creature that fights on sight starts"
  assert scrapper.faction_id == 219 && scrapper.base_faction_id == 219
    as "it keeps its own faction"
  assert summon(33_030)
    == Error(spawn.WouldNotStart(
      creature_id: Creature2Id(33_030),
      reason: FriendlyToBoth,
    ))
    as "a creature with an activate spell is left out as before"
}

// ---- a stored creature stands on the ground it is within 2 of (`spawn_ground`)

/// The ground of World 3460 these rows stand over: level at about 2, 1,024 units along x.
fn level_ground() -> terrain.Ground {
  terrain_support.ground_along_x(height: fn(_) { 2.0 }, areas: 2)
}

/// The ground's height at `x`, z = 10.
fn under(ground ground: terrain.Ground, x x: Float) -> Float {
  let assert Ok(height) = terrain.height_at(ground:, x:, z: 10.0)
    as "the ground is under the row"
  height
}

/// A Battle Beast row at `x`, z = 10, `above` the ground (below, for a negative number).
fn beast_above(
  number number: Int,
  ground ground: terrain.Ground,
  x x: Float,
  above above: Float,
) -> Row {
  beast_row_at(number:, x:, y: under(ground:, x:) +. above)
}

/// A Battle Beast row at `x`, z = 10, at the height `y` itself, for the rows whose distance to another unit is
/// the point (the ground's height is only about 2, so a row at `y` of 0 to 2.01 is within 2 of it).
fn beast_row_at(number number: Int, x x: Float, y y: Float) -> Row {
  spawn.Row(..spawn_support.beast_row(number:), x:, y:, z: 10.0)
}

/// The same for a static object (type 10) of the same creature.
fn object_above(
  number number: Int,
  ground ground: terrain.Ground,
  x x: Float,
  above above: Float,
) -> Row {
  spawn.Row(..beast_above(number:, ground:, x:, above:), entity_type: 10)
}

/// The height the creature of spawn `number` starts at.
fn creature_y(world world: spawn.WorldSpawns, number number: Int) -> Float {
  let assert Ok(found) = dict.get(world.by_id, SpawnId(number))
    as "the creature starts"
  start_place.y(found.place)
}

/// The height the static object of spawn `number` is at.
fn object_y(world world: spawn.WorldSpawns, number number: Int) -> Float {
  let assert Ok(found) = dict.get(world.objects, SpawnId(number))
    as "the object is kept"
  start_place.y(found.place)
}

pub fn a_prop_placed_creature_and_a_creature_over_another_started_unit_keep_their_height_test() -> Nil {
  use <- owned_test.run(60_000)
  let ground = level_ground()
  let ground_y = under(ground:, x: 0.0)
  let prop =
    spawn.Row(
      ..beast_above(number: 2, ground:, x: 100.0, above: 1.0),
      world_object_id: 55,
    )
  // The edges of the guess, each creature over a unit that stands exactly 0.1 below it, exactly 2.0 below it,
  // exactly 0.5 along from it, and 2.01 below it (past the 2.0).
  let edges = [
    beast_row_at(number: 11, x: 600.0, y: 0.0),
    beast_row_at(number: 12, x: 600.0, y: 0.1),
    beast_row_at(number: 13, x: 700.0, y: 0.0),
    beast_row_at(number: 14, x: 700.0, y: 2.0),
    beast_row_at(number: 15, x: 800.0, y: 0.0),
    beast_row_at(number: 16, x: 800.5, y: 1.0),
    beast_row_at(number: 17, x: 900.0, y: 0.0),
    beast_row_at(number: 18, x: 900.0, y: 2.01),
  ]
  assert list.all(edges, fn(row) {
    float.absolute_value(row.y -. under(ground:, x: row.x)) <=. 2.0
  })
    as "each edge row is within 2 of the ground, so only a unit below it can keep its height"
  let rows =
    list.flatten([
      [
        // The control: a creature 1 above the ground with nothing near it is put on it.
        beast_above(number: 1, ground:, x: 10.0, above: 1.0),
        prop,
        // A creature 0.2 along from a creature that stands 1 below it, and one 0.1 along from an object 1.5 below it.
        beast_above(number: 3, ground:, x: 200.0, above: 0.0),
        beast_above(number: 4, ground:, x: 200.2, above: 1.0),
        object_above(number: 5, ground:, x: 300.0, above: 0.0),
        beast_above(number: 6, ground:, x: 300.1, above: 1.5),
        // Two creatures 0.3 apart at one height, so neither stands over the other.
        beast_above(number: 7, ground:, x: 400.0, above: 1.0),
        beast_above(number: 8, ground:, x: 400.3, above: 1.0),
        // A creature 0.6 along from one that stands 1 below it: past the 0.5 that makes it stand over it.
        beast_above(number: 9, ground:, x: 500.0, above: 0.0),
        beast_above(number: 10, ground:, x: 500.6, above: 1.0),
      ],
      edges,
      [
        // A stored creature 1 above the ground over a creature the server placed for a quest, and one over an
        // object it placed: no row of the retail height stands under either, so neither is a unit the stored
        // creature stands over.
        beast_above(number: 19, ground:, x: 950.0, above: 1.0),
        beast_above(
          number: spawn_id.first_placed_id + 1,
          ground:,
          x: 950.0,
          above: 0.0,
        ),
        beast_above(number: 20, ground:, x: 1000.0, above: 1.0),
        object_above(
          number: spawn_id.first_placed_id + 2,
          ground:,
          x: 1000.0,
          above: 0.0,
        ),
      ],
    ])
  let world = spawn_support.on_ground(rows:, ground:)
  assert creature_y(world:, number: 1) == ground_y
    as "a creature 1 above the ground with nothing near it starts on it"
  assert creature_y(world:, number: 2) == prop.y
    as "a creature placed with a map object keeps its row's height"
  assert creature_y(world:, number: 4) == ground_y +. 1.0
    as "a creature 0.2 from a creature 1 below it keeps its height"
  assert creature_y(world:, number: 3) == ground_y
    as "and the creature below it stands on the ground"
  assert creature_y(world:, number: 6) == ground_y +. 1.5
    as "a creature 0.1 from an object 1.5 below it keeps its height"
  assert creature_y(world:, number: 7) == ground_y
    && creature_y(world:, number: 8) == ground_y
    as "two creatures at one height stand on the ground, neither over the other"
  assert creature_y(world:, number: 10) == ground_y
    as "a creature 0.6 from the creature below it stands on the ground"
  assert creature_y(world:, number: 12) == 0.1
    as "a creature over a unit exactly 0.1 below it keeps its height"
  assert creature_y(world:, number: 14) == 2.0
    as "a creature over a unit exactly 2.0 below it keeps its height"
  assert creature_y(world:, number: 16) == 1.0
    as "a creature exactly 0.5 along from a unit 1 below it keeps its height"
  assert creature_y(world:, number: 18) == under(ground:, x: 900.0)
    as "a creature over a unit 2.01 below it stands on the ground"
  assert creature_y(world:, number: 19) == under(ground:, x: 950.0)
    as "a stored creature over a creature the server placed stands on the ground"
  assert creature_y(world:, number: 20) == under(ground:, x: 1000.0)
    as "a stored creature over an object the server placed stands on the ground"
}

pub fn a_static_object_row_keeps_its_stored_height_test() -> Nil {
  use <- owned_test.run(60_000)
  let ground = level_ground()
  let ground_y = under(ground:, x: 0.0)
  let rows = [
    beast_above(number: 1, ground:, x: 10.0, above: 1.0),
    object_above(number: 2, ground:, x: 20.0, above: 1.0),
  ]
  let world = spawn_support.on_ground(rows:, ground:)
  assert creature_y(world:, number: 1) == ground_y
    as "the creature row beside it, 1 above the ground, starts on it"
  assert object_y(world:, number: 2) == ground_y +. 1.0
    as "a static object keeps the height its row stores"
}

/// The outfit a group gives is the first entry of the group in the table's order, as the
/// display is (the server's choice; the client's weighted pick runs only for units it creates
/// itself, `0x1404846c0`): a group with several entries gives the first, and a group with none
/// gives nothing.
pub fn first_outfit_is_the_first_entry_of_the_group_like_the_first_display_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = character_tables.content_tables()
  let looks = spawn.looks(tables:)
  let entries = creature2_outfit_group_entry.all(tables)
  let assert Ok(several) =
    list.find(entries, fn(entry) {
      list.count(entries, fn(other) {
        other.creature2_outfit_group_id == entry.creature2_outfit_group_id
      })
      > 1
    })
    as "the tables hold an outfit group of several entries"
  let assert Ok(first) =
    list.find(entries, fn(entry) {
      entry.creature2_outfit_group_id == several.creature2_outfit_group_id
    })
    as "the group has a first entry"
  assert spawn.first_outfit(looks:, group: several.creature2_outfit_group_id)
    == Ok(first.creature2_outfit_info_id)
    as "a group with several entries gives its first"
  let beyond =
    list.fold(entries, 0, fn(most, entry) {
      int.max(most, entry.creature2_outfit_group_id)
    })
    + 1
  assert spawn.first_outfit(looks:, group: beyond) == Error(Nil)
    as "a group no entry names gives no outfit"
}

pub fn taxi_creature_spawns_with_its_node_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature whose row names a TaxiNode stands in the world, so a player can click it: the
  // click names the creature, and the creature's row gives the node (`creature2.taxi_node_id`).
  // Each faction: the one a player faction may attack, and 255, Friendly to both (a flight master
  // is not a target, so it starts all the same).
  use tables <- fixture_tables.changed(table: "Creature2", id: 73_464, with: [
    #("taxiNodeId", Integer(1)),
  ])
  list.each([170, 255], fn(faction) {
    let selection =
      selected_over(tables:, rows: [trainer_row(number: 1, faction:)])
    assert started(selection) == [1]
      as "a creature with a taxi node and no quest starts"
    assert left_out(selection:, reason: spawn.ServiceLink) == 0
      as "a taxi node is no service link"
    assert left_out(selection:, reason: FriendlyToBoth) == 0
      as "a flight master Friendly to both is not left out"
    let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
    let assert Ok(spawned) = dict.get(world.by_id, SpawnId(1))
      as "the spawn is in the world"
    let assert Ok(row) = creature2.get(tables, spawned.creature_id)
      as "the creature's row is in the tables"
    assert creature2.taxi_node_id(row) == id.TaxiNodeId(1)
      as "the spawn's creature names the node"
  })
}

pub fn creature_with_instance_portal_is_not_spawned_test() -> Nil {
  use <- owned_test.run(60_000)
  // The portal has its own system, which waits: a creature with only a portal link is left out
  // as a service link, whether or not it has a taxi node too.
  list.each(
    [
      #("a portal link alone", [#("instancePortalId", Integer(1))]),
      #("a portal link and a taxi node", [
        #("instancePortalId", Integer(1)),
        #("taxiNodeId", Integer(1)),
      ]),
    ],
    fn(row) {
      let #(name, changes) = row
      let selection =
        selected_beast_changed(changes:, rows: [
          spawn_support.beast_row(number: 1),
        ])
      assert started(selection) == [] as { name <> " does not start" }
      assert left_out(selection:, reason: spawn.ServiceLink) == 1
        as { name <> " is a service link" }
    },
  )
}

/// The health and maximum health of the started spawns of World 3460, by row id.
fn healths(selection selection: Selection) -> List(#(Int, Int, Int)) {
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  dict.to_list(world.by_id)
  |> list.map(fn(entry) {
    let SpawnId(number) = entry.0
    #(number, { entry.1 }.health, { entry.1 }.max_health)
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

pub fn a_creatures_maximum_health_is_the_retail_value_test() -> Nil {
  use <- owned_test.run(60_000)
  // Retail's maximum is property 7 + 14 x property 40, truncated (the formula
  // that fits the captured healths). 61510 at 8 and 55000 at 50 are captured at
  // 2357 and 37673 in the world database.
  let selection =
    selected(rows: [
      spawn_support.health_row(
        number: 1,
        creature_id: 17_921,
        display: 27_255,
        level: 17,
        captured: None,
      ),
      spawn_support.health_row(
        number: 2,
        creature_id: 55_019,
        display: 35_120,
        level: 50,
        captured: None,
      ),
      spawn_support.health_row(
        number: 3,
        creature_id: 59_211,
        display: 21_577,
        level: 1,
        captured: None,
      ),
      spawn_support.health_row(
        number: 4,
        creature_id: 61_510,
        display: 22_923,
        level: 8,
        captured: None,
      ),
      spawn_support.health_row(
        number: 5,
        creature_id: 55_000,
        display: 29_014,
        level: 50,
        captured: Some(37_673.0),
      ),
      spawn_support.health_row(
        number: 6,
        creature_id: 55_000,
        display: 29_014,
        level: 50,
        captured: None,
      ),
    ])
  assert selection.refusals == []
  assert healths(selection:)
    == [
      #(1, 7076, 7076),
      #(2, 8_591_072, 8_591_072),
      #(3, 101, 101),
      #(4, 2357, 2357),
      #(5, 37_673, 37_673),
      #(6, 25_115, 25_115),
    ]
    as "17921's Stamina counts; 55019's override of property 7 (7,190,000) gains its Stamina; 59211 has difficulty 0; 61510 is truncated; a capture of 37673 is above the formula's 25115"
}

pub fn stamina_adds_health_up_to_a_million_test() -> Nil {
  use <- owned_test.run(60_000)
  // Retail's records of the cap: world database spawn row 409, Deadeye Brightland
  // (16622 at 50, Stamina 1,070,819), is captured at 98971216 = 84971216 + 14 x
  // 1,000,000, and every Jabbithole page of a creature with the property 7 and
  // Stamina of 75044 (327575936 and 4,128,159) shows 341575936.
  let selection =
    selected(rows: [
      spawn_support.health_row(
        number: 1,
        creature_id: 16_622,
        display: 26_124,
        level: 50,
        captured: Some(98_971_216.0),
      ),
      spawn_support.health_row(
        number: 2,
        creature_id: 75_044,
        display: 26_124,
        level: 50,
        captured: None,
      ),
    ])
  assert selection.refusals == []
  assert healths(selection:)
    == [
      #(1, 98_971_216, 98_971_216),
      #(2, 341_575_936, 341_575_936),
    ]
    as "a captured creature and one with no capture"
  // The Beast has 52.6205 of property 7; its override of Stamina is planted on each
  // side of the cap. The sum is a 32-bit float, a whole number at this size.
  list.each(
    [
      #("just under", 999_999.0, 14_000_039),
      #("at the cap", 1_000_000.0, 14_000_053),
      #("above", 1_000_001.0, 14_000_053),
    ],
    fn(row) {
      let #(name, stamina, expected) = row
      use tables <- fixture_tables.changed(
        table: "Creature2OverrideProperties",
        id: 25_965,
        with: [#("unitPropertyValue", Float(stamina))],
      )
      let selection =
        selected_over(tables:, rows: [spawn_support.beast_row(number: 1)])
      assert healths(selection:) == [#(1, expected, expected)] as name
    },
  )
}

pub fn a_captured_health_is_the_current_health_and_never_lowers_the_maximum_test() -> Nil {
  use <- owned_test.run(60_000)
  // World database spawn rows 217 and 218 (13398 at 8, captured 873 and 0), 59608
  // (10399 at 50, its only capture, the formula's with the most Stamina that counts)
  // and 18054 (11477, the "Wounded Survivor", captured 203). 13398 has a capture of
  // 0, so not every capture of it is above 0 and below the formula: it appears at
  // full. 11477 is captured below full in every row, a marked guess that it is
  // wounded, so it appears as captured. A capture of 0 is a creature that had
  // just been killed; a capture below full beside one at full appears at full.
  // Rows 8 and 9 are made up, one on each side of the limit that counts as full
  // (this project's own choice): 99.9% of 61510's 2357 at level 8 is 2354.6, and
  // of its 3022 at level 9 is 3018.98.
  let selection =
    selected(rows: [
      spawn_support.health_row(
        number: 1,
        creature_id: 13_398,
        display: 25_852,
        level: 8,
        captured: Some(873.0),
      ),
      spawn_support.health_row(
        number: 2,
        creature_id: 13_398,
        display: 25_860,
        level: 8,
        captured: Some(0.0),
      ),
      spawn_support.health_row(
        number: 3,
        creature_id: 17_921,
        display: 27_255,
        level: 17,
        captured: Some(0.0),
      ),
      spawn_support.health_row(
        number: 4,
        creature_id: 10_399,
        display: 26_446,
        level: 50,
        captured: Some(98_971_216.0),
      ),
      spawn_support.health_row(
        number: 5,
        creature_id: 11_477,
        display: 27_190,
        level: 3,
        captured: Some(203.0),
      ),
      spawn_support.health_row(
        number: 6,
        creature_id: 55_000,
        display: 29_014,
        level: 50,
        captured: Some(100.0),
      ),
      spawn_support.health_row(
        number: 7,
        creature_id: 55_000,
        display: 29_014,
        level: 50,
        captured: Some(25_115.0),
      ),
      spawn_support.health_row(
        number: 8,
        creature_id: 61_510,
        display: 22_923,
        level: 8,
        captured: Some(2355.0),
      ),
      spawn_support.health_row(
        number: 9,
        creature_id: 61_510,
        display: 22_923,
        level: 9,
        captured: Some(3018.0),
      ),
    ])
  assert selection.refusals == []
  assert healths(selection:)
    == [
      #(1, 1498, 1498),
      #(2, 1498, 1498),
      #(3, 7076, 7076),
      #(4, 98_971_216, 98_971_216),
      #(5, 203, 407),
      #(6, 25_115, 25_115),
      #(7, 25_115, 25_115),
      #(8, 2357, 2357),
      #(9, 3018, 3022),
    ]
    as "current and maximum health of each row"
}

pub fn a_relevelled_creature_keeps_its_stamina_health_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 61510 has minLevel 8; at level 9 the same formula gives 3022, the
  // health the world database captures for its level 9 spawns, for a row that
  // names the level and for a summon that names it.
  let selection =
    selected(rows: [
      spawn_support.health_row(
        number: 1,
        creature_id: 61_510,
        display: 22_923,
        level: 9,
        captured: None,
      ),
    ])
  assert healths(selection:) == [#(1, 3022, 3022)] as "a row at level 9"
  let summoned = spawn_support.loaded(creature_id: 61_510, level: 9)
  assert #(summoned.level, summoned.health, summoned.max_health)
    == #(9, 3022, 3022)
    as "a summon at level 9"
}

pub fn difficulty_zero_multiplies_health_only_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 59211 (difficulty 0, level 1, archetype 25, tier 1). The client
  // applies no difficulty multiplier to a creature of difficulty 0
  // (`0x1404585c0`), and retail sent Creature2Difficulty row 1's for health
  // alone: properties 7 and 40 (row 1's 0.387). Every other property is the
  // CreatureLevel value times the archetype's and tier's multipliers, where row
  // 1 would give 0.68 of the Strength (15.39229), 0 for property 24, 0.68 of
  // property 35, 0 for property 45, 0.32 of BaseCritChance 101 and 0.2 of 131.
  let selection =
    selected(rows: [
      spawn_support.health_row(
        number: 1,
        creature_id: 59_211,
        display: 21_577,
        level: 1,
        captured: None,
      ),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(vendor) = dict.get(world.by_id, SpawnId(1))
  let base = fn(number) {
    let assert Ok(value) = list.key_find(vendor.bases, UnitProperty2Id(number))
    value
  }
  assert vendor.max_health == 101 as "health takes row 1"
  assert #(
      base(0),
      base(24),
      base(35),
      base(40),
      base(45),
      base(101),
      base(131),
    )
    == #(
      15.392292022705078,
      1.0,
      61.56916809082031,
      1.934999942779541,
      1000.0,
      0.05000000074505806,
      1.0,
    )
    as "Stamina takes row 1 with health; every other property stays at x1.0"
}

/// The number a spawn's property list holds for a UnitProperty2 id.
fn held(spawn spawn: Spawn, property property: Int) -> Float {
  let assert Ok(number) = list.key_find(spawn.bases, UnitProperty2Id(property))
    as "a property list holds every id"
  number
}

pub fn spawns_of_one_creature_and_level_hold_one_property_list_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11467: displays 26051 and 26052 are both in its display group
  // 28335, faction 171 is its own and 1441 is the Battle Beast's. Creature2
  // 11704 and 11710 are two creatures whose lists are equal: both are level 3,
  // archetype 25, difficulty 4 and tier 1, with no Creature2OverrideProperties row.
  let row = fn(number, display_info_id, faction_id) {
    spawn.Row(
      ..spawn_support.beast_row(number:),
      creature_id: 11_467,
      display_info_id:,
      faction_id:,
      base_faction_id: faction_id,
    )
  }
  let selection =
    selected(rows: [
      row(1, 26_051, 171),
      row(2, 26_052, 171),
      row(3, 26_051, 1441),
      row(4, 26_052, 1441),
      spawn.Row(..row(5, 26_306, 171), creature_id: 11_704),
      spawn.Row(..row(6, 25_987, 171), creature_id: 11_710),
    ])
  assert selection.refusals == [] as "the client loads every row"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let list_of = fn(number) {
    let assert Ok(spawn) = dict.get(world.by_id, SpawnId(number))
      as "every row starts"
    spawn.bases
  }
  assert literal_area.same_term(list_of(1), list_of(2))
    as "another display holds the very same list"
  assert literal_area.same_term(list_of(1), list_of(3))
    as "another faction holds the very same list"
  assert literal_area.same_term(list_of(1), list_of(4))
    as "another display and faction hold the very same list"
  assert literal_area.same_term(list_of(5), list_of(6))
    as "another creature with an equal list holds the very same list"
}

pub fn spawns_at_two_levels_hold_the_values_of_their_own_level_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73464 (archetype 1, difficulty 1, tier 1) reads CreatureLevel rows 3
  // and 8. Archetype 1 and tier 1 multiply by 1.0; Creature2Difficulty row 1 by
  // 0.68 for Strength (property 0) and 0.387 for Base Health (property 7), which
  // then takes 14 x the override of Stamina (property 40), 1.0. Each product is
  // a 32-bit float.
  let selection =
    selected(rows: [
      spawn.Row(..spawn_support.beast_row(number: 1), level: Some(3.0)),
      spawn.Row(..spawn_support.beast_row(number: 2), level: Some(8.0)),
    ])
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(third) = dict.get(world.by_id, SpawnId(1))
  let assert Ok(eighth) = dict.get(world.by_id, SpawnId(2))
  assert #(held(third, 0), held(third, 7), held(third, 40))
    == #(25.214780807495117, 146.3874053955078, 1.0)
    as "CreatureLevel 3: 37.0806 x 0.68, and 342.0863 x 0.387 + 14"
  assert #(held(eighth, 0), held(eighth, 7), held(eighth, 40))
    == #(56.20874786376953, 677.7666625976562, 1.0)
    as "CreatureLevel 8: 82.6599 x 0.68, and 1715.1594 x 0.387 + 14"
}

pub fn a_creature_with_an_override_row_keeps_its_own_property_list_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11467 and 11704 are both level 3. Creature2OverrideProperties row
  // 2866 gives 11467 property 7 (base health) 5000.0; 11704 has no row, so its
  // property 7 is CreatureLevel 3's 342.0863 x Creature2ArcheType 25's 1.405 x
  // Creature2Difficulty 4's 0.7717. Each adds 14 x its own Stamina (8.06 and
  // 11.96135).
  let selection =
    selected(rows: [
      spawn.Row(
        ..spawn_support.beast_row(number: 1),
        creature_id: 11_467,
        display_info_id: 26_051,
        faction_id: 171,
        base_faction_id: 171,
      ),
      spawn.Row(
        ..spawn_support.beast_row(number: 2),
        creature_id: 11_704,
        display_info_id: 26_306,
        faction_id: 171,
        base_faction_id: 171,
      ),
    ])
  assert selection.refusals == [] as "the client loads both creatures"
  let assert Ok(world) = dict.get(selection.worlds, 3460) as "world 3460"
  let assert Ok(overridden) = dict.get(world.by_id, SpawnId(1))
  let assert Ok(plain) = dict.get(world.by_id, SpawnId(2))
  assert held(overridden, 7) == 5112.83984375
    as "the override's 5000.0 plus 14 x Stamina 8.06"
  assert held(plain, 7) == 538.362060546875
    as "370.9032 from the client's rows plus 14 x Stamina 11.96135"
}

pub fn the_loads_visibility_keys_name_each_list_place_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 15881, the visibility of Creature2 39904, reads the unit's place on the
  // lists of quests 7898 and 8042 (type 94). The Virtual Battle Beast is on no list, so two
  // of it have the one key of every unit, with no place; goals 14482 and 14541 count two Timed
  // Explosives at places 0 and 1.
  let keys = fn(selection: Selection) {
    dict.get(selection.visibility, 3460)
    |> result.unwrap([])
    |> list.flat_map(fn(one) { one.keys })
  }
  let at = visibility.ListPlace(PrerequisiteId(15_881), _)
  let on_no_list =
    selected_beast_changed(
      changes: [#("prerequisiteIdVisibility", Integer(15_881))],
      rows: [
        spawn_support.beast_row(number: 1),
        spawn_support.beast_row(number: 2),
      ],
    )
  assert keys(on_no_list) == [visibility.EveryUnit(PrerequisiteId(15_881))]
    as "two units on no list give one key, and no place"
  let explosive = fn(number) {
    spawn.Row(
      ..spawn_support.beast_row(number:),
      entity_type: 10,
      creature_id: 39_904,
      display_info_id: 24_352,
      faction_id: 219,
      base_faction_id: 219,
    )
  }
  let two_places = selected(rows: [explosive(1), explosive(2)])
  assert keys(two_places) == [at(0), at(1)] as "two places give two keys"
}
