//// The creatures the content load places for the kill objectives whose creature
//// has no stored spawn (`genesis_prime/map/objective_spawn`). Expected
//// values come from these places.
//// - `WorldLocation2.npe_battle_markers`: the training simulation's markers, read
////   with `gleam run -m tools/table_rows -- WorldLocation2 51744 51740
////   52902 52903`. 51744 is at (429.29544, -388.88251, 253.77565), radius 27,
////   facing (0, -0.743145, 0, 0.669131), zone 5968; 51740 at (-142.06599,
////   -860.46375, 556.80902), radius 38; 52902 at (80.833504, -864.21387,
////   426.11499), radius 1, facing (0, 0.756012, 0, 0.654558), zone 5967; 52903 at
////   (114.16, -864.21387, 428.62701), facing (0, 0.590195, 0, 0.80726). All are in
////   World 3460.
//// - `QuestObjective` rows (`table_rows -- QuestObjective`): 21290 is type 8 of
////   TargetGroup 14356 (type 1: Creature2 73492 and 73567), count 3, marker
////   51740; 21296 and 21310 are type 2 of Creature2 73499, count 1, marker 51744;
////   1889 is type 2 of Creature2 5006, count 3, marker 15370 in World 625, and
////   the client's Creature2 holds no row 5006; 21316 is type 2 of Creature2
////   74862, count 2, markers 52902 and 52903. (21315 names Creature2 73468, which
////   has no row either, but it is type 5, a talk-or-use objective of the
////   tutorial that this module leaves alone.)
//// - `Creature2` rows: 73499 has factionId 219, display group 26986 (one entry,
////   display 24399) and no outfit group; 73492 has factionId 170, display group
////   28344 (first entry 26479, display 26045) and outfit group 10539 (first entry
////   11305, outfit 9739); 74862 has factionId 219.
//// - `QuaternionToEulerAngles` (`0x1401b2fe0`): a turn of t about y, (0, sin t/2,
////   cos t/2 as w), gives yaw t, so a marker's quaternion (0, y, 0, w) gives
////   yaw 2 atan2(y, w).
//// - `movement_command.kind_14.facing`: yaw 0 faces -z, so a unit of yaw a faces
////   (-sin a, -cos a) in (x, z).
//// - The scope is the worlds the server holds spawns for: the worlds of the stored
////   rows (the step's fix round); a marker in another world is skipped and
////   reported, so these tests store one row in World 3460, where the fixture's
////   markers are, and creature 4064 (in no kill objective) stands in it.
//// - The ring, the slot order and the ids are the design's: a count
////   above 1 at a marker puts its slots on the circle of half the marker's
////   radius, the slot i of k at the angle 2 pi i / k from the +x axis towards +z,
////   each facing the centre; the creatures of a group take the slots in the
////   group's order, cycling; a placed row takes the id from 1,000,000,000 up that the
////   rank of its kind, marker, creature and nth gives (the ranks below).

import data/world/terrain_support
import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/place_objective
import genesis_prime/data/content/refusal
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, PrerequisiteId, QuestObjectiveId, TargetGroupId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/target_group as target_group_row
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/pane_checklist
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/map/marker_ring
import genesis_prime/map/objective_spawn.{type Placed}
import genesis_prime/map/objective_spawn_report
import genesis_prime/platform/address/spawn_source
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam_community/maths
import qcheck
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Float, Integer}
import support/quest_support
import support/retail_giver_support as giver_support
import support/whole_data
import tools/import_world_data
import tools/owned_test
import tools/retail_giver_spawn
import unitest

const world = 3460

const boss = 73_499

const turret = 74_862

/// Chancellor Juro Takigurian, the creature of the talk objective 21347.
const juro = 74_778

/// Artemis Zin, the Dominion's use objective 21358 and receiver of 10541, and the
/// other Artemis Zin that receives 10523 beside it.
const artemis = 74_861

const artemis_docking = 74_863

/// The Dominion's two departures terminals: Levian Bay and Crimson Isle.
const levian_bay_terminal = 74_773

const crimson_isle_terminal = 74_772

/// A creature that no kill objective names, which a test stores in World 3460 so
/// that the world is one the server holds spawns for.
const filler = 4064

/// The id of the first spawn the server places for a quest: a placed spawn's id is this
/// plus the rank of its kind, marker, creature and nth (genesis_prime/map/objective_spawn).
const first_placed_id = 1_000_000_000

/// The largest id `spawn.id` and a used spawn hold: both are 32-bit integers (migrations
/// 0008 and 0052).
const int4_largest = 2_147_483_647

/// The number of the row's id.
fn number_of(row: Row) -> Int {
  let SpawnId(number) = row.id
  number
}

/// The numbers of the rows' ids, in the order of the rows.
fn numbers_of(rows: List(Row)) -> List(Int) {
  list.map(rows, number_of)
}

/// The one stored row that makes World 3460 a world with spawns.
fn the_world_holds_spawns(tables tables: store.Tables) -> List(Row) {
  [stored(tables:, id: 1, creature_id: filler, world_id: world)]
}

/// The placement the content load makes, with the kinds migration 0029 leaves: the
/// Sim-Turrets have kinds of their own.
fn placed_by_the_load(
  tables tables: store.Tables,
  stored stored: List(Row),
  factions factions: creature_faction.Factions,
) -> Placed {
  placed_with_kills(tables:, stored:, factions:, kills: set.new())
}

/// `placed_by_the_load` with these objectives as the kill table's rows.
fn placed_with_kills(
  tables tables: store.Tables,
  stored stored: List(Row),
  factions factions: creature_faction.Factions,
  kills kills: Set(Int),
) -> Placed {
  placed_with_tables(tables:, stored:, factions:, kills:, clicks: set.new())
}

/// `placed_by_the_load` with these objectives as the kill table's and the click table's rows.
fn placed_with_tables(
  tables tables: store.Tables,
  stored stored: List(Row),
  factions factions: creature_faction.Factions,
  kills kills: Set(Int),
  clicks clicks: Set(Int),
) -> Placed {
  objective_spawn.place(
    tables:,
    stored:,
    factions:,
    kinds: spawn_support.turret_kinds(),
    kills:,
    clicks:,
    grounds: dict.new(),
  )
}

/// The placement over the fixture's tables with these grounds by world, and no
/// objective in the kill or click table.
fn placed_over(
  tables tables: store.Tables,
  stored stored: List(Row),
  grounds grounds: Dict(Int, Ground),
) -> Placed {
  objective_spawn.place(
    tables:,
    stored:,
    factions: creature_faction.none(),
    kinds: spawn_support.turret_kinds(),
    kills: set.new(),
    clicks: set.new(),
    grounds:,
  )
}

/// The rows of the world database, imported into a database of the test's own and
/// read back (with the migrations' seeded rows).
fn stored_by_the_world_database() -> List(Row) {
  collect.stored_by_the_world_database()
}

fn close(left: Float, right: Float) -> Bool {
  float.absolute_value(left -. right) <. 0.001
}

/// A row of the creature `creature_id` that a spawn table could hold, with the
/// id and in the world given (`collect.stored`).
fn stored(
  tables tables: store.Tables,
  id id: Int,
  creature_id creature_id: Int,
  world_id world_id: Int,
) -> Row {
  collect.stored(tables:, id:, creature_id:, world_id:)
}

/// The rows placed of these creatures, in the order placed.
fn of_creatures(
  placed placed: Placed,
  creatures creatures: List(Int),
) -> List(Row) {
  list.filter(placed.rows, fn(row: Row) {
    list.contains(creatures, row.creature_id)
  })
}

/// Whether the unit of the row faces the point (to_x, to_z): a yaw of a faces
/// (-sin a, -cos a) in (x, z) (`movement_command.kind_14.facing`), so the
/// direction to the point has no part across it and one along it.
fn faces(row row: Row, to_x to_x: Float, to_z to_z: Float) -> Bool {
  let dx = to_x -. row.x
  let dz = to_z -. row.z
  let along_x = float.negate(maths.sin(row.rotation_x))
  let along_z = float.negate(maths.cos(row.rotation_x))
  close(dx *. along_z -. dz *. along_x, 0.0)
  && dx *. along_x +. dz *. along_z >. 0.0
}

pub fn a_lone_target_stands_at_the_marker_centre_with_its_facing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  // Objectives 21296 and 21310 name the boss at marker 51744, count 1.
  let assert [row] = of_creatures(placed:, creatures: [boss])
    as "one boss, for two objectives of the same creature and marker"
  assert row.world_id == world && row.area_id == 5968
    as "the marker's world and zone"
  assert close(row.x, 429.29544)
    && close(row.y, -388.88251)
    && close(row.z, 253.77565)
    as "the marker's position, height included"
  assert close(row.rotation_x, 2.0 *. maths.atan2(-0.743145, 0.669131))
    as "the yaw of the marker's quaternion"
  assert close(row.rotation_y, 0.0) && close(row.rotation_z, 0.0)
  assert row.entity_type == 0
    as "the boss is a NonPlayer unit, entity type 0 (`world_data.entity_type`)"
  assert row.faction_id == 219 && row.base_faction_id == 219
    as "the boss keeps the faction of its Creature2 row"
  assert row.display_info_id == 24_399 && row.outfit_info_id == 0
    as "the first entry of the creature's display group, and no outfit"
  assert row.level == None && row.health == None
    as "a creature stands at its minLevel with its Base Health"
}

pub fn a_count_spread_over_two_markers_gives_one_each_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  // Objective 21316: Creature2 74862, count 2, markers 52902 and 52903.
  let assert [first, second] = of_creatures(placed:, creatures: [turret])
    as "one turret for each of the two markers"
  assert close(first.x, 80.833504)
    && close(first.y, -864.21387)
    && close(first.z, 426.11499)
    as "marker 52902's centre"
  assert close(first.rotation_x, 2.0 *. maths.atan2(0.756012, 0.654558))
    as "marker 52902's facing"
  assert close(second.x, 114.16)
    && close(second.y, -864.21387)
    && close(second.z, 428.62701)
    as "marker 52903's centre"
  assert close(second.rotation_x, 2.0 *. maths.atan2(0.590195, 0.80726))
    as "marker 52903's facing"
  assert first.area_id == 5967 && second.area_id == 5967
}

pub fn a_group_target_alternates_its_creatures_on_the_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  // Objective 21290: TargetGroup 14356 lists 73492 then 73567, count 3, marker
  // 51740 of radius 38 at (-142.06599, -860.46375, 556.80902).
  let assert [one, two, three] =
    of_creatures(placed:, creatures: [73_492, 73_567])
    as "three creatures, as many as the objective counts"
  assert list.map([one, two, three], fn(row) { row.creature_id })
    == [73_492, 73_567, 73_492]
    as "the group's creatures take the slots in order, cycling"
  let centre_x = -142.06599
  let centre_z = 556.80902
  let radius = 19.0
  // 73492 stands twice and 73567 once: the ring has 2 lanes of 2 steps, a quarter of the
  // circle each, and 73492 takes the first lane, its units at the steps 0 and 2, opposite.
  list.zip([one, two, three], [0.0, 0.5, 1.0])
  |> list.each(fn(slot) {
    let #(row, half_turns) = slot
    let angle = maths.pi() *. half_turns
    assert close(row.x, centre_x +. radius *. maths.cos(angle))
      && close(row.z, centre_z +. radius *. maths.sin(angle))
      as "the slot is on the circle of half the marker's radius, 73492 at 0 and pi, 73567 at pi / 2"
    assert close(row.y, -860.46375) as "the marker's height"
    assert faces(row:, to_x: centre_x, to_z: centre_z)
      as "each faces the marker's centre"
    assert row.world_id == world && row.area_id == 5967
  })
  assert one.display_info_id == 26_045 && one.outfit_info_id == 9739
    as "the first entries of Creature2 73492's display and outfit groups"
  assert one.faction_id == 170
  Nil
}

pub fn a_creature_with_a_stored_spawn_in_the_world_gets_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let held = [
    stored(tables:, id: 5, creature_id: boss, world_id: world),
    ..the_world_holds_spawns(tables:)
  ]
  let placed =
    placed_by_the_load(tables:, stored: held, factions: creature_faction.none())
  assert of_creatures(placed:, creatures: [boss]) == []
    as "the boss has a spawn in World 3460, where its marker is"
  assert of_creatures(placed:, creatures: [turret]) != []
    as "a creature with no stored spawn is still placed"
}

/// - TargetGroup 3211, which PublicEventObjective 492 of World 1271 counts, is type 1 of
///   Creature2 28736 and 28735, Selene's Veteran and Normal rows.
/// - QuestObjective 18830 and 18842 are type 2 of 28736, and 18654 and 18656 type 8 of the
///   group, all with the marker 43969 in World 1271.
pub fn a_creature_that_counts_for_a_dungeon_goal_a_stored_one_counts_for_gets_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let veteran = 28_736
  let placed_beside = fn(creature_id) {
    placed_by_the_load(
      tables:,
      stored: [stored(tables:, id: 5, creature_id:, world_id: 1271)],
      factions: creature_faction.none(),
    )
  }
  assert of_creatures(placed: placed_beside(filler), creatures: [veteran]) != []
    as "with no Selene stored, the quests' own stands"
  let placed = placed_beside(28_735)
  assert of_creatures(placed:, creatures: [veteran]) == []
    as "the stored Selene is the one that counts for the goal"
  let left_out =
    list.filter_map(placed.skipped, fn(skipped) {
      case skipped.why {
        objective_spawn.GoalCreatureStored(..) ->
          Ok(#(skipped.objective_id, skipped.why))
        _ -> Error(Nil)
      }
    })
  let why =
    objective_spawn.GoalCreatureStored(
      creature_id: veteran,
      stored_id: 28_735,
      world_id: 1271,
    )
  assert left_out == [#(18_830, why), #(18_842, why)]
    as "the two that only the Veteran serves are reported, and not the two that the stored Selene serves"
}

/// World 1061, Grimvault, the world of objective 17940's markers 44582 and 46763, whose
/// zones (4226 and 2754) lie under the top zone 2033.
const grimvault = 1061

/// Creature2 62223 (Tremgut), a member of TargetGroup 8797, which QuestObjective 17940 of
/// Dominion Quest2 9414 counts 15 of.
const tremgut = 62_223

/// Creature2 52781, another member of TargetGroup 8797.
const tremguts_fellow = 52_781

/// A TargetGroup of the fixture that the rows below make a list of one creature.
const lone_group = 2

/// A stored row of the creature in World 1061, in the WorldZone `area_id` and, when `faction`
/// is given, of that faction in place of its row's.
fn stored_in_grimvault(
  tables tables: store.Tables,
  creature_id creature_id: Int,
  area_id area_id: Int,
  faction faction: Option(Int),
) -> Row {
  let row = stored(tables:, id: 5, creature_id:, world_id: grimvault)
  spawn.Row(..row, area_id:, faction_id: option.unwrap(faction, row.faction_id))
}

pub fn a_kill_group_with_a_member_stored_in_the_zone_gets_no_marker_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let beside = fn(creature_id, area_id, faction) {
    stored_in_grimvault(tables:, creature_id:, area_id:, faction:)
  }
  // WorldZone 4229 is under the top zone 2033, as the markers' zones are; WorldZone 12 is a
  // top zone of its own. Faction2 166 is the Dominion, the quest's side.
  [
    #(beside(tremguts_fellow, 4229, None), False, "a member stored in the zone"),
    #(beside(filler, 4229, None), True, "no member of the group stored"),
    #(
      beside(tremguts_fellow, 12, None),
      True,
      "a member stored in another zone",
    ),
    #(
      beside(tremguts_fellow, 4229, Some(166)),
      True,
      "a stored member the quest's side cannot attack",
    ),
  ]
  |> list.each(fn(row) {
    let #(held, stands, reason) = row
    let placed =
      placed_by_the_load(
        tables:,
        stored: [held],
        factions: creature_faction.none(),
      )
    assert { of_creatures(placed:, creatures: [tremgut]) != [] } == stands
      as reason
  })
}

pub fn a_creature_that_is_all_another_objective_has_keeps_one_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row makes QuestObjective 21288 a goal with no marker that counts Tremgut in its own
  // way, and TargetGroup 2 a list of Tremgut alone. A stored fellow of Tremgut's group
  // serves objective 17940's two markers.
  let objective = fn(cells) {
    #("QuestObjective", 21_288, [
      #("worldLocationsIdIndicator00", Integer(0)),
      #("worldLocationsIdIndicator01", Integer(0)),
      ..cells
    ])
  }
  let pane =
    list.index_map([tremgut, 0, 0, 0, 0, 0, 0], fn(creature_id, nth) {
      #("data" <> int.to_string(nth), Integer(creature_id))
    })
  [
    #([#("data", Integer(tremgut))], [], 1, "a kill of Tremgut"),
    #(
      [#("type", Integer(4)), #("targetGroupIdRewardPane", Integer(lone_group))],
      [],
      1,
      "an item Tremgut drops",
    ),
    #(
      [#("data", Integer(tremgut))],
      [tremgut],
      0,
      "a kill of Tremgut, who is stored in another world",
    ),
    #([#("data", Integer(filler))], [], 0, "a kill of another creature"),
  ]
  |> list.each(fn(row) {
    let #(cells, elsewhere, units, reason) = row
    use changed <- fixture_tables.changes(edits: [
      objective(cells),
      #("TargetGroup", lone_group, [#("type", Integer(1)), ..pane]),
    ])
    let tables = character_tables.content_over(tables: changed)
    let fellow =
      stored_in_grimvault(
        tables:,
        creature_id: tremguts_fellow,
        area_id: 4229,
        faction: None,
      )
    let placed =
      placed_by_the_load(
        tables:,
        stored: [
          fellow,
          ..list.map(elsewhere, fn(creature_id) {
            stored(tables:, id: 6, creature_id:, world_id: 22)
          })
        ],
        factions: creature_faction.none(),
      )
    assert list.length(of_creatures(placed:, creatures: [tremgut])) == units
      as reason
    assert list.any(placed.skipped, fn(skipped) {
        case skipped.why {
          objective_spawn.GroupCreatureStored(creature_id:, ..) ->
            creature_id == tremgut
          _ -> False
        }
      })
      == { units == 0 }
      as { reason <> ": Tremgut is reported only when none stands" }
  })
}

pub fn a_member_left_out_for_a_stored_one_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let held =
    stored_in_grimvault(
      tables:,
      creature_id: tremguts_fellow,
      area_id: 4229,
      faction: None,
    )
  let placed =
    placed_by_the_load(
      tables:,
      stored: [held],
      factions: creature_faction.none(),
    )
  let left_out =
    list.filter(placed.skipped, fn(skipped) {
      case skipped.why {
        objective_spawn.GroupCreatureStored(..) ->
          skipped.objective_id == 17_940
        _ -> False
      }
    })
  // The fixture holds two members of TargetGroup 8797: the stored one, which its own row
  // holds, and Tremgut.
  assert left_out
    == [
      objective_spawn.Skipped(
        objective_id: 17_940,
        why: objective_spawn.GroupCreatureStored(
          creature_id: tremgut,
          stored_id: tremguts_fellow,
          world_id: grimvault,
        ),
      ),
    ]
}

pub fn a_stored_turret_row_holds_its_objective_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Objective 21288 (quest 10518) is type 2 of Creature2 73494, count 2, markers
  // 51671 and 52753, which sit at the points of world rows 29179 and 29178: the
  // training simulation stores those two as type 13 rows.
  let assert Ok(objective) =
    quest_objective.get(tables:, id: QuestObjectiveId(21_288))
    as "the fixture holds objective 21288"
  assert objective.type_ == 2
    && objective.data == 73_494
    && objective.count == 2
    as "objective 21288 counts 2 of Creature2 73494"
  let held = [
    spawn.Row(
      ..stored(tables:, id: 5, creature_id: 73_494, world_id: world),
      entity_type: 13,
    ),
    ..the_world_holds_spawns(tables:)
  ]
  let placed =
    placed_by_the_load(tables:, stored: held, factions: creature_faction.none())
  assert of_creatures(placed:, creatures: [73_494]) == []
    as "a stored row of the turret, of any unit type, holds the objective's creature in its world"
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  assert list.length(of_creatures(placed:, creatures: [73_494])) == 2
    as "with no stored row the two markers place two turrets"
}

pub fn the_dominion_turrets_are_placed_with_faction_1442_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Objective 21316: Creature2 74862, count 2, markers 52902 and 52903. Its Creature2
  // row gives faction 219, Friendly to both player factions; creature_faction
  // 74862 -> 1442 stands it with 1442, Hostile to Dominion (Faction2Relationship
  // 2946: 1442 to 166, level 0).
  let factions = spawn_support.the_turrets_are_given_their_factions(tables:)
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions:,
    )
  let assert [first, second] = of_creatures(placed:, creatures: [turret])
    as "one turret for each of the two markers"
  assert first.faction_id == 1442 && first.base_faction_id == 1442
    as "the placed row carries the chosen faction as its faction and its base faction"
  assert second.faction_id == 1442 && second.base_faction_id == 1442
  let selection =
    spawn.select(
      kills: set.new(),
      rows: placed.rows,
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.turret_kinds(),
      vendor_creatures: set.new(),
      factions:,
    )
  let assert Ok(started) = dict.get(selection.worlds, world)
    as "the selection holds world 3460"
  assert dict.has_key(started.by_id, first.id)
    && dict.has_key(started.by_id, second.id)
    as "both start: with 1442 they are no longer Friendly to both"
  // Creature2 74862 has CreationTypeEnum 13 (Turret), as the training simulation's stored
  // type 13 rows of its kind do (`world_data.entity_type`): a placed row stands as one
  // too, so the creature starts as a Turret that never moves.
  assert first.entity_type == 13 && second.entity_type == 13
    as "the placed rows are entity type 13, as the creature's CreationTypeEnum says"
  let assert Ok(spawn_of_first) = dict.get(started.by_id, first.id)
  assert spawn_of_first.unit_type == creature_unit_type.Turret
    as "a placed turret row starts as a Turret"
  assert spawn_of_first.combat.attack.run_speed == 0.0 as "a turret never runs"
}

pub fn a_turret_creature_with_no_kind_is_not_placed_and_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 73494 and 74862 have CreationTypeEnum 13 (Turret); with the default kinds
  // alone (no creature_kind row of their own) no server fight would run them, and a
  // row of type 13 with no kind is a static object (`spawn.select`).
  let placed =
    objective_spawn.place(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
      kinds: spawn_support.kinds(),
      kills: set.new(),
      clicks: set.new(),
      grounds: dict.new(),
    )
  assert of_creatures(placed:, creatures: [73_494, turret]) == []
    as "neither Sim-Turret is placed"
  assert list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 21_288,
      why: objective_spawn.TurretHasNoKind(creature_id: 73_494),
    ),
  )
    as "objective 21288 names Creature2 73494, which is reported"
  assert list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 21_316,
      why: objective_spawn.TurretHasNoKind(creature_id: turret),
    ),
  )
    as "objective 21316 names Creature2 74862, which is reported"
}

pub fn a_stored_row_holds_its_creature_only_when_it_starts_as_a_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let turret_row =
    spawn.Row(
      ..stored(tables:, id: 5, creature_id: 73_494, world_id: world),
      entity_type: 13,
    )
  let non_player_row =
    stored(tables:, id: 6, creature_id: boss, world_id: world)
  assert objective_spawn.held_by(
      stored: [turret_row, non_player_row],
      kinds: spawn_support.turret_kinds(),
    )
    == set.from_list([#(world, 73_494), #(world, boss)])
    as "a type 13 row whose creature has a kind starts as a creature, as a non-player row does"
  assert objective_spawn.held_by(
      stored: [turret_row, non_player_row],
      kinds: spawn_support.kinds(),
    )
    == set.from_list([#(world, boss)])
    as "a type 13 row with no kind of its creature is a static object, which stands no creature"
}

pub fn a_marker_in_a_world_with_no_stored_spawn_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Rows are stored in World 1387 only; the tutorial's markers are in World 3460.
  let elsewhere = [stored(tables:, id: 1, creature_id: filler, world_id: 1387)]
  let placed =
    placed_by_the_load(
      tables:,
      stored: elsewhere,
      factions: creature_faction.none(),
    )
  assert list.filter(placed.rows, fn(row) { row.world_id == world }) == []
    as "no creature stands at a marker of a world the server holds no spawns for"
  // Objectives 21296 and 21310 name marker 51744, which is in World 3460.
  assert list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 21_296,
      why: objective_spawn.NoSpawnsInWorld(marker_id: 51_744, world_id: world),
    ),
  )
    as "the report names the objective, the marker and its world"
  // A stored row in World 3460 makes the same marker one the creatures stand at.
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  assert of_creatures(placed:, creatures: [boss]) != []
  assert !list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 21_296,
      why: objective_spawn.NoSpawnsInWorld(marker_id: 51_744, world_id: world),
    ),
  )
    as "a world with a stored spawn is no longer reported"
}

pub fn a_refused_placed_row_is_labelled_as_a_placement_not_a_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  let assert [first, ..] = of_creatures(placed:, creatures: [boss])
    as "the boss is placed"
  let assert [held] = the_world_holds_spawns(tables:)
  // A row in a world that no World row names is what the selection refuses. A
  // stored row and a placed row are put there, so one refusal is each's.
  let nowhere = 9_999_999
  let placed_row = spawn.Row(..first, world_id: nowhere)
  let stored_row = spawn.Row(..held, world_id: nowhere)
  let selection =
    spawn.select(
      kills: set.new(),
      rows: [stored_row, placed_row],
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  let SpawnId(placed_number) = placed_row.id
  let labelled =
    objective_spawn_report.labelled(
      refusals: selection.refusals,
      placed: objective_spawn.Placed(
        rows: [placed_row],
        skipped: [],
        click_rows: [],
        click_skipped: [],
        unread_links: [],
        stand_rows: [],
        stand_skipped: [],
        checklist_rows: [],
        checklist_skipped: [],
      ),
    )
  assert list.map(labelled, fn(refusal) { refusal.row })
    == [
      refusal.RowId(id: 1),
      refusal.RowName(
        name: "Creature2 73499 placed in World 9999999 as spawn id "
        <> int.to_string(placed_number),
      ),
    ]
    as "a stored row keeps its id; a placed row is named by what it stands for"
  assert list.map(labelled, fn(refusal) { refusal.table })
    == ["spawn", "kill objective placement"]
    as "the placed row's refusal names the placement, not the spawn table"
  assert list.map(labelled, fn(refusal) { refusal.rule })
    == list.map(selection.refusals, fn(refusal) { refusal.rule })
    as "the rule each broke is the selection's own"
}

pub fn two_objectives_on_one_creature_and_marker_place_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Both objectives count 1: the boss is placed once, not twice.
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  assert list.length(of_creatures(placed:, creatures: [boss])) == 1
  // With objective 21310's count 2 the larger count is placed, not the sum 3.
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_310,
    with: [#("count", Integer(2))],
  )
  let placed =
    placed_by_the_load(
      tables: character_tables.content_over(tables: changed),
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  assert list.length(of_creatures(placed:, creatures: [boss])) == 2
    as "the larger of the counts 1 and 2"
}

/// Each (world, x, z) at which two or more of the rows stand, to the millimetre.
fn shared_places(rows rows: List(Row)) -> List(#(Int, Int, Int)) {
  list.group(rows, fn(row) {
    #(row.world_id, float.round(row.x *. 1000.0), float.round(row.z *. 1000.0))
  })
  |> dict.to_list
  |> list.filter_map(fn(place) {
    case place.1 {
      [_, _, ..] -> Ok(place.0)
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(left, right) { int.compare(left.1, right.1) })
}

pub fn objectives_whose_markers_are_shared_place_no_two_rows_at_one_place_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 4564 (quest 3479, TargetGroup 7288: Creature2 7287 and the group
  // 1463) and 4565 (quest 3480, TargetGroup 1463: 12844, 11945, 11948, 13116,
  // 13117, 13959 and 51126) are type 8, count 8, on markers 12155 to 12158 of
  // World 426 (`table_rows -- QuestObjective 4564 4565`, `-- TargetGroup 7287 7288
  // 1463`, `-- WorldLocation2 12155 12156 12157 12158`). World 426 stores rows of 11945, 11948,
  // 12844, 13116 and 51126, so the creatures to place are 36331, 36335, 13117
  // and 13959. Marker 12157's centre is (4049.0891, -735.689, -5470.0864) with radius
  // 78.62, so its ring slots are 39.31 either side of the centre along x.
  let tables = character_tables.content_tables()
  let held =
    list.index_map(
      [11_945, 11_948, 12_844, 13_116, 51_126],
      fn(creature_id, index) {
        stored(tables:, id: index + 1, creature_id:, world_id: 426)
      },
    )
  let placed =
    placed_by_the_load(tables:, stored: held, factions: creature_faction.none())
  let rows = list.filter(placed.rows, fn(row: Row) { row.world_id == 426 })
  let standing_at = fn(x, z) {
    list.filter(rows, fn(row: Row) { close(row.x, x) && close(row.z, z) })
  }
  assert list.map(standing_at(4088.4006, -5470.0864), fn(row) {
      row.creature_id
    })
    == [13_117]
    as "one Creature2 13117 stands at marker 12157's first ring slot, not one for each of the two objectives"
  assert list.map(standing_at(4009.77705, -5470.0864), fn(row) {
      row.creature_id
    })
    == [13_117]
    as "one Creature2 13117 stands at marker 12157's second ring slot"
  assert shared_places(rows:) == []
    as "no two rows of the two objectives stand at one place"
  // Objective 4564 asks for 36331 twice at marker 12155, 36335 twice at 12156 and
  // 13117 and 13959 twice each at 12157 and 12158; 4565 for 13117 twice at 12155, 13959
  // twice at 12156 and the same as 4564 at the other two. Each objective keeps what
  // it asked of each marker, and a creature both ask of a marker stands once there.
  assert list.map([36_331, 36_335, 13_117, 13_959], fn(creature_id) {
      list.length(of_creatures(placed:, creatures: [creature_id]))
    })
    == [2, 2, 4, 4]
    as "no creature either objective asked for is left out, and none stands twice at a marker"
}

pub fn no_two_creatures_the_real_tables_place_stand_at_one_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let tables = client_tables.with_content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: stored_by_the_world_database(),
      factions: spawn_support.the_boss_is_given_233(tables:),
    )
  let shared = shared_places(rows: list.append(placed.rows, placed.click_rows))
  assert shared == []
    as "no two placed creatures, kill or click, stand at one place of a world"
}

/// What the ground under a marker's ring slots is, to the slot's height.
type Standing {
  /// The slot stands on the ground read at it, a planted raw value's height.
  OnGround(raw: Int)
  /// The slot keeps its marker's own height.
  AtMarkerHeight
}

/// A marker whose centre and ring-slot chunks hold these raw values (a slot with
/// `Error(Nil)` has no chunk), and where each of the three slots stands.
type RingGround {
  RingGround(
    why: String,
    centre: Int,
    first_slot: Result(Int, Nil),
    third_slot: Result(Int, Nil),
    stands: List(Standing),
  )
}

pub fn a_ring_slot_stands_on_the_ground_read_at_it_when_its_marker_is_on_the_ground_and_the_read_is_in_the_ring_band_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 21290: Creature2 73492 and 73567, count 3, marker 51740 in World 3460
  // at (-142.06599, -860.46375, 556.80902), radius 38; 73492 stands twice, so its slots 0 and
  // 2 stand 19 from the centre at the angles 0 and pi from the +x axis towards +z and the slot
  // 1 of 73567 at pi / 2 (`ring_points`). The marker's centre and slot 1 are in the 32-unit
  // chunk x -160 to -128, z 544 to 576; the slot 0 is in the chunk beside it along x and the
  // slot 2 in the chunk before it along x. A raw value of 9500 is the height -860.464, the marker's own, and
  // each raw step is 0.125 (`terrain_support.height`).
  let centre_raw = 9500
  let base =
    RingGround(
      why: "a slot whose ground is 4.6 above its marker's centre stands on it, a slot in its marker's chunk on the chunk's ground, and a slot with no ground read at the marker's height",
      centre: centre_raw,
      first_slot: Ok(centre_raw + 37),
      third_slot: Error(Nil),
      stands: [OnGround(centre_raw + 37), OnGround(centre_raw), AtMarkerHeight],
    )
  let cases = [
    base,
    RingGround(
      why: "a marker whose centre is 100 below the ground (an interior) keeps its height at every slot",
      centre: centre_raw + 800,
      first_slot: Ok(centre_raw + 837),
      third_slot: Ok(centre_raw + 800),
      stands: [AtMarkerHeight, AtMarkerHeight, AtMarkerHeight],
    ),
    RingGround(
      why: "a marker whose centre is 100 above the ground keeps its height at every slot",
      centre: centre_raw - 800,
      first_slot: Ok(centre_raw - 763),
      third_slot: Ok(centre_raw - 800),
      stands: [AtMarkerHeight, AtMarkerHeight, AtMarkerHeight],
    ),
    RingGround(
      ..base,
      why: "a centre 1.875 below the ground is on the ground, inside the 2 the client lifts a unit by",
      centre: centre_raw + 15,
      first_slot: Ok(centre_raw + 52),
      stands: [
        OnGround(centre_raw + 52),
        OnGround(centre_raw + 15),
        AtMarkerHeight,
      ],
    ),
    RingGround(
      ..base,
      why: "a centre 2.125 below the ground is not on it",
      centre: centre_raw + 17,
      first_slot: Ok(centre_raw + 54),
      stands: [AtMarkerHeight, AtMarkerHeight, AtMarkerHeight],
    ),
    RingGround(
      ..base,
      why: "a slot whose ground is 20 above or below the centre, inside the band of the ring's radius 19 plus the lift 2, stands on it",
      first_slot: Ok(centre_raw + 160),
      third_slot: Ok(centre_raw - 160),
      stands: [
        OnGround(centre_raw + 160),
        OnGround(centre_raw),
        OnGround(centre_raw - 160),
      ],
    ),
    RingGround(
      ..base,
      why: "a slot whose ground is 21.25 above or below the centre, outside that band (a pit, a cliff), keeps the centre's height while a slot inside the band stands on the ground",
      first_slot: Ok(centre_raw + 170),
      third_slot: Ok(centre_raw - 170),
      stands: [AtMarkerHeight, OnGround(centre_raw), AtMarkerHeight],
    ),
    RingGround(
      ..base,
      why: "a slot whose chunk holds the raw value 0x1FFF everywhere, the floor of -1024.09 the client's shared default holds, keeps the centre's height",
      first_slot: Ok(0x1FFF),
      third_slot: Ok(0x1FFF),
      stands: [AtMarkerHeight, OnGround(centre_raw), AtMarkerHeight],
    ),
  ]
  let tables = character_tables.content_tables()
  let centre_x = -142.06599
  let centre_z = 556.80902
  let slot_at = fn(index) {
    let angle = maths.pi() *. int.to_float(index) /. 2.0
    #(
      centre_x +. 19.0 *. maths.cos(angle),
      centre_z +. 19.0 *. maths.sin(angle),
    )
  }
  list.each(cases, fn(row) {
    let #(first_x, first_z) = slot_at(0)
    let #(third_x, third_z) = slot_at(2)
    let chunks =
      list.flatten([
        [#(centre_x, centre_z, row.centre)],
        case row.first_slot {
          Ok(raw) -> [#(first_x, first_z, raw)]
          Error(Nil) -> []
        },
        case row.third_slot {
          Ok(raw) -> [#(third_x, third_z, raw)]
          Error(Nil) -> []
        },
      ])
    let placed =
      placed_over(
        tables:,
        stored: the_world_holds_spawns(tables:),
        grounds: dict.from_list([
          #(world, terrain_support.ground_with_chunks(chunks:)),
        ]),
      )
    let rows = of_creatures(placed:, creatures: [73_492, 73_567])
    assert list.length(rows) == 3 as row.why
    assert list.map(rows, fn(placed_row) { placed_row.y })
      |> list.zip(row.stands)
      |> list.all(fn(pair) {
        case pair.1 {
          OnGround(raw:) -> close(pair.0, terrain_support.height(raw:))
          AtMarkerHeight -> close(pair.0, -860.46375)
        }
      })
      as row.why
  })
}

/// The 32-bit float a row's position is, the least a gap can lose in the rounding of two
/// positions of magnitude up to 8192 (a unit in the last place there is 0.00098).
const float32_slack = 0.001

pub fn units_of_one_creature_at_one_marker_stand_at_least_a_metre_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  // The 1 m is the server's marked guess: 260 of the 15,671 stored retail rows (1.7 percent)
  // have a same-creature sibling within 1 m, the 5th percentile of the gap being 1.7 m.
  // Markers 52902 and 52903 (World 3460, radius 1) are the turret 74862's, which objective
  // 21316 counts 2 of; counting 2 k of it deals k to each marker. The ring of k slots on a
  // radius-1 marker is the half-radius 0.5 while that spaces them, wider after.
  let one_radius = fn(radius, units) {
    marker_ring.ring_radius(marker_radius: radius, units:)
  }
  assert close(one_radius(1.0, 1), 0.5)
    as "a creature of one unit asks no more than the half-radius ring its neighbours stand on"
  assert close(one_radius(1.0, 2), 0.5)
    as "2 units stand 1 apart on the ring of 0.5, which is half the radius"
  assert close(
    one_radius(1.0, 8),
    1.0 /. { 2.0 *. maths.sin(maths.pi() /. 8.0) },
  )
    as "8 units need the radius at which 8 chords of 1 close the circle"
  assert close(
    one_radius(1.0, 34),
    1.0 /. { 2.0 *. maths.sin(maths.pi() /. 34.0) },
  )
    as "34 units of one creature need the radius 5.4"
  assert close(one_radius(40.0, 12), 20.0)
    as "12 units on a radius-40 marker are 10 apart on the half-radius ring, which stays"
  let tables = character_tables.content_tables()
  list.each([1, 2, 8, 34], fn(slots) {
    use changed <- fixture_tables.changed(
      table: "QuestObjective",
      id: 21_316,
      with: [#("count", Integer(2 * slots))],
    )
    let placed =
      placed_by_the_load(
        tables: character_tables.content_over(tables: changed),
        stored: the_world_holds_spawns(tables:),
        factions: creature_faction.none(),
      )
    let rows = of_creatures(placed:, creatures: [turret])
    assert list.length(rows) == 2 * slots
      as "the count of units is dealt, k to each of the two markers"
    let near = fn(centre_x, centre_z) {
      list.filter(rows, fn(row: Row) {
        terrain_support.distance(
          across: row.x -. centre_x,
          down: row.z -. centre_z,
        )
        <. 10.0
      })
    }
    list.each([near(80.833504, 426.11499), near(114.16, 428.62701)], fn(group) {
      assert list.length(group) == slots as "k units stand at each marker"
      assert slots == 1
        || collect.nearest_pair(rows: group) >=. 1.0 -. float32_slack
        as {
          "the units of "
          <> int.to_string(slots)
          <> " slots stand at least 1 m apart (within the float32 rounding of a position)"
        }
    })
  })
}

pub fn ring_slots_keep_their_spacing_for_any_radius_and_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // The invariant of `ring_radius`: the chord between neighbouring slots on the ring
  // is at least 1, and the ring is no wider than the half-radius ring unless that
  // ring has them closer.
  use #(radius, slots) <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(500),
    qcheck.tuple2(
      qcheck.bounded_float(from: 0.5, to: 200.0),
      qcheck.bounded_int(from: 2, to: 80),
    ),
  )
  let ring = marker_ring.ring_radius(marker_radius: radius, units: slots)
  let chord = fn(reach) {
    2.0 *. reach *. maths.sin(maths.pi() /. int.to_float(slots))
  }
  assert ring >=. radius /. 2.0 -. 1.0e-9
    as "the ring is never narrower than half the radius"
  assert chord(ring) >=. 1.0 -. 1.0e-9
    as "neighbouring slots stand at least 1 apart"
  assert chord(radius /. 2.0) <. 1.0 || close(ring, radius /. 2.0)
    as "the half-radius ring stays when it already spaces the slots"
}

/// The (x, z) offsets from the centre of the slots of a ring, in slot order.
fn offsets_of(
  radius radius: Float,
  occupants occupants: List(Int),
) -> List(#(Int, Float, Float)) {
  let points = marker_ring.ring_points(marker_radius: radius, occupants:)
  list.zip(occupants, points)
  |> list.map(fn(pair) {
    let #(creature, point) = pair
    #(
      creature,
      point.reach *. maths.cos(point.angle),
      point.reach *. maths.sin(point.angle),
    )
  })
}

/// The shortest distance between two slots of one creature, an infinity when no creature
/// has two.
fn nearest_of_one_creature(slots slots: List(#(Int, Float, Float))) -> Float {
  list.fold(list.combination_pairs(slots), 1.0e30, fn(least, pair) {
    let #(#(one, x, z), #(other, other_x, other_z)) = pair
    case one == other {
      True ->
        float.min(
          least,
          terrain_support.distance(across: x -. other_x, down: z -. other_z),
        )
      False -> least
    }
  })
}

pub fn a_ring_widens_for_the_most_units_of_one_creature_not_for_every_creature_it_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  // Jim approved only that units of ONE creature stand at least 1 m apart; different
  // creatures may stack, as retail does. WorldLocation2 32779 (radius 1, World 1061) stands
  // 33 creatures in 34 slots, one of them twice: its ring is the half radius 0.5, where 34
  // units of one creature would need 5.4.
  let creatures = terrain_support.span(from: 1, to: 33)
  let crowd = list.append(creatures, [7])
  let slots = offsets_of(radius: 1.0, occupants: crowd)
  assert list.length(slots) == 34 as "a slot for each unit"
  list.each(slots, fn(slot) {
    let #(_, x, z) = slot
    assert close(terrain_support.distance(across: x, down: z), 0.5)
      as "33 creatures of 1 or 2 units stand on the half-radius ring of a radius-1 marker"
  })
  assert nearest_of_one_creature(slots) >=. 1.0 -. 1.0e-9
    as "the two units of the creature that stands twice are 1 apart"
  let singles = offsets_of(radius: 1.0, occupants: creatures)
  list.each(singles, fn(slot) {
    let #(_, x, z) = slot
    assert close(terrain_support.distance(across: x, down: z), 0.5)
      as "33 creatures of one unit each stand on the half-radius ring"
  })
  // Marker 33429: 18 slots, 4 units of the most-held creature, a ring of 1 / (2 sin (pi / 4)).
  let held_four =
    list.append(list.repeat(50_457, 4), terrain_support.span(from: 1, to: 14))
  let wide = offsets_of(radius: 1.0, occupants: held_four)
  list.each(wide, fn(slot) {
    let #(_, x, z) = slot
    assert close(
      terrain_support.distance(across: x, down: z),
      1.0 /. { 2.0 *. maths.sin(maths.pi() /. 4.0) },
    )
      as "the ring is the radius four units of one creature need"
  })
  assert nearest_of_one_creature(slots: wide) >=. 1.0 -. 1.0e-9
    as "the four units of one creature stand 1 apart"
  assert marker_ring.ring_points(marker_radius: 1.0, occupants: [5])
    |> list.map(fn(slot) { slot.reach })
    == [0.0]
    as "one unit stands at the centre"
}

pub fn units_of_one_creature_on_a_ring_are_a_metre_apart_for_any_crowd_test() -> Nil {
  use <- owned_test.run(60_000)
  // The invariant of `ring_points`: whatever the creatures and their counts, no two units of
  // one creature on a ring stand closer than 1, and the ring is the one the most-held
  // creature needs (`ring_radius`).
  use #(radius, occupants) <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(500),
    qcheck.tuple2(
      qcheck.bounded_float(from: 0.5, to: 200.0),
      qcheck.generic_list(
        qcheck.bounded_int(from: 1, to: 6),
        qcheck.bounded_int(from: 2, to: 40),
      ),
    ),
  )
  let slots = offsets_of(radius:, occupants:)
  assert nearest_of_one_creature(slots:) >=. 1.0 -. 1.0e-9
    as "two units of one creature stand at least 1 apart"
  assert list.length(
      list.unique(list.map(slots, fn(slot) { #(slot.1, slot.2) })),
    )
    == list.length(slots)
    as "no two units, of one creature or two, stand at one place"
  let most =
    list.group(occupants, fn(creature) { creature })
    |> dict.values
    |> list.map(list.length)
    |> list.fold(0, int.max)
  let expected = marker_ring.ring_radius(marker_radius: radius, units: most)
  list.each(slots, fn(slot) {
    let #(_, x, z) = slot
    assert close(terrain_support.distance(across: x, down: z), expected)
      as "every slot stands on the ring of the most units of one creature"
  })
}

pub fn a_single_slot_on_a_marker_that_stands_on_the_ground_stands_on_the_ground_read_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objectives 21296 and 21310 name the boss 73499 at marker 51744 of World 3460, count 1: a
  // single slot at the centre (429.29544, -388.88251, 253.77565). A unit is lifted at most 2
  // below the ground (`unit.ground_lift`, references/client-facts.toml); `maxVerticalDistance`
  // is the player's cylinder test, not a unit's. A raw step is 0.125 of height.
  let marker_height = -388.88251
  let at = fn(offset_in_steps: Int) {
    terrain_support.raw_of(height: marker_height) + offset_in_steps
  }
  let cases = [
    #(
      "the ground at the marker's height: stands on the read",
      Some(at(0)),
      None,
      True,
    ),
    #("the marker 1.5 above the read stands on it", Some(at(-12)), None, True),
    #("the marker 1.5 below the read stands on it", Some(at(12)), None, True),
    #(
      "the marker 2.5 above the read keeps its own height",
      Some(at(-20)),
      None,
      False,
    ),
    #(
      "the marker 2.5 below the read keeps its own height",
      Some(at(20)),
      None,
      False,
    ),
    #("no read at the place keeps the marker's height", None, None, False),
    #(
      "a marker with maxVerticalDistance 35 is not clamped to its band",
      Some(at(-12)),
      Some(35.0),
      True,
    ),
    #(
      "a marker with maxVerticalDistance 35 keeps its height 2.5 from the read",
      Some(at(-20)),
      Some(35.0),
      False,
    ),
  ]
  let tables = character_tables.content_tables()
  list.each(cases, fn(row) {
    let #(why, raw, vertical, on_ground) = row
    let place = fn(tables) {
      let grounds = case raw {
        Some(raw) ->
          dict.from_list([
            #(
              world,
              terrain_support.ground_with_chunks(chunks: [
                #(429.29544, 253.77565, raw),
              ]),
            ),
          ])
        None -> dict.new()
      }
      placed_over(tables:, stored: the_world_holds_spawns(tables:), grounds:)
    }
    let placed = case vertical {
      Some(distance) -> {
        use changed <- fixture_tables.changed(
          table: "WorldLocation2",
          id: 51_744,
          with: [#("maxVerticalDistance", planted_table.Float(distance))],
        )
        place(character_tables.content_over(tables: changed))
      }
      None -> place(tables)
    }
    let assert [boss_row] = of_creatures(placed:, creatures: [boss]) as why
    let expected = case raw, on_ground {
      Some(raw), True -> terrain_support.height(raw:)
      _, _ -> marker_height
    }
    assert close(boss_row.y, expected) as why
    assert close(boss_row.x, 429.29544) && close(boss_row.z, 253.77565)
      as "the unit stays at the centre"
  })
}

pub fn a_target_with_no_creature2_row_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  // Objective 1889 is type 2 of Creature2 5006, which the client's table lacks.
  assert of_creatures(placed:, creatures: [5006]) == []
  assert list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 1889,
      why: objective_spawn.NoCreatureRow(creature_id: 5006),
    ),
  )
    as "the report names the objective and the creature"
}

pub fn placement_ids_are_at_or_above_the_first_placed_id_whatever_the_stored_ids_are_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  // Stored rows of another world hide no placement, and the one in World 3460 makes it
  // a world with spawns. Stored ids of 1, 2 and 70,880 move no placed id.
  let held = [
    stored(tables:, id: 1, creature_id: boss, world_id: 1387),
    stored(tables:, id: 70_880, creature_id: boss, world_id: 1387),
    stored(tables:, id: 2, creature_id: filler, world_id: world),
  ]
  let placed =
    placed_by_the_load(tables:, stored: held, factions: creature_faction.none())
  assert placed.rows != []
  let numbers = numbers_of(list.append(placed.rows, placed.click_rows))
  assert list.all(numbers, fn(number) {
    number >= first_placed_id && number <= int4_largest
  })
    as "at or above the first placed id and inside the integer column of a stored id and of a used spawn (0008, 0052)"
  assert list.all(numbers, fn(number) {
    !spawn_source.is_run_only_id(SpawnId(number))
  })
    as "never a run-only id"
  assert list.length(list.unique(numbers)) == list.length(numbers)
    as "each id is once"
}

/// An id is the first placed id plus the rank of its (kind, marker, creature, nth) among those
/// every type 5 objective and every kill or linked-use objective of the tables can ask a
/// placement for: kills first, then clicks, each sorted by marker and then creature, each triple
/// holding as many ranks as the most slots any objective gives that creature at that marker (a
/// count dealt over the objective's markers in one world). Where a triple starts depends on
/// every row before it, so the ranks here are counted from the boss's first one: a row another
/// test adds to the fixture moves none of them.
fn ranked(from start: Int, ranks ranks: List(Int)) -> List(Int) {
  list.map(ranks, fn(rank) { start + rank })
}

/// The lowest id of the rows, which start a block of ranks.
fn first_number(rows rows: List(Row)) -> Int {
  let assert Ok(first) =
    numbers_of(rows) |> list.sort(int.compare) |> list.first
    as "a row is placed"
  first
}

pub fn a_placed_id_is_the_first_placed_id_plus_the_rank_of_its_kind_marker_creature_and_nth_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  // Objective 21286 counts 5 of Creature2 73464 at marker 51739: the triple (kill, 51739,
  // 73464) holds five ranks.
  let start = first_number(rows: of_creatures(placed:, creatures: [73_464]))
  assert start >= first_placed_id
  assert numbers_of(of_creatures(placed:, creatures: [73_464]))
    == ranked(from: start, ranks: [0, 1, 2, 3, 4])
    as "the five rows of the boss take the five ranks of its triple, nth 0 to 4"
  // Objective 21290 counts 3 of TargetGroup 14356 (73492, 73567) at marker 51740: the two
  // triples hold three each, from 5 and 8, and the cycle stands 73492, 73567, 73492.
  assert numbers_of(of_creatures(placed:, creatures: [73_492, 73_567]))
    == ranked(from: start, ranks: [5, 8, 6])
    as "a creature of the group stood twice takes nth 0 and 1 of its own triple"
  let bosses = numbers_of(of_creatures(placed:, creatures: [boss]))
  let assert [boss_number] = bosses
    as "objectives 21296 and 21310 name the boss at marker 51744 and place it once"
  assert boss_number > start + 10
    as "the triple of marker 51744 comes after the six ranks of marker 51740"
  let turrets = numbers_of(of_creatures(placed:, creatures: [turret]))
  let assert [first_turret, second_turret] = turrets
    as "one turret stands at each of markers 52902 and 52903"
  assert first_turret > boss_number && second_turret > first_turret
    as "a turret's triple is that of its own marker, after the boss's"
  let mines = click_of(placed:, creatures: [mine, mine_medium, mine_hard])
  assert list.map(mines, fn(row: Row) { row.creature_id })
    == [mine, mine_medium, mine_hard, mine, mine_medium, mine_hard]
    as "the click rows are the mines at the Exile markers 51662 to 51664, then the Dominion markers 52899 to 52901"
  assert first_number(rows: mines) > second_turret
    as "the click triples come after the kill triples, though markers 51662 to 51664 are lower"
  assert numbers_of(mines) == list.sort(numbers_of(mines), int.compare)
    && list.length(list.unique(numbers_of(mines))) == 6
    as "each mine's triple follows that of the marker before it"
}

/// The (Creature2 id, rank) of the rows placed of these creatures, sorted, the ranks counted from
/// `start`.
fn ranks_of(
  placed placed: Placed,
  from start: Int,
  creatures creatures: List(Int),
) -> List(#(Int, Int)) {
  of_creatures(placed:, creatures:)
  |> list.map(fn(row: Row) { #(row.creature_id, number_of(row) - start) })
  |> list.sort(fn(a, b) { int.compare(a.0 * 1000 + a.1, b.0 * 1000 + b.1) })
}

/// A case of stored rows in the WorldZone `area_id`, and the placed rows of the three creatures.
type Kept {
  Kept(
    why: String,
    stored: List(#(Int, Int, Int)),
    area_id: Int,
    placed: List(#(Int, Int)),
  )
}

pub fn adding_or_deleting_stored_rows_leaves_each_surviving_placed_id_unchanged_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  // The stored rows are (id, creature, world). The expected pairs are (creature, rank) of
  // the boss 73464 (objective 21286) and of the group 14356's 73492 and 73567 (objective 21290),
  // the ranks of `a_placed_id_is_the_first_placed_id_plus_the_rank_...`, counted from the boss's
  // first id in the placement beside the world's one row.
  let whole = [
    #(73_464, 0),
    #(73_464, 1),
    #(73_464, 2),
    #(73_464, 3),
    #(73_464, 4),
    #(73_492, 5),
    #(73_492, 6),
    #(73_567, 8),
  ]
  let one_row = #(1, filler, world)
  let start =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
    |> of_creatures(creatures: [73_464])
    |> first_number
  let cases = [
    Kept(
      why: "the world's one row, and an unrelated row in another world",
      stored: [one_row, #(2, filler, 1387)],
      area_id: 5968,
      placed: whole,
    ),
    Kept(
      why: "a row with a higher id than every other",
      stored: [one_row, #(2, filler, 1387), #(70_880, filler, 1387)],
      area_id: 5968,
      placed: whole,
    ),
    Kept(
      why: "the world's row deleted and another with id 9 added in the world",
      stored: [#(9, filler, world)],
      area_id: 5968,
      placed: whole,
    ),
    Kept(
      why: "a stored row of the boss: its five placed rows go, the group's stay",
      stored: [one_row, #(5, 73_464, world)],
      area_id: 5968,
      placed: [#(73_492, 5), #(73_492, 6), #(73_567, 8)],
    ),
    Kept(
      why: "a stored row of 73567 in another top zone: the group stands 73492 three times, its first two ids unchanged and the third the next of its triple, and 73567's id goes",
      stored: [one_row, #(5, 73_567, world)],
      area_id: 12,
      placed: [
        #(73_464, 0),
        #(73_464, 1),
        #(73_464, 2),
        #(73_464, 3),
        #(73_464, 4),
        #(73_492, 5),
        #(73_492, 6),
        #(73_492, 7),
      ],
    ),
    Kept(
      why: "a stored row of 73567 in the marker's top zone: the group's rows go, the boss's stay",
      stored: [one_row, #(5, 73_567, world)],
      area_id: 5968,
      placed: list.take(whole, 5),
    ),
  ]
  list.each(cases, fn(row) {
    let held =
      list.map(row.stored, fn(one) {
        spawn.Row(
          ..stored(tables:, id: one.0, creature_id: one.1, world_id: one.2),
          area_id: row.area_id,
        )
      })
    let placed =
      placed_by_the_load(
        tables:,
        stored: held,
        factions: creature_faction.none(),
      )
    assert ranks_of(placed:, from: start, creatures: [73_464, 73_492, 73_567])
      == row.placed
      as row.why
  })
}

pub fn a_placed_id_names_one_creature_and_world_whatever_stored_rows_are_added_or_deleted_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  // Creatures the fixture places in Worlds 3460 and 22, as (creature, world).
  let pool = [
    #(73_464, world),
    #(73_492, world),
    #(73_567, world),
    #(boss, world),
    #(51_440, 22),
    #(26_436, 22),
  ]
  // A run's stored rows are the drawn ones alone, each with an id of its own below the first
  // placed id, so a run holds a row in no world, one world or both, and two runs differ in
  // which worlds hold a stored row.
  let rows_of = fn(drawn: List(#(Int, Int))) {
    list.index_map(drawn, fn(one, position) {
      let #(choice, high) = one
      let assert Ok(#(creature_id, world_id)) =
        list.drop(pool, choice) |> list.first
        as "the choice is an index of the pool"
      stored(tables:, id: 10 + high * 20 + position, creature_id:, world_id:)
    })
  }
  let rows_drawn =
    qcheck.generic_list(
      elements_from: qcheck.tuple2(
        qcheck.bounded_int(from: 0, to: 5),
        qcheck.bounded_int(from: 0, to: 9_000_000),
      ),
      length_from: qcheck.bounded_int(from: 0, to: 12),
    )
  // 100 draws: each places twice over the fixture's tables, which takes about 5 ms.
  use drawn <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    qcheck.tuple2(rows_drawn, rows_drawn),
  )
  let #(first_run, second_run) = drawn
  let named_by_id = fn(drawn) {
    let placed =
      placed_by_the_load(
        tables:,
        stored: rows_of(drawn),
        factions: creature_faction.none(),
      )
    let rows = list.append(placed.rows, placed.click_rows)
    let named =
      list.map(rows, fn(row: Row) {
        #(number_of(row), #(row.creature_id, row.world_id))
      })
    assert list.length(list.unique(list.map(named, fn(one) { one.0 })))
      == list.length(named)
      as "an id is once in a run"
    assert list.all(named, fn(one) { one.0 >= first_placed_id })
      as "an id is at or above the first placed id"
    dict.from_list(named)
  }
  let first_named = named_by_id(first_run)
  let second_named = named_by_id(second_run)
  dict.each(first_named, fn(number, named) {
    case dict.get(second_named, number) {
      Ok(other) -> {
        assert other == named
          as "an id of both runs names the same creature in the same world"
        Nil
      }
      Error(Nil) -> Nil
    }
  })
}

pub fn two_objectives_of_one_quest_that_name_one_creature_at_one_marker_stand_it_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 6591 holds objective 16170 (type 5, a click) and 10256 (type 2, a kill of
  // Creature2 51440), both on marker 40836 in World 22 (`table_rows -- QuestObjective
  // 10256 16170`), count 1 each; the Jabbithole page of quest 6591 lists one NPC, Pyrius
  // Octavian. The kill row keeps the id it has with no click objective, the kill triple's (kill,
  // 40836, 51440), and the click triple's block stays unused.
  let tables = character_tables.content_tables()
  let placed_with = fn(clicks) {
    placed_with_tables(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 22)],
      factions: creature_faction.none(),
      kills: set.new(),
      clicks:,
    )
  }
  let placed = placed_with(set.from_list([16_170]))
  let kill = of_creatures(placed: placed_with(set.new()), creatures: [51_440])
  assert list.length(kill) == 1
  assert numbers_of(of_creatures(placed:, creatures: [51_440]))
    == numbers_of(kill)
    as "the kill row takes the rank of the kill triple"
  assert click_of(placed:, creatures: [51_440]) == []
    as "the click objective of the same quest is served by the kill row, so no click row stands"
}

pub fn a_kill_row_stands_no_unit_for_a_pane_object_the_world_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  // Objective 8249 (quest 5594, a kill table row) lists in its reward pane the Megatech Warbot
  // 31792 and the Warbot Fuel 31856 (CreationTypeEnum 10), both at marker 17824 in World 870.
  // The world database stores the Warbot as a creature and the fuel as a static object
  // (entity type 10), which no player fights.
  let tables = character_tables.content_tables()
  let warbot = stored(tables:, id: 1, creature_id: 31_792, world_id: 870)
  let fuel =
    spawn.Row(
      ..stored(tables:, id: 2, creature_id: 31_856, world_id: 870),
      entity_type: 10,
    )
  let placed =
    placed_with_kills(
      tables:,
      stored: [warbot, fuel],
      factions: creature_faction.none(),
      kills: set.from_list([8249]),
    )
  assert of_creatures(placed:, creatures: [31_792, 31_856]) == []
    as "the stored Warbot serves the kill, and no second fuel stands beside the object"
}

/// Quest 6591's click objective 16170 and kill objective 10256 (Creature2 51440 at marker 40836 in World 22) with the kill's
/// `count` column set to `count`, over a stored row of another creature in the world, the click objective served by
/// the kill's rows, as the placement over the real tables does it.
fn placed_with_the_kill_count(count count: Int) -> Placed {
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 10_256,
    with: [#("count", Integer(count))],
  )
  let tables = character_tables.content_over(tables: changed)
  placed_with_tables(
    tables:,
    stored: [stored(tables:, id: 1, creature_id: filler, world_id: 22)],
    factions: creature_faction.none(),
    kills: set.new(),
    clicks: set.from_list([16_170]),
  )
}

/// A kill objective of count 3 and a click objective on the one creature at the one marker place 3 rows, the kill's 3
/// (the click's 1, a click being one unit), not their sum 4 and not the click's 1: the placement drops the click want
/// as `served_by_kill` (the kill stand's units serve a quest's objectives that name the creature at the marker once),
/// and the QuestObjective `count` column of the kill objective it reads is the evidence.
/// The same pair at counts 1 and 1 is the case above.
pub fn a_kill_and_a_click_objective_on_one_creature_and_marker_place_the_larger_count_of_units_test() -> Nil {
  use <- owned_test.run(10_000)
  let placed = placed_with_the_kill_count(count: 3)
  assert list.length(of_creatures(placed:, creatures: [51_440])) == 3
    as "the kill's count of 3 is the larger"
  assert click_of(placed:, creatures: [51_440]) == []
    as "the click objective is served by the kill's rows, so no click row stands"
}

pub fn a_stored_spawn_at_or_above_the_first_placed_id_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  let rows =
    list.map(
      [first_placed_id - 1, first_placed_id, first_placed_id + 1],
      fn(id) { stored(tables:, id:, creature_id: filler, world_id: world) },
    )
  let rule =
    "its id is at or above 1000000000, where the spawns the server places begin"
  assert objective_spawn.refusals(stored: rows)
    == [
      refusal.Refusal(
        table: "spawn",
        row: refusal.RowId(first_placed_id),
        rule:,
      ),
      refusal.Refusal(
        table: "spawn",
        row: refusal.RowId(first_placed_id + 1),
        rule:,
      ),
    ]
    as "the rows at and above the first placed id are refused, the one below is not"
}

/// The placement over the client's whole tables and the kill and click rows the migrations
/// seed, with these stored rows.
fn placed_over_the_real_tables(
  tables tables: store.Tables,
  stored stored: List(Row),
  kills kills: Set(Int),
  clicks clicks: Set(Int),
) -> Placed {
  placed_with_tables(
    tables:,
    stored:,
    factions: creature_faction.none(),
    kills:,
    clicks:,
  )
}

/// The creature and the world of each id a placement gives, each id once.
fn named_ids(placed placed: Placed) -> Dict(Int, #(Int, Int)) {
  let rows = objective_spawn.rows_of(placed)
  let named =
    dict.from_list(
      list.map(rows, fn(row: Row) {
        #(number_of(row), #(row.creature_id, row.world_id))
      }),
    )
  assert dict.size(named) == list.length(rows) as "each id is once"
  named
}

pub fn a_placed_id_survives_every_change_of_the_real_stored_rows_test() -> Nil {
  // deadline: 11 s measured: the world database is imported and the client's tables placed over once for each change
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let kills = content_support.objective_ids(table: kill_objective.table)
  let clicks = content_support.objective_ids(table: click_objective.table)
  let run = fn(rows) {
    named_ids(placed: placed_over_the_real_tables(
      tables:,
      stored: rows,
      kills:,
      clicks:,
    ))
  }
  let baseline = run(stored)
  let highest =
    list.fold(stored, 0, fn(highest, row) { int.max(highest, number_of(row)) })
  let assert Ok(template) =
    list.find(stored, fn(row: Row) { row.entity_type == 0 })
    as "the world database holds a creature row"
  let one_per_world =
    list.fold(stored, dict.new(), fn(found, row: Row) {
      case dict.has_key(found, row.world_id) {
        True -> found
        False -> dict.insert(found, row.world_id, row)
      }
    })
    |> dict.values
  // The (world, creature) pairs a change can matter for: stored rows of a creature the
  // baseline places somewhere, and the pairs the baseline places.
  let placed_creatures =
    set.from_list(list.map(dict.values(baseline), fn(named) { named.0 }))
  let every_nth = fn(items: List(a), step: Int, most: Int) -> List(a) {
    list.index_map(items, fn(item, index) { #(index, item) })
    |> list.filter(fn(one) { one.0 % step == 0 })
    |> list.map(fn(one) { one.1 })
    |> list.take(most)
  }
  let deletions =
    list.filter_map(stored, fn(row: Row) {
      case set.contains(placed_creatures, row.creature_id) {
        True -> Ok(#(row.world_id, row.creature_id))
        False -> Error(Nil)
      }
    })
    |> list.unique
    |> list.sort(fn(a, b) {
      int.compare(a.1 * 100_000 + a.0, b.1 * 100_000 + b.0)
    })
    |> every_nth(7, 12)
  let additions =
    dict.values(baseline)
    |> list.unique
    |> list.sort(fn(a, b) {
      int.compare(a.0 * 100_000 + a.1, b.0 * 100_000 + b.1)
    })
    |> every_nth(9, 8)
  // The worlds the baseline places rows in, from the lowest: the change that leaves one of
  // them with no stored row, and the change that leaves it with one row, are the ones that
  // change which worlds hold a stored row.
  let placed_worlds =
    dict.values(baseline)
    |> list.map(fn(named) { named.1 })
    |> list.unique
    |> list.sort(int.compare)
  let some_placed_worlds =
    list.flatten([
      list.take(placed_worlds, 2),
      every_nth(placed_worlds, 5, 3),
      list.take(list.reverse(placed_worlds), 2),
    ])
    |> list.unique
  let changes =
    list.flatten([
      [
        #("one stored row per world", one_per_world),
        #("a stored row above the highest id", [
          spawn.Row(..template, id: SpawnId(highest + 1)),
          ..stored
        ]),
        #(
          "the highest stored row deleted",
          list.filter(stored, fn(row) { number_of(row) != highest }),
        ),
      ],
      list.map(deletions, fn(pair) {
        #(
          "every stored row of creature "
            <> int.to_string(pair.1)
            <> " in World "
            <> int.to_string(pair.0)
            <> " deleted",
          list.filter(stored, fn(row: Row) {
            #(row.world_id, row.creature_id) != pair
          }),
        )
      }),
      list.map(some_placed_worlds, fn(world_id) {
        #(
          "every stored row of World " <> int.to_string(world_id) <> " deleted",
          list.filter(stored, fn(row: Row) { row.world_id != world_id }),
        )
      }),
      list.map(some_placed_worlds, fn(world_id) {
        #(
          "every stored row of World "
            <> int.to_string(world_id)
            <> " replaced by one",
          [
            spawn.Row(..template, id: SpawnId(highest + 1), world_id:),
            ..list.filter(stored, fn(row: Row) { row.world_id != world_id })
          ],
        )
      }),
      list.map(additions, fn(pair) {
        #(
          "a stored row of creature "
            <> int.to_string(pair.0)
            <> " in World "
            <> int.to_string(pair.1)
            <> " added",
          [
            spawn.Row(
              ..template,
              id: SpawnId(highest + 1),
              creature_id: pair.0,
              world_id: pair.1,
            ),
            ..stored
          ],
        )
      }),
    ])
  assert list.all(dict.keys(baseline), fn(number) {
    number >= first_placed_id && number <= int4_largest
  })
    as "every placed id is at or above the first placed id and inside the integer column"
  let after = list.map(changes, fn(change) { #(change.0, run(change.1)) })
  list.each(after, fn(change) {
    let #(why, named) = change
    assert list.all(dict.keys(named), fn(number) {
      number >= first_placed_id && number <= int4_largest
    })
      as {
        why
        <> ": every placed id is at or above the first placed id and inside the integer column"
      }
    dict.each(baseline, fn(number, was) {
      case dict.get(named, number) {
        Ok(now) -> {
          assert now == was
            as {
              why
              <> ": an id of the baseline names the same creature in the same world"
            }
          Nil
        }
        Error(Nil) -> Nil
      }
    })
  })
  assert list.any(after, fn(change) {
    set.from_list(dict.keys(change.1)) != set.from_list(dict.keys(baseline))
  })
    as "some change adds or removes a placed row, so the runs are not the baseline again"
  assert list.any(after, fn(change) {
    string.starts_with(change.0, "every stored row of World ")
    && string.ends_with(change.0, " deleted")
    && dict.size(change.1) < dict.size(baseline)
  })
    as "deleting every stored row of a world that holds placed rows removes placed rows"
  let placed = placed_over_the_real_tables(tables:, stored:, kills:, clicks:)
  let pyrius = 51_440
  assert numbers_of(of_creatures(placed:, creatures: [pyrius]))
    != numbers_of(click_of(placed:, creatures: [pyrius]))
    as "marker 40836's Creature2 51440 is a kill row and a click row, with ids of their own"
}

pub fn the_placed_checklist_targets_of_the_real_tables_take_the_indexes_after_the_stored_ones_test() -> Nil {
  // deadline: 20 s measured: the world database is imported, and the client's tables placed over and the checklist indexes of every spawn assigned once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let placed =
    placed_over_the_real_tables(
      tables:,
      stored:,
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: click_objective.table),
    )
  let placed_rows = list.append(placed.rows, placed.click_rows)
  let candidates =
    collect.candidates_of(
      tables:,
      rows: list.append(stored, placed_rows),
      sets: creature_set.none(),
    )
  let indexes =
    checklist_index.assign(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  let targets =
    checklist_index.checklists(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
    |> list.flat_map(fn(found) { { found.2 }.targets })
    |> set.from_list
  let placed_targets =
    list.filter(placed_rows, fn(row: Row) { set.contains(targets, row.id) })
  // Objective 7207 (quest 5070) counts 500 of 16 targets, 15 of them stored: the stored
  // ones hold 0 to 14 and the placed Creature2 21517 at marker 15289 takes 15. Objective
  // 16235 (quest 6587) counts 3 of one target, the placed Creature2 30307 at marker 24531,
  // which takes 0. The same as when placed ids followed the stored ones in stand order.
  // Objective 16438 (quest 9091 slot 1, type 10 over TargetGroup 8081, which holds only
  // Creature2 53344, count 3) is a checklist since type 10 with a group is one: its one
  // target is the placed click row of Creature2 53344 at marker 41983 in World 1061
  // (objective 16437, type 5, which that creature's questAnimStateId 9091 and index 0 link),
  // and it takes 0 too.
  assert list.map(placed_targets, fn(row: Row) { row.creature_id })
    |> list.sort(int.compare)
    == [21_517, 30_307, 53_344]
    as "of the kill and click rows placed, only those three are the target of a checklist"
  let index_of = fn(creature_id) {
    let assert Ok(row) =
      list.find(placed_targets, fn(row: Row) { row.creature_id == creature_id })
      as "the placed target is there"
    dict.get(indexes, row.id)
  }
  assert index_of(21_517) == Ok(15)
    as "opcode.0x262: the placed target takes the index after the fifteen stored ones"
  assert index_of(30_307) == Ok(0)
    as "opcode.0x262: the lone placed target takes the lowest index"
  assert index_of(53_344) == Ok(0)
    as "opcode.0x262: the lone placed target of objective 16438 takes the lowest index"
}

pub fn the_type_10_objectives_with_fewer_targets_than_their_count_are_the_ones_the_gap_names_test() -> Nil {
  // deadline: 20 s measured: the world database is imported and the client's tables placed over once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let placed =
    placed_over_the_real_tables(
      tables:,
      stored:,
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: click_objective.table),
    )
  let candidates =
    collect.candidates_of(
      tables:,
      rows: list.append(stored, objective_spawn.rows_of(placed)),
      sets: creature_set.none(),
    )
  // A checklist objective counts one bit for each target spawn, so it reaches its count only
  // with that many targets. The type 10 rows whose data names no TargetGroup row have no
  // target at all and are the gap's other line.
  let checklists =
    checklist_index.checklists(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
  let short =
    checklists
    |> list.filter(fn(found) {
      let #(_, objective_id, checklist) = found
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
        as "a checklist names a QuestObjective row"
      row.type_ == 10
      && result.is_ok(target_group_row.get(tables:, id: TargetGroupId(row.data)))
      && list.length(checklist.targets) < checklist.count
    })
    |> list.map(fn(found) { found.1 })
    |> list.unique
    |> list.sort(int.compare)
  assert short == list.sort(objective.short_group_objectives, int.compare)
    as "the type 10 objectives with a TargetGroup that holds fewer spawns (stored or placed) than the count are the ones the gap names"
}

/// Over the client's real tables and the world database's stored rows (with
/// migration 0008's), what the placement does for every kill objective with a
/// marker. The expected totals are counts over the same tables and rows made
/// apart from the server's code, by a scratch Python script that reads the
/// QuestObjective, TargetGroup, WorldLocation2 and Creature2 rows
/// (`table_rows` dumps) and `spawn.tsv`, plus the pair migration 0102's rows
/// add (objective 18148, Creature2 59545, in World 1336):
/// - 619 pairs of a kill objective and a stored world one of its markers is in,
///   for an objective with a creature that has a Creature2 row;
/// - 343 of those pairs have a stored spawn of every creature of the objective in
///   the world, so nothing is placed for them, and the rest are placed the
///   objective's count at its markers there;
/// - each pair not stored has the objective's count of its own creatures standing
///   in its markers' circles (`one_objective`), whatever other objectives share the
///   markers;
/// - no row is placed in a world with no stored spawn, and the selection refuses
///   none of the rows. The count of rows the placement makes is the coverage run's,
///   not a literal here.
pub fn every_kill_objective_with_a_marker_places_or_has_a_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let tables = client_tables.with_content_tables()
  let factions = spawn_support.the_boss_is_given_233(tables:)
  let stored = the_world_databases_spawns()
  let placed = placed_by_the_load(tables:, stored:, factions:)
  // The world of the plots holds the plot's exit pad and no objective's creature.
  let worlds =
    spawn_support.creature_worlds(rows: stored)
    |> set.delete(start_place.skyplot_world)
  // The Veteran Selene (Creature2 28736) of World 1271 counts for the goal of the stored
  // Normal one, who stands for both.
  let held =
    objective_spawn.held_by(stored:, kinds: spawn_support.turret_kinds())
    |> set.insert(#(1271, 28_736))
  let kill_objectives =
    list.filter(quest_objective.all(tables), fn(objective) {
      list.contains([2, 8, 16], objective.type_)
      && quest_row.marker_ids(objective:) != []
    })
  // Each pair of an objective and a stored world one of its markers is in has a
  // stored spawn of every creature there, the objective's count of its own
  // placed creatures standing in its own markers' circles, or a stored member of
  // its group that serves it; what is left out is named in the report.
  let pairs =
    list.flat_map(kill_objectives, fn(objective) {
      one_objective(tables:, placed:, worlds:, held:, objective:)
    })
  assert list.length(pairs) == 619
    as "the pairs of a kill objective and a stored world its markers are in"
  assert list.count(pairs, fn(pair) { pair.1 == AllStored }) == 347
    as "the pairs whose creatures are all stored there, 4 of them Selene's, for whom the stored Normal one stands"
  assert list.count(pairs, fn(pair) { pair.1 == MemberServes }) == 164
    as "the pairs a stored member of the group serves, with fewer than the count stood"
  assert list.all(placed.rows, fn(row: Row) {
    set.contains(worlds, row.world_id)
  })
    as "no row is placed in a world the server holds no spawns for"
  assert without_a_creature(tables:, placed:, held:) == []
    as "an objective, one with no marker too, whose every creature a stored member of another objective's group left out"
  // The load's checks refuse none of the placed rows, which would stop the start.
  let selection =
    spawn.select(
      kills: set.new(),
      rows: placed.rows,
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.turret_kinds(),
      vendor_creatures: set.new(),
      factions:,
    )
  assert selection.refusals == []
    as "a placed row that the checks refuse would stop the server's start"
}

/// The objectives that count kills, or collect what their reward pane's creatures drop, and
/// have a creature the report names as left out for a stored group member, while none of their
/// creatures is stored or stands.
fn without_a_creature(
  tables tables: store.Tables,
  placed placed: Placed,
  held held: Set(#(Int, Int)),
) -> List(Int) {
  let standing =
    list.map(placed.rows, fn(row: Row) { row.creature_id })
    |> list.append(list.map(set.to_list(held), fn(pair) { pair.1 }))
    |> set.from_list
  let left_out =
    list.filter_map(placed.skipped, fn(skipped) {
      case skipped.why {
        objective_spawn.GroupCreatureStored(creature_id:, ..) -> Ok(creature_id)
        _ -> Error(Nil)
      }
    })
    |> set.from_list
  list.filter_map(quest_objective.all(tables), fn(objective) {
    let creatures = case objective.type_ {
      2 -> [objective.data]
      8 | 16 -> target_group.listed_creatures(tables:, group: objective.data)
      4 | 32 ->
        target_group.listed_creatures(
          tables:,
          group: objective.target_group_id_reward_pane,
        )
      _ -> []
    }
    case
      list.any(creatures, set.contains(left_out, _))
      && !list.any(creatures, set.contains(standing, _))
    {
      True -> Ok(objective.id)
      False -> Error(Nil)
    }
  })
}

/// The stored spawns of a database of the test's own that holds the world database and the
/// migrations' rows.
fn the_world_databases_spawns() -> List(Row) {
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  content_support.stored_spawns(database:)
}

pub fn no_marker_of_grimvault_holds_a_crowd_of_a_rare_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let tables = client_tables.with_content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_databases_spawns(),
      factions: spawn_support.the_boss_is_given_233(tables:),
    )
  // The creatures of the groups of Grimvault's kill objectives that the world database
  // gives no place, each a group member beside stored ones.
  list.each([58_708, 62_223, 62_241, 62_195, 62_202], fn(rare) {
    assert list.filter(of_creatures(placed:, creatures: [rare]), fn(row) {
        row.world_id == grimvault
      })
      == []
      as { "no unit of Creature2 " <> int.to_string(rare) <> " stands" }
    assert list.any(placed.skipped, fn(skipped) {
      case skipped.why {
        objective_spawn.GroupCreatureStored(creature_id:, world_id:, ..) ->
          creature_id == rare && world_id == grimvault
        _ -> False
      }
    })
      as { "Creature2 " <> int.to_string(rare) <> " is reported as left out" }
  })
}

/// How a pair of a kill objective and a world is served.
type Served {
  /// Every creature of the objective has a stored spawn there.
  AllStored
  /// The objective's count of its creatures with no stored spawn stands in its markers.
  CountStands
  /// Fewer stand: a stored member of the objective's group serves it.
  MemberServes
}

/// The pairs of one kill objective and a stored world one of its markers is in,
/// each with how it is served; the checks of the objective are asserted.
fn one_objective(
  tables tables: store.Tables,
  placed placed: Placed,
  worlds worlds: Set(Int),
  held held: Set(#(Int, Int)),
  objective objective: quest_objective.QuestObjective,
) -> List(#(Int, Served)) {
  let creatures = creatures_of(tables:, objective:)
  let with_rows =
    list.filter(creatures, fn(creature_id) {
      creature2.get(tables, Creature2Id(creature_id)) |> result_ok
    })
  list.each(creatures, fn(creature_id) {
    assert list.contains(with_rows, creature_id)
      || list.contains(
        placed.skipped,
        objective_spawn.Skipped(
          objective_id: objective.id,
          why: objective_spawn.NoCreatureRow(creature_id:),
        ),
      )
      as {
        "objective "
        <> int.to_string(objective.id)
        <> " names creature "
        <> int.to_string(creature_id)
        <> ", which has no row and is not reported"
      }
  })
  assert objective.type_ == 2
    || creatures != []
    || list.contains(
      placed.skipped,
      objective_spawn.Skipped(
        objective_id: objective.id,
        why: objective_spawn.NamesNoCreature(group_id: objective.data),
      ),
    )
    as {
      "objective "
      <> int.to_string(objective.id)
      <> "'s group lists no creature and is not reported"
    }
  let marker_worlds =
    quest_row.marker_ids(objective:)
    |> list.filter_map(fn(marker_id) {
      marker_world(
        tables:,
        placed:,
        worlds:,
        objective_id: objective.id,
        marker_id:,
      )
    })
    |> list.unique
  case with_rows {
    [] -> []
    _ ->
      list.map(marker_worlds, fn(world_id) {
        let free =
          list.filter(with_rows, fn(creature_id) {
            !set.contains(held, #(world_id, creature_id))
          })
        let own_circles =
          place_objective.markers(tables:, objective:)
          |> list.filter(fn(marker) { marker.world_id == world_id })
          |> list.map(fn(marker) { #(marker, most_units_at(placed:, marker:)) })
        let own_rows =
          list.count(placed.rows, fn(row: Row) {
            row.world_id == world_id
            && list.contains(free, row.creature_id)
            && list.any(own_circles, fn(circle) {
              stands_in(row:, marker: circle.0, units: circle.1)
            })
          })
        let member_serves =
          list.any(placed.skipped, fn(skipped) {
            case skipped.why {
              objective_spawn.GroupCreatureStored(
                stored_id:,
                world_id: served_world,
                ..,
              ) ->
                skipped.objective_id == objective.id
                && served_world == world_id
                && set.contains(held, #(world_id, stored_id))
              _ -> False
            }
          })
        assert free == [] || own_rows >= objective.count || member_serves
          as {
            "objective "
            <> int.to_string(objective.id)
            <> " counts "
            <> int.to_string(objective.count)
            <> " and "
            <> int.to_string(own_rows)
            <> " of its creatures stand in its markers in World "
            <> int.to_string(world_id)
            <> ", where it has no stored spawn of "
            <> int.to_string(list.length(free))
            <> " of them"
          }
        let served = case free, own_rows >= objective.count {
          [], _ -> AllStored
          _, True -> CountStands
          _, False -> MemberServes
        }
        #(world_id, served)
      })
  }
}

/// The world of a marker that the server holds spawns for; a marker with no row,
/// and one in a world with no stored spawn, are reported with that reason.
fn marker_world(
  tables tables: store.Tables,
  placed placed: Placed,
  worlds worlds: Set(Int),
  objective_id objective_id: Int,
  marker_id marker_id: Int,
) -> Result(Int, Nil) {
  case world_location2.get(tables:, id: id.WorldLocation2Id(marker_id)) {
    Error(Nil) -> {
      assert list.contains(
        placed.skipped,
        objective_spawn.Skipped(
          objective_id:,
          why: objective_spawn.NoMarkerRow(marker_id:),
        ),
      )
        as "a marker with no row is reported"
      Error(Nil)
    }
    Ok(marker) ->
      case set.contains(worlds, marker.world_id) {
        True -> Ok(marker.world_id)
        False -> {
          assert list.contains(
            placed.skipped,
            objective_spawn.Skipped(
              objective_id:,
              why: objective_spawn.NoSpawnsInWorld(
                marker_id:,
                world_id: marker.world_id,
              ),
            ),
          )
            as "a marker in a world with no stored spawn is reported"
          Error(Nil)
        }
      }
  }
}

/// The most units of one creature that stand within 2 m of the marker's circle, of every kind
/// of row: the marker has one ring for every creature it stands, as wide as this many units of
/// one creature need, so the checklist units of one creature push the others out with them.
fn most_units_at(
  placed placed: Placed,
  marker marker: world_location2.WorldLocation2,
) -> Int {
  objective_spawn.rows_of(placed)
  |> list.filter(fn(row: Row) {
    row.world_id == marker.world_id
    && terrain_support.distance(
      across: row.x -. marker.position0,
      down: row.z -. marker.position2,
    )
    <=. marker.radius +. 2.0
  })
  |> list.group(fn(row: Row) { row.creature_id })
  |> dict.values
  |> list.map(list.length)
  |> list.fold(0, int.max)
}

/// Whether the row stands within the marker's circle, horizontally, or the wider ring that
/// `units` units of one creature need on a small marker to stand 1 m apart.
fn stands_in(
  row row: Row,
  marker marker: world_location2.WorldLocation2,
  units units: Int,
) -> Bool {
  let dx = row.x -. marker.position0
  let dz = row.z -. marker.position2
  let reach =
    float.max(
      marker.radius,
      marker_ring.ring_radius(marker_radius: marker.radius, units:),
    )
    +. 0.01
  dx *. dx +. dz *. dz <=. reach *. reach
}

fn result_ok(found: Result(a, Nil)) -> Bool {
  case found {
    Ok(_) -> True
    Error(Nil) -> False
  }
}

/// The creature ids the objective names: type 2's data, or the creatures its
/// group lists.
fn creatures_of(
  tables tables: store.Tables,
  objective objective: quest_objective.QuestObjective,
) -> List(Int) {
  case objective.type_ {
    2 -> [objective.data]
    _ -> target_group.listed_creatures(tables:, group: objective.data)
  }
}

pub fn the_placed_boss_takes_its_chosen_faction_and_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objectives 21296 and 21310 name Creature2 73499 at marker 51744; its Creature2 row
  // gives faction 219, Friendly to both player factions, and creature_faction
  // 73499 -> 233 stands it with 233, Hostile to both (Faction2Relationship 746).
  let tables = character_tables.content_tables()
  let factions = spawn_support.the_boss_is_given_233(tables:)
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions:,
    )
  let assert [row] = of_creatures(placed:, creatures: [boss])
    as "one boss, for two objectives of the same creature and marker"
  assert row.faction_id == 233 && row.base_faction_id == 233
    as "the placed row carries the chosen faction as its faction and its base faction"
  let selection =
    spawn.select(
      kills: set.new(),
      rows: placed.rows,
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions:,
    )
  let assert Ok(started) = dict.get(selection.worlds, world)
    as "the selection holds world 3460"
  assert dict.has_key(started.by_id, row.id)
    as "the boss starts: with 233 it is no longer Friendly to both"
}

// Click targets: the creatures a type 5 or 32 objective is linked to
// (`objective_link.links`). The tutorial's three mines (Creature2 73463, 73667
// and 73668, CreationTypeEnum 20) are each linked to an Exile objective of quest
// 10518 and a Dominion objective of quest 10524; the markers, read from the
// client's WorldLocation2 rows, all in World 3460, zone 5967, radius 1, facing
// (0, 0, 0, 1) (yaw 0):
// - 51662 at (-70.4453, -868.839, 383.553), objective 21287 (73463, Exile);
// - 51663 at (-87.8594, -868.839, 414.038), objective 21340 (73667, Exile);
// - 51664 at (-119.41, -868.839, 424.962), objective 21318 (73668, Exile);
// - 52899 at (72.9871, -872.0891, 357.634), objective 21313 (73463, Dominion);
// - 52900 at (53.515, -872.0891, 374.479), objective 21314 (73667, Dominion);
// - 52901 at (43.1171, -872.0891, 395.189), objective 21315 (73668, Dominion).
// The world database stores the three Exile mines as entity type 32 rows 29098
// to 29100 (`spawn.tsv`), each 0.25 above its marker. Creature2 12919
// (CreationTypeEnum 8) is linked to the type 32 objective 4813, whose markers
// 9181, 9182 and 9962 are in World 426.

const mine = 73_463

const mine_medium = 73_667

const mine_hard = 73_668

const exile_marker = 51_662

const dominion_marker = 52_899

/// The three mines as the world database stores them, standing at the Exile markers.
fn the_exile_mines_stored(tables tables: store.Tables) -> List(Row) {
  [
    stored_at(tables:, id: 29_098, creature_id: mine, place: #(
      -70.4453,
      -868.5904,
      383.553,
    )),
    stored_at(tables:, id: 29_099, creature_id: mine_medium, place: #(
      -87.8594,
      -868.72217,
      414.038,
    )),
    stored_at(tables:, id: 29_100, creature_id: mine_hard, place: #(
      -119.41,
      -868.8015,
      424.962,
    )),
  ]
}

/// A stored row of the creature in World 3460 as a static object (entity type 32)
/// standing at (x, y, z).
fn stored_at(
  tables tables: store.Tables,
  id id: Int,
  creature_id creature_id: Int,
  place place: #(Float, Float, Float),
) -> Row {
  in_world_at(tables:, id:, creature_id:, world_id: world, place:)
}

fn in_world_at(
  tables tables: store.Tables,
  id id: Int,
  creature_id creature_id: Int,
  world_id world_id: Int,
  place place: #(Float, Float, Float),
) -> Row {
  spawn.Row(
    ..stored(tables:, id:, creature_id:, world_id:),
    entity_type: 32,
    x: place.0,
    y: place.1,
    z: place.2,
  )
}

/// The click rows placed of these creatures, in the order placed.
fn click_of(
  placed placed: Placed,
  creatures creatures: List(Int),
) -> List(Row) {
  list.filter(placed.click_rows, fn(row: Row) {
    list.contains(creatures, row.creature_id)
  })
}

/// The name of a skip's reason, matched without a catch-all so a new reason is
/// seen here.
fn reason_of(why: objective_spawn.Why) -> String {
  case why {
    objective_spawn.NoCreatureRow(..) -> "NoCreatureRow"
    objective_spawn.NamesNoCreature(..) -> "NamesNoCreature"
    objective_spawn.NoMarkerRow(..) -> "NoMarkerRow"
    objective_spawn.NoSpawnsInWorld(..) -> "NoSpawnsInWorld"
    objective_spawn.TurretHasNoKind(..) -> "TurretHasNoKind"
    objective_spawn.NotStarted(..) -> "NotStarted"
    objective_spawn.GoalCreatureStored(..) -> "GoalCreatureStored"
    objective_spawn.CountOverIndexes(..) -> "CountOverIndexes"
    objective_spawn.GroupNotCreatureList(..) -> "GroupNotCreatureList"
    objective_spawn.TestGroup(..) -> "TestGroup"
    objective_spawn.GroupCreatureStored(..) -> "GroupCreatureStored"
    objective_spawn.EveryReceiverHides(..) -> "EveryReceiverHides"
  }
}

/// Whether the row stands at the point.
fn stands_at(row row: Row, x x: Float, y y: Float, z z: Float) -> Bool {
  close(row.x, x) && close(row.y, y) && close(row.z, z)
}

fn the_marker_of(
  tables tables: store.Tables,
  marker_id marker_id: Int,
) -> world_location2.WorldLocation2 {
  let assert Ok(marker) =
    world_location2.get(tables:, id: id.WorldLocation2Id(marker_id))
    as "the fixture holds the marker"
  marker
}

/// The click placement over the changed tables, with World 3460 held by one row
/// of a creature no objective names.
fn click_placed_in_world(tables tables: store.Tables) -> Placed {
  let content = character_tables.content_over(tables:)
  placed_by_the_load(
    tables: content,
    stored: the_world_holds_spawns(tables: content),
    factions: creature_faction.none(),
  )
}

pub fn the_dominion_mines_stand_at_their_markers_when_the_exile_mines_are_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_exile_mines_stored(tables:),
      factions: creature_faction.none(),
    )
  let assert [first, second, third] = placed.click_rows
    as "exactly the three Dominion mines, none at the Exile markers"
  assert list.map([first, second, third], fn(row) { row.creature_id })
    == [mine, mine_medium, mine_hard]
  assert stands_at(row: first, x: 72.9871, y: -872.0891, z: 357.634)
    as "73463 at marker 52899"
  assert stands_at(row: second, x: 53.515, y: -872.0891, z: 374.479)
    as "73667 at marker 52900"
  assert stands_at(row: third, x: 43.1171, y: -872.0891, z: 395.189)
    as "73668 at marker 52901"
  list.each([first, second, third], fn(row) {
    assert row.world_id == world && row.area_id == 5967
      as "the marker's world and zone"
    assert close(row.rotation_x, 0.0)
      && close(row.rotation_y, 0.0)
      && close(row.rotation_z, 0.0)
      as "the marker's facing, yaw 0"
    assert row.entity_type == 32
      as "CreationTypeEnum 20 pairs with unit type 32"
    assert row.health == None && row.level == None
      as "no health or level of its own"
  })
}

pub fn a_stored_row_of_a_static_unit_type_serves_its_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Row 29098 alone, entity type 32, 0.25 above marker 51662.
  let placed =
    placed_by_the_load(
      tables:,
      stored: [
        stored_at(tables:, id: 29_098, creature_id: mine, place: #(
          -70.4453,
          -868.5904,
          383.553,
        )),
      ],
      factions: creature_faction.none(),
    )
  let assert [row] = click_of(placed:, creatures: [mine])
    as "one row of the mine: the Dominion marker has none"
  assert stands_at(row:, x: 72.9871, y: -872.0891, z: 357.634)
    as "placed at 52899, not at 51662, which the stored static row serves"
}

pub fn a_marker_a_stored_spawn_stands_nearest_gets_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: [
        stored_at(tables:, id: 5, creature_id: mine, place: #(
          72.9871,
          -872.0891,
          357.634,
        )),
      ],
      factions: creature_faction.none(),
    )
  let assert [row] = click_of(placed:, creatures: [mine])
    as "one row of the mine"
  assert stands_at(row:, x: -70.4453, y: -868.839, z: 383.553)
    as "placed at 51662, the marker no stored row stands nearest in"
}

/// The point the fraction `along` of the way from marker 51662 to marker 52899 in
/// x and z, at the height of 51662.
fn along_the_way(
  tables tables: store.Tables,
  along along: Float,
) -> #(Float, Float, Float) {
  let from = the_marker_of(tables:, marker_id: exile_marker)
  let to = the_marker_of(tables:, marker_id: dominion_marker)
  #(
    from.position0 +. along *. { to.position0 -. from.position0 },
    from.position1,
    from.position2 +. along *. { to.position2 -. from.position2 },
  )
}

pub fn a_stored_spawn_serves_one_marker_only_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let near_exile =
    placed_by_the_load(
      tables:,
      stored: [
        stored_at(
          tables:,
          id: 5,
          creature_id: mine,
          place: along_the_way(tables:, along: 0.3),
        ),
      ],
      factions: creature_faction.none(),
    )
  let assert [row] = click_of(placed: near_exile, creatures: [mine])
    as "one row of the mine"
  assert stands_at(row:, x: 72.9871, y: -872.0891, z: 357.634)
    as "a row nearer 51662 serves 51662 only: placed at 52899"
  let near_dominion =
    placed_by_the_load(
      tables:,
      stored: [
        stored_at(
          tables:,
          id: 5,
          creature_id: mine,
          place: along_the_way(tables:, along: 0.7),
        ),
      ],
      factions: creature_faction.none(),
    )
  let assert [row] = click_of(placed: near_dominion, creatures: [mine])
    as "one row of the mine"
  assert stands_at(row:, x: -70.4453, y: -868.839, z: 383.553)
    as "a row nearer 52899 serves 52899 only: placed at 51662"
}

pub fn a_tie_goes_to_the_lower_marker_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let exile = the_marker_of(tables:, marker_id: exile_marker)
  // Marker 52899 moves to 2 above 51662 in z, and the row stands 1 above 51662,
  // so both markers are exactly 1 away in (x, z).
  use changed <- fixture_tables.changed(
    table: "WorldLocation2",
    id: dominion_marker,
    with: [
      #("position0", planted_table.Float(exile.position0)),
      #("position2", planted_table.Float(exile.position2 +. 2.0)),
    ],
  )
  let placed =
    placed_by_the_load(
      tables: character_tables.content_over(tables: changed),
      stored: [
        stored_at(tables:, id: 5, creature_id: mine, place: #(
          exile.position0,
          exile.position1,
          exile.position2 +. 1.0,
        )),
      ],
      factions: creature_faction.none(),
    )
  let assert [row] = click_of(placed:, creatures: [mine])
    as "one row of the mine: the tie serves 51662, so 52899 is the one placed"
  assert close(row.x, exile.position0) && close(row.z, exile.position2 +. 2.0)
    as "placed at the moved marker 52899"
}

pub fn a_stored_row_in_another_world_serves_no_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // 73463's only stored row is in World 1387, and a row of another creature holds
  // World 3460 (both markers' world).
  let placed =
    placed_by_the_load(
      tables:,
      stored: [
        in_world_at(tables:, id: 5, creature_id: mine, world_id: 1387, place: #(
          -70.4453,
          -868.5904,
          383.553,
        )),
        ..the_world_holds_spawns(tables:)
      ],
      factions: creature_faction.none(),
    )
  let assert [first, second] = click_of(placed:, creatures: [mine])
    as "one row at each marker"
  assert stands_at(row: first, x: -70.4453, y: -868.839, z: 383.553)
    as "51662 first"
  assert stands_at(row: second, x: 72.9871, y: -872.0891, z: 357.634)
    as "then 52899"
}

pub fn a_placed_target_takes_the_unit_type_of_its_creation_type_test() -> Nil {
  use <- owned_test.run(60_000)
  // 73667 becomes a CreationTypeEnum 0 creature; 73463 stays 20 and 12919 is 8.
  use changed <- fixture_tables.changed(
    table: "Creature2",
    id: mine_medium,
    with: [#("CreationTypeEnum", Integer(0))],
  )
  let tables = character_tables.content_over(tables: changed)
  let fillers = [
    stored(tables:, id: 1, creature_id: filler, world_id: world),
    stored(tables:, id: 2, creature_id: filler, world_id: 426),
  ]
  let placed =
    placed_by_the_load(
      tables:,
      stored: fillers,
      factions: creature_faction.none(),
    )
  let mines = click_of(placed:, creatures: [mine])
  assert list.length(mines) == 2
    && list.all(mines, fn(row) { row.entity_type == 32 })
    as "CreationTypeEnum 20 is placed as unit type 32, at both its markers"
  let collectible = click_of(placed:, creatures: [12_919])
  assert list.length(collectible) == 3
    && list.all(collectible, fn(row) {
      row.entity_type == 8 && row.world_id == 426
    })
    as "CreationTypeEnum 8 is placed as unit type 8 at 9181, 9182 and 9962"
  let plain = click_of(placed:, creatures: [mine_medium])
  assert list.length(plain) == 2
    && list.all(plain, fn(row) { row.entity_type == 0 })
    as "CreationTypeEnum 0 is placed as unit type 0"
}

pub fn a_click_marker_stands_as_the_unit_type_of_its_creation_type_test() -> Nil {
  use <- owned_test.run(60_000)
  // `0x140479560`: the unit type equals the creation type for 0 to 14; 18 pairs with 19
  // and 20 with 32 (world database, a guess). A value the client refuses (26 and over,
  // `0x140485790`) is paired as its own number and so reaches the same start test.
  let placed_with = fn(creation_type) {
    use changed <- fixture_tables.changed(table: "Creature2", id: mine, with: [
      #("CreationTypeEnum", Integer(creation_type)),
    ])
    click_placed_in_world(tables: changed)
  }
  let not_started = fn(placed: Placed, unit_type) {
    list.contains(
      placed.click_skipped,
      objective_spawn.Skipped(
        objective_id: 21_287,
        why: objective_spawn.NotStarted(creature_id: mine, unit_type:),
      ),
    )
  }
  let bind_point = placed_with(18)
  let rows = click_of(placed: bind_point, creatures: [mine])
  assert rows != [] && list.all(rows, fn(row) { row.entity_type == 19 })
    as "18 stands as unit type 19, a Transmat Terminal, which the server starts"
  assert !not_started(bind_point, 19)
    as "a started unit type is not reported as left out"
  let collidable = placed_with(20)
  let rows = click_of(placed: collidable, creatures: [mine])
  assert rows != [] && list.all(rows, fn(row) { row.entity_type == 32 })
    as "20 stands as unit type 32"
  let plain = placed_with(0)
  let rows = click_of(placed: plain, creatures: [mine])
  assert rows != [] && list.all(rows, fn(row) { row.entity_type == 0 })
    as "0 stands as unit type 0"
  let refused = placed_with(26)
  assert click_of(placed: refused, creatures: [mine]) == []
    && not_started(refused, 26)
    as "a refused creation type reaches the pairing and stands as its own number, which is not started"
}

pub fn the_start_test_the_placement_uses_is_the_one_select_applies_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let row = stored(tables:, id: 1, creature_id: filler, world_id: world)
  // Every entity type up to 40 (the client's unit types stop at 32), with the
  // kinds that give a Turret row a creature_kind row and the kinds that do not.
  int.range(from: 0, to: 41, with: Nil, run: fn(_, entity_type) {
    list.each([spawn_support.kinds(), spawn_support.turret_kinds()], fn(kinds) {
      let selection =
        spawn.select(
          kills: set.new(),
          rows: [spawn.Row(..row, entity_type:)],
          tables:,
          formulas: rating_support.formulas(),
          kinds:,
          vendor_creatures: set.new(),
          factions: creature_faction.none(),
        )
      let is_other =
        list.any(selection.coverage, fn(coverage) {
          list.any(coverage.other_types, fn(counted) {
            counted.0 == entity_type
          })
        })
      assert is_other == !spawn.starts_entity_type(entity_type:)
        as {
          "entity type "
          <> int.to_string(entity_type)
          <> ": the selection counts it as Other exactly when the start test says it does not start"
        }
    })
  })
}

pub fn a_target_whose_unit_type_the_server_does_not_start_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  // CreationTypeEnum 3, 9 and 15 are their own unit types, and the server starts none of them.
  list.each([#(3, 3), #(9, 9), #(15, 15)], fn(pair) {
    let #(creation_type, unit_type) = pair
    use changed <- fixture_tables.changed(table: "Creature2", id: mine, with: [
      #("CreationTypeEnum", Integer(creation_type)),
    ])
    let tables = character_tables.content_over(tables: changed)
    let placed =
      placed_by_the_load(
        tables:,
        stored: the_world_holds_spawns(tables:),
        factions: creature_faction.none(),
      )
    assert click_of(placed:, creatures: [mine]) == []
      as "a unit the server does not start is not placed"
    let not_started = fn(objective_id) {
      objective_spawn.Skipped(
        objective_id:,
        why: objective_spawn.NotStarted(creature_id: mine, unit_type:),
      )
    }
    assert list.contains(placed.click_skipped, not_started(21_287))
      && list.contains(placed.click_skipped, not_started(21_313))
      as "both of the mine's objectives are reported with its unit type"
    assert list.any(objective_spawn_report.report(placed:), fn(line) {
      string.contains(line, "click objective 21287")
      && string.contains(line, "Creature2 73463")
      && string.contains(line, "unit type " <> int.to_string(unit_type))
    })
      as "the report names the objective, the creature and the unit type"
  })
}

pub fn an_objective_of_another_type_places_no_click_target_test() -> Nil {
  use <- owned_test.run(60_000)
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_313,
    with: [#("type", Integer(12))],
  )
  let placed = click_placed_in_world(tables: changed)
  let rows = click_of(placed:, creatures: [mine])
  assert list.length(rows) == 1
    && list.all(rows, fn(row) { close(row.x, -70.4453) })
    as "73463 is placed at 51662 only: objective 21313 is no longer a use"
  assert list.filter(placed.click_skipped, fn(skipped) {
      skipped.objective_id == 21_313
    })
    == []
    as "an objective of another type is no pair"
  assert unread_of_the_mine(placed:) == []
    as "a link to an objective of another type is a correct drop, not an unread link"
}

pub fn two_click_objectives_on_one_creature_and_marker_place_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 21287, the mine's Exile one, now names marker 52899 as 21313 does.
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_287,
    with: [#("worldLocationsIdIndicator00", Integer(dominion_marker))],
  )
  let placed = click_placed_in_world(tables: changed)
  let assert [row] = click_of(placed:, creatures: [mine])
    as "one row of the mine, for two objectives of the same marker"
  assert stands_at(row:, x: 72.9871, y: -872.0891, z: 357.634)
}

pub fn two_creatures_at_one_marker_stand_on_its_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 21314, 73667's Dominion objective, now names marker 52899, which
  // is 73463's: two creatures stand at it.
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_314,
    with: [#("worldLocationsIdIndicator00", Integer(dominion_marker))],
  )
  let placed = click_placed_in_world(tables: changed)
  let assert [first, second] =
    click_of(placed:, creatures: [mine, mine_medium])
    |> list.filter(fn(row) { close(row.z, 357.634) })
    as "two rows at 52899, 73463 first"
  assert first.creature_id == mine && second.creature_id == mine_medium
  // The ring of half the marker's radius, 0.5: slot 0 of 2 at angle 0, slot 1 at pi.
  assert close(first.x, 72.9871 +. 0.5) as "slot 0 of 2 at angle 0"
  assert close(second.x, 72.9871 -. 0.5) as "slot 1 of 2 at angle pi"
  assert faces(row: first, to_x: 72.9871, to_z: 357.634)
    && faces(row: second, to_x: 72.9871, to_z: 357.634)
    as "each faces the centre"
  assert close(first.y, -872.0891) && close(second.y, -872.0891)
    as "the marker's height"
}

pub fn a_linked_objective_with_no_marker_places_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_313,
    with: [#("worldLocationsIdIndicator00", Integer(0))],
  )
  let placed = click_placed_in_world(tables: changed)
  let assert [row] = click_of(placed:, creatures: [mine])
    as "73463 is placed at its Exile marker only"
  assert close(row.x, -70.4453)
  assert list.filter(placed.click_skipped, fn(skipped) {
      skipped.objective_id == 21_313
    })
    == []
    as "an objective with no marker is no pair, so it is not reported"
}

/// The unread links of the mine, whichever the tables give it.
fn unread_of_the_mine(
  placed placed: Placed,
) -> List(objective_spawn.UnreadLink) {
  list.filter(placed.unread_links, fn(link) { link.creature_id == mine })
}

pub fn a_link_to_a_quest_the_client_has_no_row_of_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let no_row = 9_999_999
  // The mine's questAnim pair now names a quest the client's Quest2 lacks.
  use changed <- fixture_tables.changed(table: "Creature2", id: mine, with: [
    #("questAnimStateId", Integer(no_row)),
    #("questAnimObjectiveIndex", Integer(0)),
  ])
  let placed = click_placed_in_world(tables: changed)
  assert list.contains(
    unread_of_the_mine(placed:),
    objective_spawn.UnreadLink(
      creature_id: mine,
      quest_id: no_row,
      index: 0,
      why: objective_spawn.NoQuestRow,
    ),
  )
    as "the link to a quest with no row is reported with the creature, quest and index"
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.contains(line, "Creature2 73463")
    && string.contains(line, "Quest2 9999999")
    && string.contains(line, "no row")
  })
    as "the report names the creature and the quest"
}

pub fn a_link_to_an_index_the_quest_has_no_objective_at_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 10518 holds six objectives: index 6 is past its last, -2 is below 0
  // (-1 names the quest alone and is no link).
  list.each([6, -2], fn(index) {
    use changed <- fixture_tables.changed(table: "Creature2", id: mine, with: [
      #("questAnimStateId", Integer(10_518)),
      #("questAnimObjectiveIndex", Integer(index)),
    ])
    let placed = click_placed_in_world(tables: changed)
    assert list.contains(
      unread_of_the_mine(placed:),
      objective_spawn.UnreadLink(
        creature_id: mine,
        quest_id: 10_518,
        index:,
        why: objective_spawn.NoObjectiveAtIndex,
      ),
    )
      as "the link to an index the quest has no objective at is reported"
    assert list.any(objective_spawn_report.report(placed:), fn(line) {
      string.contains(line, "Creature2 73463")
      && string.contains(line, "Quest2 10518")
      && string.contains(line, "index " <> int.to_string(index))
    })
      as "the report names the creature, the quest and the index"
  })
}

pub fn a_link_to_a_quest_whose_objective_row_is_missing_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let no_row = 9_999_998
  // Quest 10518's last slot now names a QuestObjective row the client lacks, so the
  // quest cannot be read and the mine's link to it (index 1, by its prerequisite)
  // is unread. The server's load refuses such tables (building `Activations` names the
  // row), so the tables are edited with no requirement, and with the activations the
  // unchanged rows build, which the link reading takes: the placement reads the quest's
  // rows as they stand.
  let assert Ok(loaded) = fixture_tables.load(rows: fixture_tables.rows())
    as "the unchanged rows load"
  let activations = activate.activations(tables: loaded)
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Quest2",
      id: 10_518,
      with: [#("objective05", Integer(no_row))],
    )
    as "the quest's row is changed"
  let assert Ok(changed) =
    fixture_tables.edited(
      rows:,
      entries: server_table.entries(),
      requirements: [],
      derivations: [
        store.derivation(key: store.DerivedKey("Activations"), build: fn(_) {
          Ok(activations)
        }),
        top_zone.derivation(),
        // The marker rule reads the units the reward panes add to the checklists.
        pane_checklist.derivation(objective_ids: checklist_index.objective_ids),
      ],
    )
    as "the rows are read with no requirement"
  let placed = click_placed_in_world(tables: changed)
  assert list.contains(
    unread_of_the_mine(placed:),
    objective_spawn.UnreadLink(
      creature_id: mine,
      quest_id: 10_518,
      index: 1,
      why: objective_spawn.NoObjectiveRow(objective_id: no_row),
    ),
  )
    as "the link is reported with the objective row the quest lacks"
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.contains(line, "Creature2 73463")
    && string.contains(line, "QuestObjective 9999998")
  })
    as "the report names the creature and the missing row"
}

pub fn a_marker_with_no_worldlocation2_row_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let no_row = 9_999_999
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_313,
    with: [#("worldLocationsIdIndicator00", Integer(no_row))],
  )
  let placed = click_placed_in_world(tables: changed)
  let assert [row] = click_of(placed:, creatures: [mine])
    as "73463 is placed at its Exile marker only"
  assert close(row.x, -70.4453)
  assert list.contains(
    placed.click_skipped,
    objective_spawn.Skipped(
      objective_id: 21_313,
      why: objective_spawn.NoMarkerRow(marker_id: no_row),
    ),
  )
    as "skipped as having no marker row"
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.contains(line, "click objective 21313")
    && string.contains(line, "9999999")
  })
    as "the report names the objective and the marker"
}

pub fn a_click_marker_in_a_world_with_no_stored_spawn_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let elsewhere = [stored(tables:, id: 1, creature_id: filler, world_id: 1387)]
  let placed =
    placed_by_the_load(
      tables:,
      stored: elsewhere,
      factions: creature_faction.none(),
    )
  assert click_of(placed:, creatures: [mine, mine_medium, mine_hard]) == []
    as "no marker of the mines is in a world the server holds spawns for"
  list.each(
    [
      #(21_287, 51_662),
      #(21_340, 51_663),
      #(21_318, 51_664),
      #(21_313, 52_899),
      #(21_314, 52_900),
      #(21_315, 52_901),
    ],
    fn(pair) {
      assert list.contains(
        placed.click_skipped,
        objective_spawn.Skipped(
          objective_id: pair.0,
          why: objective_spawn.NoSpawnsInWorld(
            marker_id: pair.1,
            world_id: world,
          ),
        ),
      )
        as "each pair is skipped with the marker and its world"
    },
  )
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.contains(line, "click objective 21313")
    && string.contains(line, "World 3460")
  })
    as "the report names the objective and the marker's world"
}

pub fn click_placement_ids_are_above_every_kill_placement_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  let held = [
    stored(tables:, id: 70_880, creature_id: filler, world_id: world),
  ]
  let placed =
    placed_by_the_load(tables:, stored: held, factions: creature_faction.none())
  assert of_creatures(placed:, creatures: [boss]) != []
    as "the boss is placed by the kill path"
  assert click_of(placed:, creatures: [mine, mine_medium, mine_hard]) != []
    as "the mines are placed by the click path"
  let highest_kill = list.fold(numbers_of(placed.rows), 0, int.max)
  let clicks = numbers_of(placed.click_rows)
  assert list.all(clicks, fn(number) {
    number > highest_kill && number >= first_placed_id
  })
    as "above every kill-placed id, and at or above the first placed id"
  assert list.all(clicks, fn(number) {
    !spawn_source.is_run_only_id(SpawnId(number))
  })
  assert list.length(list.unique(clicks)) == list.length(clicks)
    as "each id is once"
}

pub fn a_refused_click_row_is_labelled_as_a_click_placement_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  let assert [kill_row, ..] = of_creatures(placed:, creatures: [boss])
    as "the boss is placed"
  let assert [click_row, ..] = click_of(placed:, creatures: [mine])
    as "the mine is placed"
  let assert [held] = the_world_holds_spawns(tables:)
  let nowhere = 9_999_999
  let kill_row = spawn.Row(..kill_row, world_id: nowhere)
  let click_row = spawn.Row(..click_row, world_id: nowhere)
  let selection =
    spawn.select(
      kills: set.new(),
      rows: [spawn.Row(..held, world_id: nowhere), kill_row, click_row],
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  let SpawnId(click_number) = click_row.id
  let labelled =
    objective_spawn_report.labelled(
      refusals: selection.refusals,
      placed: objective_spawn.Placed(
        rows: [kill_row],
        skipped: [],
        click_rows: [click_row],
        click_skipped: [],
        unread_links: [],
        stand_rows: [],
        stand_skipped: [],
        checklist_rows: [],
        checklist_skipped: [],
      ),
    )
  assert list.map(labelled, fn(refusal) { refusal.table })
    == ["spawn", "kill objective placement", "click target placement"]
    as "each placed row's refusal names its placement; a kill-placed one keeps its name"
  let assert Ok(last) = list.last(labelled)
  assert last.row
    == refusal.RowName(
      name: "Creature2 73463 placed in World 9999999 as spawn id "
      <> int.to_string(click_number),
    )
  assert list.map(labelled, fn(refusal) { refusal.rule })
    == list.map(selection.refusals, fn(refusal) { refusal.rule })
    as "the rule each broke is the selection's own"
}

pub fn the_report_counts_click_targets_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored: the_exile_mines_stored(tables:),
      factions: creature_faction.none(),
    )
  assert list.length(placed.click_rows) == 3
    as "the three Dominion mines are placed"
  let skip =
    objective_spawn.Skipped(
      objective_id: 4813,
      why: objective_spawn.NoMarkerRow(marker_id: 9_999_999),
    )
  let lines =
    objective_spawn_report.report(
      placed: objective_spawn.Placed(
        ..placed,
        rows: [],
        skipped: [],
        click_skipped: [skip],
        unread_links: [],
        stand_rows: [],
        stand_skipped: [],
        checklist_rows: [],
        checklist_skipped: [],
      ),
    )
  let from_click =
    list.drop_while(lines, fn(line) {
      !string.starts_with(line, "click objectives:")
    })
    |> list.take_while(fn(line) {
      !string.starts_with(line, "talk, use, choice and receiver stands:")
    })
  let assert [click_line, skip_line] = from_click
    as "the click line, then the skip"
  assert click_line
    == "click objectives: placed 3 creatures with no stored spawn at their marker, skipped 1 pairs and 0 links that name no objective"
  assert string.starts_with(skip_line, "click objective 4813")
    && string.contains(skip_line, "9999999")
}

/// With the world database's spawn rows and the client's real tables, what the
/// placement does for the click objectives. The expected totals are counts over
/// the same tables and rows made apart from the server's code, by a scratch
/// Python script that reads the Creature2, Prerequisite, Quest2, QuestObjective and
/// WorldLocation2 rows (`table_rows` dumps) and `spawn.tsv`: it follows each
/// creature's questAnim and prerequisite links (type 43 conditions of comparison
/// 1, nested through type 11) to an objective of type 5 or 32, or of type 12 with data
/// 0 (a use that names no creature), serves
/// each stored row of the creature to the marker it stands nearest in its own
/// world, and places the creature at each marker no row serves, in a world holding
/// a stored row, as the unit type its CreationTypeEnum pairs with:
/// - 846 pairs of an objective and a linked creature, over 752 creatures;
/// - 362 rows placed, by world 22: 127, 51: 114, 426: 6, 990: 2, 1061: 106, 1271: 1
///   (Silverblade, Creature2 56800), 1387: 3 and 3460: 3, and by unit type 0: 111, 8: 145,
///   10: 77, 11: 4, 14: 2 and 32: 23: the 347
///   of the click objectives (among them Creature2 29398 and 29400 in world 22, which link
///   quest 6440's objectives 9915 and 9916, type 12 with data 0) and the 15 of the collect objectives that a creature row links
///   (quest objectives of type 4 whose item has an Item2 row, placed by the same rule: 14 in
///   world 22 and 1 in 426; the one linked objective of World 1061 has a stored row);
/// - 3 unplaced pairs of a unit type the server does not start;
/// - 5 distinct (objective, marker) pairs whose marker the client has no
///   WorldLocation2 row of;
/// - 176 distinct (objective, marker) pairs whose marker lies in a world holding no
///   stored row (163 of the click objectives and 13 of the collect objectives; the script
///   counts 238 of the click ones per linked creature, and the server reports each pair once;
///   two of them are objectives 21133 and 21137, type 12 with data 0, at marker 51149 of
///   World 3335, both linked by Creature2 72373);
/// - of the 3296 links the script follows from every Creature2 (questAnim pair or
///   prerequisite), 392 name no objective, the very (creature, quest, index) triples
///   the server reports: 80 to a quest the client has no Quest2 row of, 312 to an
///   index whose objective slot of the quest is empty, and none to a slot whose
///   QuestObjective row is missing;
/// - of the units (unit type 0) placed, 42 in world 22, 27 in world 51, 3 in world
///   426 and 39 in world 1061, of which Creature2 13133 (factionId 0, Neutral to
///   both player factions) in world 22 starts like the others, so all 111 start. Both
///   stored-row sources, the world database's and the play database's, give the same
///   counts.
pub fn every_click_objective_with_a_marker_starts_or_has_a_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let stored = content_support.stored_spawns(database:)
  let tables = client_tables.with_content_tables()
  let factions = spawn_support.the_boss_is_given_233(tables:)
  let placed = placed_by_the_load(tables:, stored:, factions:)
  assert list.length(placed.click_rows) == 362
    as "the rows placed, by the count over the tables"
  let placed_in = fn(world_id) {
    list.count(placed.click_rows, fn(row: Row) { row.world_id == world_id })
  }
  assert list.map([22, 51, 426, 990, 1061, 1271, 1387, 3460], placed_in)
    == [127, 114, 6, 2, 106, 1, 3, 3]
    as "the rows placed in each world"
  let placed_as = fn(entity_type) {
    list.count(placed.click_rows, fn(row: Row) {
      row.entity_type == entity_type
    })
  }
  assert list.map([0, 8, 10, 11, 14, 32], placed_as) == [111, 145, 77, 4, 2, 23]
    as "the rows placed as each unit type"
  let worlds = spawn_support.creature_worlds(rows: stored)
  assert list.all(placed.click_rows, fn(row: Row) {
    set.contains(worlds, row.world_id)
  })
    as "no row is placed in a world the server holds no spawns for"
  let skipped_as = fn(reason) {
    list.count(placed.click_skipped, fn(skipped) {
      reason_of(skipped.why) == reason
    })
  }
  assert skipped_as("NotStarted") == 3
    as "the pairs whose unit type the server does not start"
  assert skipped_as("NoMarkerRow") == 5
    as "the markers the client has no row of"
  assert skipped_as("NoSpawnsInWorld") == 176
    as "the (objective, marker) pairs in a world with no stored spawn"
  let unread_as = fn(why) {
    list.count(placed.unread_links, fn(link) { link.why == why })
  }
  assert unread_as(objective_spawn.NoQuestRow) == 80
    as "the links to a quest the client has no row of"
  assert unread_as(objective_spawn.NoObjectiveAtIndex) == 312
    as "the links to an index past the quest's last objective"
  assert list.length(placed.unread_links) == 392
    as "no link names an objective whose QuestObjective row is missing"
  // Creature2 12919 is served at all three of objective 4813's markers by stored
  // rows, so none of them is placed.
  assert click_of(placed:, creatures: [12_919]) == []
    as "a creature with stored rows near each marker places none"
  // The load's checks refuse none of the placed rows, which would stop the start,
  // and leave none out.
  let selection =
    spawn.select(
      kills: set.new(),
      rows: placed.click_rows,
      tables:,
      formulas: rating_support.formulas(),
      kinds: spawn_support.turret_kinds(),
      vendor_creatures: set.new(),
      factions:,
    )
  assert selection.refusals == []
    as "a placed row that the checks refuse would stop the server's start"
  // Creature2 13133 (Protostar X-97 Gravity Defiance System, factionId 0 in the
  // client's table, no chosen faction) is Neutral to both player factions
  // (`0x14045a950.faction_zero`), so it starts with the rest.
  assert list.all(selection.coverage, fn(coverage) {
    list.all(coverage.left_out, fn(pair) { pair.1 == 0 })
  })
    as "no placed creature is left out, whatever the reason"
  let started_in = fn(world_id) {
    let assert Ok(coverage) =
      list.find(selection.coverage, fn(coverage) {
        coverage.world_id == world_id
      })
      as "the world has a coverage"
    coverage.started
  }
  assert list.map([22, 51, 426, 1061], started_in) == [42, 27, 3, 39]
    as "the creatures that start from the rows placed, by world"
  let assert Ok(world_22) = dict.get(selection.worlds, 22)
    as "world 22 has spawns"
  assert list.any(dict.values(world_22.by_id), fn(standing) {
    standing.creature_id == Creature2Id(13_133)
  })
    as "Creature2 13133 starts in world 22"
  assert list.all(selection.coverage, fn(coverage) {
    coverage.objects_dead == 0
  })
    as "no placed static object is created dead"
  let sent =
    list.fold(selection.coverage, 0, fn(total, coverage) {
      total
      + coverage.started
      + list.fold(coverage.objects_sent, 0, fn(count, pair) { count + pair.1 })
      + list.fold(coverage.other_types, 0, fn(count, pair) { count + pair.1 })
    })
  assert sent == 362 as "every placed row starts or is sent"
  let ids = numbers_of(list.append(placed.rows, placed.click_rows))
  assert list.length(list.unique(ids)) == list.length(ids)
    && list.all(ids, fn(number) { number >= first_placed_id })
    as "each placed id is once and is a placed one: the collect rows add no id twice"
}

/// What the kill table's rows make the placement do: the rows stored, the objectives in the
/// table, and how many rows of the creature are placed.
type KillTarget {
  KillTarget(
    why: String,
    stored: List(#(Int, Int)),
    kills: List(Int),
    creature: Int,
    placed: Int,
  )
}

pub fn the_kill_targets_stand_in_the_marker_circle_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest 5895's objective 8866 and quest 5896's 8867 are type 5, count 1, on TargetGroup
  // 5256 (Creature2 26037) at marker 19529 in World 51 (`table_rows -- QuestObjective 8866
  // 8867`, `-- TargetGroup 5256`, `-- WorldLocation2 19529`).
  let scientist = 26_037
  let base =
    KillTarget(
      why: "a kill-table row whose creature has no stored spawn gets one at its marker",
      stored: [#(filler, 51)],
      kills: [8866],
      creature: scientist,
      placed: 1,
    )
  let cases = [
    base,
    KillTarget(
      ..base,
      why: "a creature with a stored spawn in the marker's world is left to it",
      stored: [#(filler, 51), #(scientist, 51)],
      placed: 0,
    ),
    KillTarget(
      ..base,
      why: "a type 5 row not in the kill table places nothing",
      kills: [],
      placed: 0,
    ),
    KillTarget(
      ..base,
      why: "two objectives of the same pane and marker place the creature once",
      kills: [8866, 8867],
      placed: 1,
    ),
    KillTarget(
      ..base,
      why: "a marker in a world with no stored spawn places nothing",
      stored: [#(filler, 22)],
      placed: 0,
    ),
  ]
  list.each(cases, fn(row) {
    let placed =
      placed_with_kills(
        tables:,
        stored: list.index_map(row.stored, fn(pair, index) {
          stored(tables:, id: index + 1, creature_id: pair.0, world_id: pair.1)
        }),
        factions: creature_faction.none(),
        kills: set.from_list(row.kills),
      )
    assert list.length(of_creatures(placed:, creatures: [row.creature]))
      == row.placed
      as row.why
  })
  let placed =
    placed_with_kills(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 22)],
      factions: creature_faction.none(),
      kills: set.from_list([8866]),
    )
  assert list.contains(
    placed.skipped,
    objective_spawn.Skipped(
      objective_id: 8866,
      why: objective_spawn.NoSpawnsInWorld(marker_id: 19_529, world_id: 51),
    ),
  )
    as "the report names the objective, the marker and the world that holds no spawn"
  // Objective 8281 is type 5, count 25, on TargetGroup 2539 (Creature2 24039, 24040, 24041,
  // 24042 and 54033, in that order) at marker 18235: radius 100 at (4252.03125, -943.09375,
  // 313.00586) in World 51, zone 1252.
  let placed =
    placed_with_kills(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 51)],
      factions: creature_faction.none(),
      kills: set.from_list([8281]),
    )
  let creatures = [24_039, 24_040, 24_041, 24_042, 54_033]
  let rows = of_creatures(placed:, creatures:)
  assert list.length(rows) == 25 as "as many as the objective counts"
  assert list.map(rows, fn(row) { row.creature_id })
    == list.flatten(list.repeat(creatures, 5))
    as "the pane's creatures take the places in its order, cycling"
  list.each(rows, fn(row) {
    let dx = row.x -. 4252.03125
    let dz = row.z -. 313.005859375
    let assert Ok(across) = float.square_root(dx *. dx +. dz *. dz)
      as "a sum of squares has a root"
    assert close(across, 50.0)
      as "each stands on the circle of half the marker's radius"
    assert row.world_id == 51 && row.area_id == 1252
      as "the marker's world and zone"
  })
}

/// What the click table's rows make the placement do: the rows stored (creature, world), the
/// objectives in the click table, and how many click rows of the creature are placed.
type ClickTarget {
  ClickTarget(
    why: String,
    stored: List(#(Int, Int)),
    clicks: List(Int),
    creature: Int,
    placed: Int,
  )
}

pub fn the_click_targets_stand_at_the_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest 6591's objective 16170 is type 5, count 1, on TargetGroup 6299 (Creature2 51440) at
  // marker 40836 in World 22; quest 5918's 9002 is on TargetGroup 7874 (Creature2 26436) at
  // marker 19699 in World 22 (`table_rows -- QuestObjective 16170 9002`, `-- TargetGroup 6299
  // 7874`, `-- WorldLocation2 40836 19699`). Objective 10256 of quest 6591 is a type 2 kill of
  // Creature2 51440 on the same pane and marker, so one kill row serves both objectives of the
  // quest and no click row stands. Creature2 26436's own link names quest 5918's
  // objective 8903, a type 12 objective, which names no click target. Objective 6159's pane
  // lists Creature2 16595, which has no activate spell, at marker 12358 in World 51.
  let pyrius = 51_440
  let base =
    ClickTarget(
      why: "a click-table row whose creature has no stored spawn gets one at its marker",
      stored: [#(filler, 22)],
      clicks: [9002],
      creature: 26_436,
      placed: 1,
    )
  let cases = [
    base,
    ClickTarget(
      ..base,
      why: "a stored row of the creature in the marker's world serves it",
      stored: [#(filler, 22), #(26_436, 22)],
      placed: 0,
    ),
    ClickTarget(
      ..base,
      why: "a stored row of the creature in another world serves no marker",
      stored: [#(filler, 22), #(26_436, 51)],
      placed: 1,
    ),
    ClickTarget(
      ..base,
      why: "a type 5 row not in the click table places nothing",
      clicks: [],
      placed: 0,
    ),
    ClickTarget(
      ..base,
      why: "a type 5 row of a quest whose type 2 row names the creature at the marker stands no click row",
      clicks: [16_170],
      creature: pyrius,
      placed: 0,
    ),
    ClickTarget(
      ..base,
      why: "a type 2 and a type 5 row of one pane and marker place the creature once, as the kill row",
      clicks: [16_170, 10_256],
      creature: pyrius,
      placed: 0,
    ),
    ClickTarget(
      ..base,
      why: "a marker in a world with no stored spawn places nothing",
      stored: [#(filler, 51)],
      placed: 0,
    ),
    ClickTarget(
      ..base,
      why: "quest 5918's creature is placed once at the marker of 9002, and its link to the type 12 objective 8903 places none",
    ),
    ClickTarget(
      why: "a pane creature the client offers no click on is not placed",
      stored: [#(filler, 51)],
      clicks: [6159],
      creature: 16_595,
      placed: 0,
    ),
  ]
  list.each(cases, fn(row) {
    let placed =
      placed_with_tables(
        tables:,
        stored: list.index_map(row.stored, fn(pair, index) {
          stored(tables:, id: index + 1, creature_id: pair.0, world_id: pair.1)
        }),
        factions: creature_faction.none(),
        kills: set.new(),
        clicks: set.from_list(row.clicks),
      )
    assert list.length(click_of(placed:, creatures: [row.creature]))
      == row.placed
      as row.why
  })
  let placed =
    placed_with_tables(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 22)],
      factions: creature_faction.none(),
      kills: set.new(),
      clicks: set.from_list([16_170]),
    )
  let assert [kill] = of_creatures(placed:, creatures: [pyrius])
    as "objective 10256's kill row of the creature stands once"
  assert click_of(placed:, creatures: [pyrius]) == []
    as "the click objective 16170 of the same quest and marker is served by it"
  let pyrius_marker = the_marker_of(tables:, marker_id: 40_836)
  assert stands_at(
    row: kill,
    x: pyrius_marker.position0,
    y: pyrius_marker.position1,
    z: pyrius_marker.position2,
  )
    as "the one unit stands at the marker's centre"
  assert kill.world_id == 22 && kill.area_id == pyrius_marker.world_zone_id
    as "the marker's world and zone"
  // Quest 5918's creature 26436 has no kill objective at its marker 19699, so its
  // click row is the marker's only one and stands at the marker's centre.
  let placed =
    placed_with_tables(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 22)],
      factions: creature_faction.none(),
      kills: set.new(),
      clicks: set.from_list([9002]),
    )
  let assert [alone] = click_of(placed:, creatures: [26_436])
    as "one row of the creature"
  let marker = the_marker_of(tables:, marker_id: 19_699)
  assert stands_at(
    row: alone,
    x: marker.position0,
    y: marker.position1,
    z: marker.position2,
  )
    as "the creature stands at the marker's centre"
  assert alone.world_id == 22 && alone.area_id == marker.world_zone_id
    as "the marker's world and zone"
  let skipped =
    placed_with_tables(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: 51)],
      factions: creature_faction.none(),
      kills: set.new(),
      clicks: set.from_list([16_170]),
    )
  assert list.contains(
    skipped.click_skipped,
    objective_spawn.Skipped(
      objective_id: 16_170,
      why: objective_spawn.NoSpawnsInWorld(marker_id: 40_836, world_id: 22),
    ),
  )
    as "the report names the objective, the marker and the world that holds no spawn"
}

/// The rows placed for the talk, use, choice and receiver stands of the creature.
fn stood(placed placed: Placed, creature creature: Int) -> List(Row) {
  list.filter(placed.stand_rows, fn(row: Row) { row.creature_id == creature })
}

/// The Exile twins of the Dominion's talk, use, choice and receiver creatures, which the
/// world database stores in World 3460: Dorian 73491, the turn-in 74812, the talk 73604, the
/// terminals 73606 and 73605, and the projector 73419.
const exile_twins = [73_491, 74_812, 73_604, 73_606, 73_605, 73_419]

/// The placement the load makes over the content tables with the world's one stored row and
/// the Exile twins' rows, as the world database holds them.
fn placed_in_the_world(tables tables: store.Tables) -> Placed {
  placed_by_the_load(
    tables:,
    stored: stored_twins(tables:),
    factions: creature_faction.none(),
  )
}

/// The world's one stored row, then a row of each Exile twin.
fn stored_twins(tables tables: store.Tables) -> List(Row) {
  list.index_map([filler, ..exile_twins], fn(creature_id, index) {
    stored(tables:, id: index + 1, creature_id:, world_id: world)
  })
}

pub fn a_talked_to_creature_with_no_stored_spawn_stands_at_its_objectives_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // QuestObjective 21347 is type 3 of Creature2 74778 at WorldLocation2 52750
  // (`table_rows -- WorldLocation2 52750`): world 3460, zone 5999, (-3638.4099,
  // -437.85535, -4357.4731), facing (0, 0.796526, 0, 0.604604). Its Exile twin, 73604,
  // is the stored row 29390 on 51694 (objective 21326, type 3), 0.00 from its marker.
  let assert [row] = stood(placed:, creature: juro)
    as "the Chancellor stands once, at the marker of the talk"
  assert row.world_id == world && row.area_id == 5999
    as "the marker's world and zone"
  assert stands_at(row, x: -3638.4099, y: -437.85535, z: -4357.4731)
    as "the marker's position"
  assert close(row.rotation_x, 2.0 *. maths.atan2(0.796526, 0.604604))
    as "the yaw of the marker's quaternion"
  assert row.entity_type == 10
    as "CreationTypeEnum 10 stands as unit type 10 (`0x140479560`)"
}

pub fn a_used_creature_with_no_stored_spawn_stands_at_its_objectives_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // QuestObjective 21358 is type 12 of Creature2 74861 at WorldLocation2 52904: world
  // 3460, zone 5967, (142.515, -849.47937, 544.768), facing (0, -0.235868, 0,
  // 0.971785). Its Exile twin, Dorian 73491, is the stored row 29180 on 51733 (objective
  // 21341, type 12), 0.00 from its marker.
  let by_zone = fn(zone) {
    list.filter(stood(placed:, creature: artemis), fn(row) {
      row.area_id == zone
    })
  }
  let assert [row] = by_zone(5967)
    as "Artemis Zin stands once in the zone of the use objective's marker"
  assert row.world_id == world
  assert stands_at(row, x: 142.515, y: -849.47937, z: 544.768)
    as "the marker's position"
  assert close(row.rotation_x, 2.0 *. maths.atan2(-0.235868, 0.971785))
    as "the yaw of the marker's quaternion"
}

pub fn a_receiver_with_no_stored_spawn_stands_at_the_quests_receiver_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // Quest2 10541's WorldLocation2IdReceiver is 51743: world 3460, zone 5968,
  // (611.06653, -399.62097, 283.1857), facing (0, 0.996149, 0, 0.087679); Creature2
  // 74861 receives it (questIdReceive). Its Exile twin, Dorian 73491, is the stored row
  // 29181 on 51743, the receiver of 10540, 0.00 from the row.
  let assert [row] =
    list.filter(stood(placed:, creature: artemis), fn(row) {
      row.area_id == 5968
    })
    as "Artemis Zin stands once at the receiver row"
  assert row.world_id == world
  assert stands_at(row, x: 611.06653, y: -399.62097, z: 283.1857)
    as "the receiver row's position"
  assert close(row.rotation_x, 2.0 *. maths.atan2(0.996149, 0.087679))
    as "the yaw of the row's quaternion"
}

pub fn a_receiver_row_of_two_creatures_stands_the_one_that_receives_fewest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // Quest2 10523's receiver row is 52906 (world 3460, zone 5999, (-3669.1819,
  // -437.97604, -4352.7271)); Creature2 74861 and 74863 both receive it, and 74861
  // receives 3 quests where 74863 receives 1. The Exile twin 10520 names 73491 (3
  // quests) and 74812 (1), and only 74812 stands at its row 51693 (stored row 29395).
  // The client has no rule for which stands: the fewest is the server's marked guess.
  let at_the_row = fn(creature) {
    list.filter(stood(placed:, creature:), fn(row) { row.area_id == 5999 })
  }
  let assert [row] = at_the_row(artemis_docking)
    as "74863 stands once at the docking bay"
  assert stands_at(row, x: -3669.1819, y: -437.97604, z: -4352.7271)
    as "the receiver row's position"
  assert at_the_row(artemis) == [] as "74861 does not stand there too"
  let received = fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    list.count(creature_quest.received_quest_ids(creature), fn(quest) {
      quest != 0
    })
  }
  assert received(artemis_docking) == 1 && received(artemis) == 3
    as "Creature2 questIdReceive: the one that stands receives the fewest"
}

pub fn a_terminal_stands_at_its_own_choice_objectives_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // QuestObjective 21349 (type 23, "via Levian Bay") has its marker 52748, 21350 ("via
  // Crimson Isle") 52747, and the travel objective 21348 has 52749; all three name one
  // TargetGroup (14387) that holds both terminals, so `departures.choice_terminal` ties
  // each choice to its terminal. The Exile terminals 73606 and 73605 are stored rows
  // 29389 and 29388, 0.58 and 0.57 from their choice markers 51696 and 51695.
  assert departures.choice_terminal(objective_id: 21_349)
    == option.Some(Creature2Id(levian_bay_terminal))
  assert departures.choice_terminal(objective_id: 21_350)
    == option.Some(Creature2Id(crimson_isle_terminal))
  let assert [levian] = stood(placed:, creature: levian_bay_terminal)
    as "the Levian Bay terminal stands once"
  assert stands_at(levian, x: -3570.5374, y: -436.93027, z: -4316.3125)
    as "at marker 52748, its own choice marker"
  let assert [crimson] = stood(placed:, creature: crimson_isle_terminal)
    as "the Crimson Isle terminal stands once"
  assert stands_at(crimson, x: -3567.1978, y: -436.93021, z: -4312.8251)
    as "at marker 52747, its own choice marker"
  assert levian.entity_type == 32 && crimson.entity_type == 32
    as "CreationTypeEnum 20 stands as unit type 32"
  assert !list.any(placed.stand_rows, fn(row: Row) {
    stands_at(row, x: -3569.4639, y: -438.10004, z: -4314.1753)
  })
    as "nothing stands at the travel marker 52749"
}

pub fn a_creature_a_stored_row_serves_in_the_world_is_not_placed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  // The Exile twins stand in the world database (their rows are `stored_twins`).
  assert stood(placed:, creature: juro) != []
    as "the Dominion's creatures, which no stored row serves, are placed"
  assert list.all(exile_twins, fn(creature_id) {
    stood(placed:, creature: creature_id) == []
  })
    as "a stored row of the creature in the marker's world serves it"
  let unplaced =
    placed_by_the_load(
      tables:,
      stored: the_world_holds_spawns(tables:),
      factions: creature_faction.none(),
    )
  assert list.any(exile_twins, fn(creature_id) {
    stood(placed: unplaced, creature: creature_id) != []
  })
    as "the same creatures are placed when no stored row serves them"
}

pub fn the_new_stands_leave_every_placed_id_where_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in_the_world(tables:)
  let stands = numbers_of(placed.stand_rows)
  assert stands != [] as "the stands are placed"
  let before = list.append(placed.rows, placed.click_rows) |> numbers_of
  assert list.all(stands, fn(number) {
    number >= first_placed_id
    && list.all(before, fn(earlier) { number > earlier })
  })
    as "each stand's id is above every kill and click id, whose ranks are the client's tables'"
  assert list.length(list.unique(stands)) == list.length(stands)
    as "each id is once"
  assert list.all(stands, fn(number) {
    !spawn_source.is_run_only_id(SpawnId(number)) && number <= int4_largest
  })
    as "a stand's id fits the spawn table's 32-bit id"
  // The kill rows of the turret keep the ids the ranks gave them (the rank of its two
  // markers 52902 and 52903 is the client's tables' alone).
  let ids = numbers_of(of_creatures(placed:, creatures: [turret]))
  let without_stored =
    placed_by_the_load(
      tables:,
      stored: [stored(tables:, id: 1, creature_id: filler, world_id: world)],
      factions: creature_faction.none(),
    )
  assert numbers_of(of_creatures(placed: without_stored, creatures: [turret]))
    == ids
}

// A receiver outside the training world stands at the circle Quest2 names as the quest's
// receiver (WorldLocation2IdReceiver) in every world the server holds stored spawns for. Evidence,
// read from the fixture's tables (`table_rows -- Quest2 <id>`, `-- WorldLocation2 <id>`,
// `-- Creature2 <id>`): the quests, circles and creatures named in each test.

/// The rows placed as stands of the creature in the world.
fn stood_in(
  placed placed: Placed,
  creature creature: Int,
  world_id world_id: Int,
) -> List(Row) {
  list.filter(stood(placed:, creature:), fn(row: Row) {
    row.world_id == world_id
  })
}

/// Whether the row is in the circle's world and within the circle's radius of its centre, in
/// (x, z): a lone unit stands at the centre, units that share a circle on the ring of half its
/// radius.
fn inside(row row: Row, circle circle: world_location2.WorldLocation2) -> Bool {
  let dx = row.x -. circle.position0
  let dz = row.z -. circle.position2
  row.world_id == circle.world_id
  && dx *. dx +. dz *. dz <=. circle.radius *. circle.radius +. 0.000001
}

/// How many quests the creature receives: the distinct ids in Creature2 `questIdReceive00` to 24.
fn received_by(tables tables: store.Tables, creature creature: Int) -> Int {
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the fixture holds the creature"
  list.length(creature_quest.distinct_received_quest_ids(row))
}

/// Whether a talk (3), use (12) or choice (23) objective names the creature: its data, or the
/// creatures its group lists.
fn named_by_a_step(
  tables tables: store.Tables,
  creature creature: Int,
) -> Bool {
  list.any(quest_objective.all(tables), fn(objective) {
    case objective.type_ {
      3 | 12 -> objective.data == creature
      23 ->
        case objective_kind.used_group(objective_kind.of_row(objective)) {
          Ok(group) ->
            list.contains(
              target_group.listed_creatures(tables:, group: group.value),
              creature,
            )
          Error(Nil) -> False
        }
      _ -> False
    }
  })
}

/// The key a stand has whatever else is stored: its world, creature and place.
fn stand_key(row row: Row) -> #(Int, Int, Float, Float) {
  #(row.world_id, row.creature_id, row.x, row.z)
}

pub fn a_receiver_whose_circle_world_holds_stored_spawns_stands_there_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest2 4961's WorldLocation2IdReceiver is 13029: world 51, zone 1121, (5211.09961,
  // -884.20428, -2336.36914), radius 1, facing (0, 0, 0, 1). Creature2 17946 is the one creature
  // whose questIdReceive holds 4961, and 4961 is the only one of its three quest ids that
  // Quest2 has a row of. QuestObjective 4470 is type 12 of Creature2 11070 at WorldLocation2
  // 12155 in world 426: a use objective, whose creature stands there too.
  let placed = collect.placed_in(tables:, worlds: [world, 426, 51])
  let circle = the_marker_of(tables:, marker_id: 13_029)
  let assert [row] = stood_in(placed:, creature: 17_946, world_id: 51)
    as "the receiver stands once in world 51, where the circle is"
  assert stands_at(
    row,
    x: circle.position0,
    y: circle.position1,
    z: circle.position2,
  )
    as "at the circle's centre"
  assert row.area_id == 1121 as "in the circle's zone"
  assert close(
    row.rotation_x,
    2.0 *. maths.atan2(circle.facing1, circle.facing3),
  )
    as "facing as the circle's quaternion"
  assert list.length(stood_in(placed:, creature: 11_070, world_id: 426)) == 4
    as "the use objective's creature stands in world 426, at its four circles"
  assert list.all(placed.stand_rows, fn(row: Row) {
    row.world_id == world
    || received_by(tables:, creature: row.creature_id) > 0
    || named_by_a_step(tables:, creature: row.creature_id)
  })
    as "every stand outside World 3460 is a creature that receives a quest or a talk, use or choice step names"
}

pub fn a_receiver_whose_circle_world_holds_no_stored_spawn_is_reported_not_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest2 4961's circle 13029 is in world 51. With only World 3460 stored, the server holds
  // no spawn of world 51, so the creature has nowhere to be placed in it.
  let skip =
    objective_spawn.Skipped(
      objective_id: 4961,
      why: objective_spawn.NoSpawnsInWorld(marker_id: 13_029, world_id: 51),
    )
  let without = collect.placed_in(tables:, worlds: [world])
  assert stood(placed: without, creature: 17_946) == []
    as "no stand in a world the server holds no stored spawn of"
  assert list.contains(without.stand_skipped, skip)
    as "the report names the quest, the circle and the world"
  let held = collect.placed_in(tables:, worlds: [world, 51])
  assert !list.contains(held.stand_skipped, skip)
    as "the same quest is not reported when its world is held"
  assert list.length(stood_in(placed: held, creature: 17_946, world_id: 51))
    == 1
    as "and it stands"
}

/// The plot's exit pad is a stored row of the Skyplot's world, and every plot is a map of that
/// world. The client's markers there belong to housing quests and to the buildings of a plot
/// (WorldLocation2 26746 is QuestObjective 13100's, ten Creature2 34356, "Housing - Algoroc"), so
/// a placement by them would stand the same creatures on every player's plot.
pub fn no_objectives_creature_stands_on_a_plot_though_the_exit_pad_is_stored_there_test() -> Nil {
  use <- owned_test.run(60_000)
  // The kill marker 51744 of World 3460, the receiver circle 13029 of World 51 and the use circle
  // 12155 of World 426 (QuestObjective 4470, Creature2 11070), moved.
  let placed_beside_a_row_of = fn(world_id) {
    let to = [#("worldId", Integer(world_id))]
    use changed <- fixture_tables.changes(edits: [
      #("WorldLocation2", 51_744, to),
      #("WorldLocation2", 13_029, to),
      #("WorldLocation2", 12_155, to),
    ])
    collect.placed_in(
      tables: character_tables.content_over(tables: changed),
      worlds: [world, world_id],
    )
  }
  let in_world = fn(placed, world_id) {
    list.filter(objective_spawn.rows_of(placed), fn(row: Row) {
      row.world_id == world_id
    })
    |> list.map(fn(row) { row.creature_id })
  }
  let off_plots = placed_beside_a_row_of(51)
  let elsewhere = in_world(off_plots, 51)
  assert list.all([boss, 17_946, 11_070], list.contains(elsewhere, _))
    as "in another world with a stored row the target, the receiver and the used creature stand"
  let plot_world = start_place.skyplot_world
  let plot = placed_beside_a_row_of(plot_world)
  assert in_world(plot, plot_world) == [] as "on a plot none of them stands"
  // A saved quest names the objects it has counted by these ids.
  let ids_in_the_training_world = fn(placed) {
    list.filter(objective_spawn.rows_of(placed), fn(row: Row) {
      row.world_id == world
    })
    |> list.map(fn(row) { #(number_of(row), row.creature_id) })
  }
  let ids = ids_in_the_training_world(plot)
  assert ids != [] && ids == ids_in_the_training_world(off_plots)
    as "the markers on a plot keep their ranks, so the creatures of another world keep their ids"
  assert list.contains(
    plot.skipped,
    objective_spawn.Skipped(
      objective_id: 21_296,
      why: objective_spawn.NoSpawnsInWorld(
        marker_id: 51_744,
        world_id: plot_world,
      ),
    ),
  )
    as "the target is reported as not placed"
  assert list.contains(
    plot.stand_skipped,
    objective_spawn.Skipped(
      objective_id: 4961,
      why: objective_spawn.NoSpawnsInWorld(
        marker_id: 13_029,
        world_id: plot_world,
      ),
    ),
  )
    as "and so is the receiver"
}

pub fn a_receiver_with_a_stored_row_of_any_type_in_the_circles_world_stands_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 26071 is the one creature that receives Quest2 5860, 5959, 5960 and 6789, whose
  // circles are in world 1387. A stored row of it in the world serves all four whatever its
  // unit type or place: the placed stand repeats nothing a stored row holds.
  let in_1387 = fn(planted: List(Row)) {
    placed_by_the_load(
      tables:,
      stored: [
        stored(tables:, id: 1, creature_id: filler, world_id: 1387),
        ..planted
      ],
      factions: creature_faction.none(),
    )
  }
  let control = in_1387([])
  assert stood_in(placed: control, creature: 26_071, world_id: 1387) != []
    as "with no stored row of the creature it stands"
  list.each([10, 32], fn(entity_type) {
    let row =
      spawn.Row(
        ..stored(tables:, id: 2, creature_id: 26_071, world_id: 1387),
        entity_type:,
      )
    assert stood(placed: in_1387([row]), creature: 26_071) == []
      as {
        "a stored row of unit type "
        <> int.to_string(entity_type)
        <> " serves it"
      }
  })
  let elsewhere = stored(tables:, id: 2, creature_id: 26_071, world_id: 22)
  assert stood_in(
      placed: in_1387([elsewhere]),
      creature: 26_071,
      world_id: 1387,
    )
    != []
    as "a stored row in another world serves nothing in world 1387"
  // Quest2 5861 (circle 19615) is received by 26072, 26199, 26200 and 30240, and the one that
  // receives the fewest stands (26072): a stored row of any of the four holds it.
  let by_another = stored(tables:, id: 2, creature_id: 26_199, world_id: 1387)
  assert stood_in(placed: control, creature: 26_072, world_id: 1387) != []
    as "26072 stands at 19615 when no row serves the quest"
  assert stood(placed: in_1387([by_another]), creature: 26_072) == []
    as "a stored row of another creature that receives the quest serves it"
}

pub fn a_receiver_stand_that_a_written_row_serves_is_not_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 26071 receives Quest2 5860, 5959, 5960 and 6789, whose circles are in world 1387
  // (see the test of a stored row of any type above). It also gives a quest of the planted scene
  // of the retail giver import, which stands it in world 1387 at its retail page's place; the row
  // the import's rule makes is stored as the load reads a `retail_record` row, and serves the
  // receiver's quests as any stored row of the creature does.
  let scene = giver_support.inputs()
  let inputs =
    retail_giver_spawn.Inputs(
      ..scene,
      names: dict.insert(scene.names, 26_071, "Hollow Warden "),
      quests: [
        retail_giver_spawn.Quest(..giver_support.quest(), creatures: [26_071]),
      ],
      stored: [
        giver_support.stored_row(1, giver_support.anchor, 1387, 100.0, 100.0),
      ],
      map_worlds: giver_support.joined(maps: [#("alderwood", [1387])]),
      grounds: dict.from_list([#(1387, giver_support.ground())]),
    )
  let assert [stand] = retail_giver_spawn.plan(inputs:).stands
    as "the giver stands in world 1387"
  assert stand.row.creature_id == 26_071 && stand.row.world_id == 1387
    as "the row is the receiver's, in the circles' world"
  let written = spawn.Row(..stand.row, id: SpawnId(2))
  let in_1387 = fn(planted: List(Row)) {
    placed_by_the_load(
      tables:,
      stored: [
        stored(tables:, id: 1, creature_id: filler, world_id: 1387),
        ..planted
      ],
      factions: creature_faction.none(),
    )
  }
  assert stood_in(placed: in_1387([]), creature: 26_071, world_id: 1387) != []
    as "with no stored row of the creature it stands at its circles"
  assert stood(placed: in_1387([written]), creature: 26_071) == []
    as "a written row of the creature in the world serves all four quests: no receiver stand is placed"
}

pub fn a_quest_of_several_receivers_stands_the_one_that_receives_fewest_in_every_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    collect.placed_in(tables:, worlds: [world, 22, 51, 426, 990, 1387])
  // #(quest, circle, the creature that stands, the others that receive it). Each receives its
  // quests by Creature2 questIdReceive; the fewest quests stands, the lowest id on a tie:
  // - 10502 (world 22): 73057 and 74958 to 74961 each receive 6, so 73057.
  // - 5861 and 8826 (world 1387, circle 19615): 26072 (2), 26199 (6), 26200 (6), 30240 (4)
  //   and, for 8826, 50949 (2), so 26072 stands for 5861 and 50949 for 8826.
  // - 3487 (world 426): 12959 (7) and 16622 (16).
  // - 7540 (world 990): 36247 and 72021 each receive 2.
  // - 4294 (world 51): 17364 and 34936 each receive 1.
  let cases = [
    #(10_502, 51_457, 73_057, [74_958, 74_959, 74_960, 74_961]),
    #(5861, 19_615, 26_072, [26_199, 26_200, 30_240]),
    #(8826, 19_615, 50_949, [26_199, 26_200, 30_240]),
    #(3487, 29_526, 12_959, [16_622]),
    #(7540, 40_355, 36_247, [72_021]),
    #(4294, 12_817, 17_364, [34_936]),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, circle_id, chosen, others) = entry
    let circle = the_marker_of(tables:, marker_id: circle_id)
    let at_the_circle = fn(creature) {
      list.filter(
        stood_in(placed:, creature:, world_id: circle.world_id),
        fn(row) { inside(row:, circle:) },
      )
    }
    let why = "quest " <> int.to_string(quest_id)
    assert list.length(at_the_circle(chosen)) == 1
      as { why <> ": the creature that receives the fewest stands once" }
    list.each(others, fn(other) {
      assert at_the_circle(other) == []
        as { why <> ": creature " <> int.to_string(other) <> " does not stand" }
      let fewer = received_by(tables:, creature: chosen)
      let more = received_by(tables:, creature: other)
      assert fewer < more || fewer == more && chosen < other
        as {
          why
          <> ": the chosen receives fewer quests, or the same and has the lower id"
        }
    })
  })
}

pub fn a_receiver_with_two_circles_stands_once_at_each_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 26071 is the only creature that receives Quest2 5860 and 5960 (circle 19614),
  // 5959 (circle 19369) and 6789 (circle 38571), all in world 1387. 19369 and 19614 are 0.008 m
  // along x and 0.014 m along z apart, 0.016 m in all, each of radius 1 m to the millimetre: the
  // creature that stands at 19369 stands inside 19614 too, so those two circles get one stand,
  // at the lower id's centre, as their radii tie. 38571 is 34.65 m from 19369, so it gets a
  // stand of its own.
  let placed = collect.placed_in(tables:, worlds: [world, 1387])
  let rows = stood_in(placed:, creature: 26_071, world_id: 1387)
  assert list.length(rows) == 2
    as "one stand for the two circles that lie within one circle's radius of each other, one for the circle apart"
  list.each([19_369, 38_571], fn(circle_id) {
    let circle = the_marker_of(tables:, marker_id: circle_id)
    assert list.count(rows, fn(row) {
        stands_at(
          row,
          x: circle.position0,
          y: circle.position1,
          z: circle.position2,
        )
      })
      == 1
      as { "once at circle " <> int.to_string(circle_id) }
  })
  let near = the_marker_of(tables:, marker_id: 19_614)
  assert list.all(rows, fn(row) {
    !stands_at(row, x: near.position0, y: near.position1, z: near.position2)
  })
    as "no stand at circle 19614's own centre"
  assert list.any(rows, fn(row) { inside(row:, circle: near) })
    as "the stand of 19369 is inside circle 19614, which Quest2 5860 and 5960 name"
  assert list.length(list.unique(numbers_of(rows))) == 2
    as "each stand has an id of its own"
}

pub fn a_receiver_stands_once_for_circles_within_one_circles_radius_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // WorldLocation2 19614 (radius 1) is moved along x from 19369's centre (radius 1) by a gap,
  // with the same z; Creature2 26071's stands in world 1387 are then counted. A gap of exactly
  // the radius puts 19369's centre on the edge of circle 19614, which is inside it; a gap a
  // millimetre beyond (rounded to the 32-bit float a position is) is outside it.
  let first = the_marker_of(tables:, marker_id: 19_369)
  let second = the_marker_of(tables:, marker_id: 19_614)
  let stands_when_apart_by = fn(gap: Float) {
    use changed <- fixture_tables.changed(
      table: "WorldLocation2",
      id: 19_614,
      with: [
        #("position0", Float(first.position0 +. gap)),
        #("position2", Float(first.position2)),
      ],
    )
    let tables = character_tables.content_over(tables: changed)
    let placed = collect.placed_in(tables:, worlds: [world, 1387])
    stood_in(placed:, creature: 26_071, world_id: 1387)
  }
  let moved = fn(rows: List(Row), gap: Float) {
    list.count(rows, fn(row) {
      stands_at(
        row,
        x: first.position0 +. gap,
        y: second.position1,
        z: first.position2,
      )
    })
  }
  let on_the_edge = stands_when_apart_by(second.radius)
  assert list.length(on_the_edge) == 2
    as "a circle whose centre is a radius from the first stands no creature of its own"
  assert moved(on_the_edge, second.radius) == 0
    as "none at the moved circle's centre"
  let beyond = stands_when_apart_by(second.radius +. 0.001)
  assert list.length(beyond) == 3
    as "a circle a millimetre farther than its radius stands one"
  assert moved(beyond, second.radius +. 0.001) == 1
    as "at the moved circle's centre"
}

pub fn a_receiver_of_two_circles_of_unequal_radius_stands_at_the_smaller_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // WorldLocation2 19369 is given radius 4 and 19614 (radius 1) is moved 3 m along x from its
  // centre, with the same z, so that the circle of the lower id is the larger and holds the
  // other's centre. Creature2 26071 stands once for the two, at the smaller circle's centre
  // (19614's): the stand is inside the larger circle, and 19369's centre has none.
  let first = the_marker_of(tables:, marker_id: 19_369)
  let second = the_marker_of(tables:, marker_id: 19_614)
  use changed <- fixture_tables.changes(edits: [
    #("WorldLocation2", 19_369, [#("radius", Float(4.0))]),
    #("WorldLocation2", 19_614, [
      #("position0", Float(first.position0 +. 3.0)),
      #("position2", Float(first.position2)),
    ]),
  ])
  let tables = character_tables.content_over(tables: changed)
  let placed = collect.placed_in(tables:, worlds: [world, 1387])
  let rows = stood_in(placed:, creature: 26_071, world_id: 1387)
  assert list.length(rows) == 2
    as "one stand for the two circles, one for circle 38571 apart"
  assert list.count(rows, fn(row) {
      stands_at(
        row,
        x: first.position0 +. 3.0,
        y: second.position1,
        z: first.position2,
      )
    })
    == 1
    as "at the smaller circle's centre"
  assert list.all(rows, fn(row) {
    !stands_at(row, x: first.position0, y: first.position1, z: first.position2)
  })
    as "none at the larger circle's own centre"
}

pub fn an_alternate_receiver_circle_gets_no_stand_and_is_a_stated_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let tables = character_tables.content_tables()
  // Quest2 3487 and 3670 have WorldLocation2IdReceiver 29526 (world 426) and
  // worldLocation2IdAltReceiver00 12354 (world 51), which the client offers beside it. Creature2
  // 12959 stands for both, at 29526 only.
  let placed = collect.placed_in(tables:, worlds: [world, 426, 51])
  let main = the_marker_of(tables:, marker_id: 29_526)
  let alternate = the_marker_of(tables:, marker_id: 12_354)
  assert alternate.world_id == 51 && main.world_id == 426
    as "the two circles are in two worlds"
  assert list.count(stood_in(placed:, creature: 12_959, world_id: 426), fn(row) {
      inside(row:, circle: main)
    })
    == 1
    as "12959 stands once at the receiver circle"
  assert stood_in(placed:, creature: 12_959, world_id: 51) == []
    as "and nowhere in the world of the alternate circle"
  assert list.any(objective_spawn_report.gaps(), fn(entry) {
    string.contains(entry.missing, "alternate receiver circle")
  })
    as "the gaps name the alternate receiver circle"
}

pub fn a_lone_receiver_stands_at_the_circle_centre_facing_as_the_circle_in_a_second_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // WorldLocation2 19369: world 1387, zone 2599, (-2703.20605, -1326.28528, -5989.82666), radius
  // 1, facing (0, 0.993351, 0, 0.115122). Only Creature2 26071 stands at it.
  let placed = collect.placed_in(tables:, worlds: [world, 1387])
  let circle = the_marker_of(tables:, marker_id: 19_369)
  assert circle.world_id == 1387 && circle.world_zone_id == 2599
  let assert [row] =
    list.filter(stood_in(placed:, creature: 26_071, world_id: 1387), fn(row) {
      stands_at(row, x: -2703.20605, y: -1326.28528, z: -5989.82666)
    })
    as "one stand at the centre of 19369"
  assert row.area_id == 2599 as "in the circle's zone"
  assert close(row.rotation_x, 2.0 *. maths.atan2(0.993351, 0.115122))
    as "facing as the circle's quaternion"
  assert row.world_id == 1387
}

pub fn a_receiver_stands_on_the_ground_within_reach_and_at_the_circles_height_when_no_ground_is_read_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // The lone receiver 17946 at circle 13029 (world 51): (5211.09961, -884.20428, -2336.36914).
  // A unit is lifted at most 2 off the ground it stands on (`unit.ground_lift`); a raw step
  // is 0.125 of height.
  let circle = the_marker_of(tables:, marker_id: 13_029)
  let at = fn(steps: Int) {
    terrain_support.raw_of(height: circle.position1) + steps
  }
  let cases = [
    #(
      "the ground at the circle's height: stands on the read",
      Some(at(0)),
      True,
    ),
    #("the circle 1.5 above the read stands on it", Some(at(-12)), True),
    #("the circle 1.5 below the read stands on it", Some(at(12)), True),
    #(
      "the circle 2.5 above the read keeps its own height",
      Some(at(-20)),
      False,
    ),
    #("the circle 2.5 below the read keeps its own height", Some(at(20)), False),
    #("no read at the place keeps the circle's height", None, False),
  ]
  list.each(cases, fn(entry) {
    let #(why, raw, on_ground) = entry
    let grounds = case raw {
      Some(raw) ->
        dict.from_list([
          #(
            51,
            terrain_support.ground_with_chunks(chunks: [
              #(circle.position0, circle.position2, raw),
            ]),
          ),
        ])
      None -> dict.new()
    }
    let placed =
      placed_over(
        tables:,
        stored: collect.holding_spawns_in(tables:, worlds: [world, 51]),
        grounds:,
      )
    let assert [row] = stood_in(placed:, creature: 17_946, world_id: 51) as why
    let expected = case raw, on_ground {
      Some(raw), True -> terrain_support.height(raw:)
      _, _ -> circle.position1
    }
    assert close(row.y, expected) as why
    assert close(row.x, circle.position0) && close(row.z, circle.position2)
      as "the unit stays at the centre"
  })
}

pub fn the_receiver_block_follows_the_collects_and_no_placed_id_moves_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let worlds = [world, 22, 51, 426, 790, 825, 860, 990, 1061, 1064, 1387]
  let mines = [21_287, 21_340, 21_318, 21_313, 21_314, 21_315]
  let place = fn(held: List(Row)) {
    placed_with_tables(
      tables:,
      stored: held,
      factions: creature_faction.none(),
      kills: set.from_list([21_290]),
      clicks: set.from_list(mines),
    )
  }
  let before = place(collect.holding_spawns_in(tables:, worlds: [world]))
  let after = place(collect.holding_spawns_in(tables:, worlds:))
  let outside = fn(placed: Placed) {
    list.filter(placed.stand_rows, fn(row: Row) { row.world_id != world })
  }
  let receivers = numbers_of(outside(after))
  assert receivers != [] as "the receivers outside World 3460 are placed"
  let earlier =
    list.flatten([
      numbers_of(after.rows),
      numbers_of(after.click_rows),
      numbers_of(
        list.filter(after.stand_rows, fn(row: Row) { row.world_id == world }),
      ),
    ])
  assert list.all(receivers, fn(number) {
    number >= first_placed_id
    && number <= int4_largest
    && !spawn_source.is_run_only_id(SpawnId(number))
    && list.all(earlier, fn(other) { number > other })
  })
    as "each receiver id is above every kill, click, collect and training-world stand id"
  assert list.length(list.unique(receivers)) == list.length(receivers)
    as "each id is once"
  let in_world = fn(rows: List(Row)) {
    numbers_of(list.filter(rows, fn(row: Row) { row.world_id == world }))
  }
  assert numbers_of(before.rows) == in_world(after.rows)
    && numbers_of(before.click_rows) == in_world(after.click_rows)
    && in_world(before.stand_rows) == in_world(after.stand_rows)
    as "no kill, click or stand row of World 3460 takes another id for the receivers"
  // A receiver's id is the client tables' alone: holding fewer worlds, or a stored row of one
  // receiver, leaves every other receiver's id where it was.
  let ids_of = fn(placed: Placed) {
    outside(placed)
    |> list.map(fn(row) { #(stand_key(row:), number_of(row)) })
    |> dict.from_list
  }
  let all_ids = ids_of(after)
  let some_worlds = [world, 22, 51, 1387]
  let some = place(collect.holding_spawns_in(tables:, worlds: some_worlds))
  let held_back = ids_of(some)
  assert dict.size(held_back) > 0 && dict.size(held_back) < dict.size(all_ids)
    as "fewer worlds place fewer receivers"
  // A talk or use creature a stored row of it serves in a world `all` holds and `some` does not
  // (World 426) stands in `some` only.
  assert list.all(dict.to_list(held_back), fn(entry) {
    case dict.get(all_ids, entry.0) {
      Ok(id) -> id == entry.1
      Error(Nil) -> !list.contains(some_worlds, entry.0.0)
    }
  })
    as "the receivers of the worlds both hold keep their ids"
  let served =
    place([
      stored(tables:, id: 100, creature_id: 17_946, world_id: 51),
      ..collect.holding_spawns_in(tables:, worlds:)
    ])
  assert stood_in(placed: served, creature: 17_946, world_id: 51) == []
    as "a stored row of a receiver serves it"
  assert list.all(dict.to_list(ids_of(served)), fn(entry) {
    dict.get(all_ids, entry.0) == Ok(entry.1)
  })
    as "and moves no other receiver's id"
}

pub fn every_quest_of_the_receiver_scope_has_a_stand_or_a_named_skip_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.tag("real_tables")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored:,
      factions: spawn_support.the_boss_is_given_233(tables:),
    )
  let held_worlds = spawn_support.creature_worlds(rows: stored)
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  // The creatures that receive each quest (Creature2 questIdReceive).
  let receivers =
    list.fold(creature2.all(tables), dict.new(), fn(by_quest, creature) {
      list.fold(
        creature_quest.distinct_received_quest_ids(creature),
        by_quest,
        fn(by_quest, quest_id) {
          dict.upsert(by_quest, quest_id, fn(held) {
            [creature, ..option.unwrap(held, [])]
          })
        },
      )
    })
  // The scope: a quest with a receiver circle (a WorldLocation2 row) in a world the server
  // holds stored spawns for, that a creature receives and no stored row of any of them serves.
  let scope =
    list.filter_map(quest2.all(tables), fn(quest) {
      use circle <- result.try(world_location2.get(
        tables:,
        id: WorldLocation2Id(quest.world_location2_id_receiver),
      ))
      use candidates <- result.try(dict.get(receivers, quest.id))
      case
        set.contains(held_worlds, circle.world_id)
        && !list.any(candidates, fn(candidate) {
          set.contains(held, #(circle.world_id, candidate.id))
        })
      {
        True -> Ok(#(quest, circle, candidates))
        False -> Error(Nil)
      }
    })
  // Quest2 9446 (circle 45073, Creature2 47082) is in World 1336, whose spawns migration 0102
  // stores; Quest2 7598 (circle 17870, Creature2 24285) is at the start of Skullcano (World 1263),
  // whose spawns migration 0129 stores; Quest2 5346 and 7583 (circle 50724, Creature2 71764) are in
  // Infestation (World 1232), whose spawns migration 0138 stores.
  assert list.length(scope) == 421
    as "the quests with a receiver circle in a world with stored spawns and no stored receiver"
  assert list.count(scope, fn(entry) {
      let #(_, circle, _) = entry
      circle.world_id != world
    })
    == 419
    as "those of them beyond the training world"
  list.each(scope, fn(entry) {
    let #(quest, circle, candidates) = entry
    let assert Ok(chosen) =
      list.sort(candidates, fn(a, b) {
        int.compare(
          list.length(creature_quest.distinct_received_quest_ids(a)),
          list.length(creature_quest.distinct_received_quest_ids(b)),
        )
        |> order.break_tie(int.compare(a.id, b.id))
      })
      |> list.first
    let units = most_units_at(placed:, marker: circle)
    let stands_in_the_circle =
      list.count(placed.stand_rows, fn(row: Row) {
        row.creature_id == chosen.id
        && row.world_id == circle.world_id
        && stands_in(row:, marker: circle, units:)
      })
    assert stands_in_the_circle <= 1
      as {
        "quest "
        <> int.to_string(quest.id)
        <> " has "
        <> int.to_string(stands_in_the_circle)
        <> " stands of creature "
        <> int.to_string(chosen.id)
        <> " in its circle "
        <> int.to_string(circle.id)
        <> ", not one"
      }
    let stands = stands_in_the_circle == 1
    let named_skip =
      list.any(placed.stand_skipped, fn(skip) {
        skip.objective_id == quest.id
        && case skip.why {
          objective_spawn.NotStarted(creature_id:, ..) ->
            creature_id == chosen.id
          _ -> False
        }
      })
    assert stands || named_skip
      as {
        "quest "
        <> int.to_string(quest.id)
        <> " has no stand of creature "
        <> int.to_string(chosen.id)
        <> " in its circle "
        <> int.to_string(circle.id)
        <> " and no skip that names it"
      }
  })
  let computed =
    list.filter(placed.stand_rows, fn(row: Row) { row.world_id != world })
  // 256 of them are the receivers' stands (one of them Creature2 47082 in World 1336) and 617
  // the talk, use and choice stands, each count measured from the real tables; the use stand
  // of Creature2 28632 (QuestObjective 9866) is none, as migration 0201 stores it. Three more
  // stand for a quest whose stored receiver hides once it is achieved, which is out of the
  // scope above: 21263 (Quest2 3765), 19017 (4929) and 20803 (5057).
  assert list.length(computed) == 256 + 3 + 617
    as "259 receiver stands and 617 talk, use and choice stands (world, creature, circle) outside World 3460, the circles that lie within one circle's radius of another of the creature left out"
}

pub fn no_computed_stand_duplicates_a_creature_a_stored_row_serves_in_its_world_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.tag("real_tables")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored:,
      factions: spawn_support.the_boss_is_given_233(tables:),
    )
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  assert list.any(placed.stand_rows, fn(row: Row) { row.world_id != world })
    as "stands are computed beyond the training world, so the check is not empty"
  let repeats =
    list.filter(placed.stand_rows, fn(row: Row) {
      set.contains(held, #(row.world_id, row.creature_id))
    })
  assert repeats == []
    as "no computed stand repeats a creature a stored row holds in the stand's world"
}

pub fn a_stand_whose_creature_has_no_creature2_row_is_reported_not_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  let no_row = 9_999_997
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_347,
    with: [#("data", Integer(no_row))],
  )
  let tables = character_tables.content_over(tables: changed)
  let placed = placed_in_the_world(tables:)
  assert stood(placed:, creature: juro) == []
    && stood(placed:, creature: no_row) == []
    as "the talk names a creature with no row: nothing stands for it"
  assert list.contains(
    placed.stand_skipped,
    objective_spawn.Skipped(
      objective_id: 21_347,
      why: objective_spawn.NoCreatureRow(creature_id: no_row),
    ),
  )
    as "the report names the objective and the creature"
}

pub fn every_creature_the_training_simulations_objectives_and_receivers_name_is_stored_or_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.tag("real_tables")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let stored = content_support.stored_spawns(database:)
  let tables = client_tables.with_content_tables()
  let placed =
    placed_by_the_load(
      tables:,
      stored:,
      factions: spawn_support.the_boss_is_given_233(tables:),
    )
  let standing =
    list.append(stored, objective_spawn.rows_of(placed))
    |> list.filter(fn(row: Row) { row.world_id == world })
    |> list.map(fn(row: Row) { row.creature_id })
    |> set.from_list
  let stored_here =
    list.filter(stored, fn(row: Row) { row.world_id == world })
    |> list.map(fn(row: Row) { row.creature_id })
    |> set.from_list
  assert list.all(placed.stand_rows, fn(row: Row) {
    row.world_id != world || !set.contains(stored_here, row.creature_id)
  })
    as "no stand repeats a creature a stored row holds in the world: the Exile side stands as the world database holds it"
  let in_the_world = fn(marker_id) {
    case world_location2.get(tables:, id: WorldLocation2Id(marker_id)) {
      Ok(marker) -> marker.world_id == world
      Error(Nil) -> False
    }
  }
  // Every creature of an objective of type 2, 3, 8, 12, 16 or 23 with a marker in the
  // world: the data's creature (type 2, 3, 12), each creature of its TargetGroup (8,
  // 16), the terminal of a choice objective (23). A creature with no Creature2 row is
  // left out, which the report names.
  let objective_creatures =
    quest_objective.all(tables)
    |> list.filter(fn(objective) {
      list.contains([2, 3, 8, 12, 16, 23], objective.type_)
      && list.any(quest_row.marker_ids(objective:), in_the_world)
    })
    |> list.flat_map(fn(objective) {
      let creatures = case objective.type_ {
        8 | 16 -> target_group.listed_creatures(tables:, group: objective.data)
        23 ->
          case departures.choice_terminal(objective_id: objective.id) {
            option.Some(terminal) -> [terminal.value]
            option.None -> []
          }
        _ -> [objective.data]
      }
      list.map(creatures, fn(creature) {
        #("objective", objective.id, creature)
      })
    })
  // Every Quest2 receiver row in the world: some creature that receives the quest
  // stands in the world.
  let receivers =
    quest2.all(tables)
    |> list.filter(fn(quest) { in_the_world(quest.world_location2_id_receiver) })
    |> list.map(fn(quest) {
      #(
        quest.id,
        list.filter(creature2.all(tables), fn(creature) {
          list.contains(creature_quest.received_quest_ids(creature), quest.id)
        })
          |> list.map(fn(creature) { creature.id }),
      )
    })
  list.each(objective_creatures, fn(entry) {
    let #(_, objective_id, creature) = entry
    assert result.is_error(creature2.get(tables, Creature2Id(creature)))
      || set.contains(standing, creature)
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " names creature "
        <> int.to_string(creature)
        <> ", which neither a stored nor a placed row stands in World 3460"
      }
  })
  list.each(receivers, fn(entry) {
    let #(quest_id, creatures) = entry
    assert creatures == []
      || list.any(creatures, fn(creature) { set.contains(standing, creature) })
      as {
        "quest "
        <> int.to_string(quest_id)
        <> " has a receiver row in World 3460 and no creature that receives it stands there"
      }
  })
}

// A collect objective (QuestObjective type 4) whose item has an Item2 row and which a creature
// row links (questAnim pair or animation prerequisite) has its creature stand at its markers:
// the client builds and offers such a creature while the objective is open, and the tables hold
// no other holder of its item. Evidence: the objectives and markers named in each test, read
// with `table_rows -- QuestObjective <id>` and `-- WorldLocation2 <id>`; the creature rows'
// factionId and CreationTypeEnum from `-- Creature2`.

/// The rows placed of the creature as the stand of a collect objective, with one row of the
/// filler stored in each of the worlds.
fn collected(
  tables tables: store.Tables,
  creature creature: Int,
  worlds worlds: List(Int),
) -> List(Row) {
  click_of(placed: collect.placed_in(tables:, worlds:), creatures: [creature])
}

/// Whether the row stands on the ring of half the marker's radius, in (x, z), at its height.
fn on_the_ring_of(
  row row: Row,
  marker marker: world_location2.WorldLocation2,
) -> Bool {
  let dx = row.x -. marker.position0
  let dz = row.z -. marker.position2
  let assert Ok(across) = float.square_root(dx *. dx +. dz *. dz)
    as "a sum of squares has a root"
  close(across, marker.radius /. 2.0) && close(row.y, marker.position1)
}

pub fn a_collect_objectives_linked_creature_stands_at_its_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest 3503's objective 4511 is type 4, item 6497, count 1, marker 7751 in World 22 (radius
  // 200); Creature2 11277 links it, is CreationTypeEnum 8 and stands nowhere else.
  let assert [row] = collected(tables:, creature: 11_277, worlds: [22])
    as "one row of the creature, for its one marker"
  let marker = the_marker_of(tables:, marker_id: 7751)
  assert stands_at(
    row:,
    x: marker.position0,
    y: marker.position1,
    z: marker.position2,
  )
    as "alone at its marker, the creature stands at the centre"
  assert row.world_id == 22 && row.area_id == marker.world_zone_id
    as "the marker's world and zone"
  assert row.entity_type == 8 as "CreationTypeEnum 8 is unit type 8"
  assert number_of(row) >= first_placed_id
    as "a placed row's id is at or above the first placed id"
}

pub fn every_marker_of_a_linked_collect_objective_gets_its_placement_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = collect.placed_in(tables:, worlds: [22])
  // Quest 3663's objective 4742 (item 6891) names markers 8741, 8742 and 8743 in World 22,
  // radii 52.3, 83.3 and 76.4; Creature2 12392 links it.
  let rows = click_of(placed:, creatures: [12_392])
  assert list.length(rows) == 3 as "one row for each of its three markers"
  list.each([8741, 8742, 8743], fn(marker_id) {
    let marker = the_marker_of(tables:, marker_id:)
    assert list.any(rows, fn(row) {
      stands_at(
        row:,
        x: marker.position0,
        y: marker.position1,
        z: marker.position2,
      )
    })
      as "the creature stands at the centre of each marker"
  })
  // Quest 3619's objective 4664 (count 10, item 6876) names markers 8406 to 8408 in World 22
  // (radii 125, 100, 80), and two creatures link it: 12209 and 12328. They share each marker's
  // ring of half the radius.
  let both = click_of(placed:, creatures: [12_209, 12_328])
  assert list.length(both) == 6 as "two creatures at each of three markers"
  list.each([8406, 8407, 8408], fn(marker_id) {
    let marker = the_marker_of(tables:, marker_id:)
    let at_marker = list.filter(both, fn(row) { on_the_ring_of(row:, marker:) })
    assert list.map(at_marker, fn(row) { row.creature_id }) == [12_209, 12_328]
      as "each creature of the pane takes a slot of the marker's ring, 12209 first"
  })
  // Quest 3626's objectives 4652, 4653 and 4654 (items 6875, 6752, 6753) are each linked by one
  // creature (11898, 11899, 11900); each names a marker in World 860 (8652, 8653, 8654) and
  // marker 8527 in World 22 (radius 1).
  let alone = click_of(placed:, creatures: [11_898, 11_899, 11_900])
  let shared = the_marker_of(tables:, marker_id: 8527)
  assert list.length(alone) == 3
    && list.all(alone, fn(row) { on_the_ring_of(row:, marker: shared) })
    as "the three creatures stand on the ring of marker 8527 in World 22"
  list.each([#(4652, 8652), #(4653, 8653), #(4654, 8654)], fn(pair) {
    assert list.contains(
      placed.click_skipped,
      objective_spawn.Skipped(
        objective_id: pair.0,
        why: objective_spawn.NoSpawnsInWorld(marker_id: pair.1, world_id: 860),
      ),
    )
      as "a marker in World 860, where no row is stored, is skipped and reported"
  })
}

pub fn a_collect_marker_in_a_world_with_no_stored_spawn_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest 3185's objective 4130 (item 6053, count 8) names markers 6935 and 6936 in World 790;
  // Creature2 9695 links it.
  let elsewhere = collect.placed_in(tables:, worlds: [22])
  assert click_of(placed: elsewhere, creatures: [9695]) == []
    as "World 790 holds no stored spawn, so nothing stands there"
  list.each([6935, 6936], fn(marker_id) {
    assert list.contains(
      elsewhere.click_skipped,
      objective_spawn.Skipped(
        objective_id: 4130,
        why: objective_spawn.NoSpawnsInWorld(marker_id:, world_id: 790),
      ),
    )
      as "each marker is skipped with its world"
  })
  assert list.any(objective_spawn_report.report(placed: elsewhere), fn(line) {
    string.contains(line, "4130") && string.contains(line, "World 790")
  })
    as "the report names the objective and the marker's world"
  assert list.length(collected(tables:, creature: 9695, worlds: [790])) == 2
    as "with a stored row in World 790 the creature stands at both markers"
}

pub fn a_stored_row_of_the_linked_creature_serves_its_collect_marker_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest 7422's objective 13917 (item 20785, count 2) names marker 29763 in World 1061;
  // Creature2 37589 links it and the world database stores one row of it there, at
  // (1681.723, 2895.829), unit type 8.
  let row =
    spawn.Row(
      ..collect.stored(tables:, id: 5, creature_id: 37_589, world_id: 1061),
      entity_type: 8,
      x: 1681.723,
      z: 2895.829,
    )
  let served =
    collect.placed_over(tables:, stored: [
      row,
      ..collect.holding_spawns_in(tables:, worlds: [22])
    ])
  assert click_of(placed: served, creatures: [37_589]) == []
    as "the stored row serves the marker, so no row is placed"
  assert list.filter(served.click_skipped, fn(skipped) {
      skipped.objective_id == 13_917
    })
    == []
    as "a served marker is not reported"
  assert list.length(collected(tables:, creature: 37_589, worlds: [1061])) == 1
    as "with only the filler stored in World 1061 the creature is placed"
}

pub fn a_collect_objective_with_no_marker_places_nothing_and_is_not_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 4511,
    with: [#("worldLocationsIdIndicator00", Integer(0))],
  )
  let tables = character_tables.content_over(tables: changed)
  let placed = collect.placed_in(tables:, worlds: [22])
  assert click_of(placed:, creatures: [11_277]) == []
    as "objective 4511 names no marker, so nothing stands for it"
  assert list.filter(placed.click_skipped, fn(skipped) {
      skipped.objective_id == 4511
    })
    == []
    as "an objective with no marker is no pair, so it is not reported"
  assert list.length(
      collected(
        tables: character_tables.content_tables(),
        creature: 11_277,
        worlds: [22],
      ),
    )
    == 1
    as "control: with its marker the creature stands"
  // Quest 4070's objective 5376 is type 4 (item 7234), has no marker in the client's table, and
  // a creature links it.
  let whole = character_tables.content_tables()
  let linked =
    objective_link.creatures_linked(tables: whole, quest_id: 4070, index: 0)
  assert linked != [] as "a creature links the objective"
  let everywhere =
    collect.placed_in(tables: whole, worlds: [22, 51, 426, 790, 825, 860, 1061])
  assert list.all(everywhere.click_rows, fn(row) {
    !list.contains(linked, id.Creature2Id(row.creature_id))
  })
    as "no creature stands for an objective with no marker"
  assert list.filter(everywhere.click_skipped, fn(skipped) {
      skipped.objective_id == 5376
    })
    == []
    as "and none is reported"
}

pub fn a_collect_objective_the_pane_alone_serves_places_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5474's objective 8080 (item 13391) lists Creature2 23428 in its reward pane, which no
  // creature row links: a kill gives the item (`collect_source`), and a marker is the
  // objective's circle only. Given marker 7751 in World 22 it still has no creature to stand.
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 8080,
    with: [#("worldLocationsIdIndicator00", Integer(7751))],
  )
  let tables = character_tables.content_over(tables: changed)
  let placed = collect.placed_in(tables:, worlds: [22])
  assert click_of(placed:, creatures: [23_428]) == []
    as "the pane's creature is no linked creature"
  assert list.filter(placed.click_skipped, fn(skipped) {
      skipped.objective_id == 8080
    })
    == []
    as "and the objective is not reported"
  assert list.length(collected(tables:, creature: 11_277, worlds: [22])) == 1
    as "control: the linked creature of 4511 at the same marker stands"
}

pub fn a_collect_objective_an_animation_prerequisite_links_places_its_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Objectives 16431 and 16446 (item 34058, count 1; quests 9083 and 9102) name markers 42009 in
  // World 51 and 42773 in World 22. Creature2 53310 and 53449 reach them through an animation
  // prerequisite (23462 and 24235), not a questAnim pair.
  assert list.contains(
    objective_link.links(tables:, creature_id: id.Creature2Id(53_310)),
    #(9083, 0),
  )
    as "the creature's row links quest 9083's objective 0"
  assert list.contains(
    objective_link.links(tables:, creature_id: id.Creature2Id(53_449)),
    #(9102, 0),
  )
    as "and the other creature's row links quest 9102's objective 0"
  let placed = collect.placed_in(tables:, worlds: [51, 22])
  let assert [first] = click_of(placed:, creatures: [53_310])
    as "one row, for the one marker of the first"
  let assert [second] = click_of(placed:, creatures: [53_449])
    as "one row, for the one marker of the second"
  let near = the_marker_of(tables:, marker_id: 42_009)
  let far = the_marker_of(tables:, marker_id: 42_773)
  assert first.world_id == 51
  assert second.world_id == 22
  assert stands_at(
    row: first,
    x: near.position0,
    y: near.position1,
    z: near.position2,
  )
  assert stands_at(
    row: second,
    x: far.position0,
    y: far.position1,
    z: far.position2,
  )
}

pub fn collect_placement_ids_follow_every_kill_click_and_stand_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let worlds = [world, 22, 51, 426, 790, 825, 860, 1061, 1064]
  let mines = [21_287, 21_340, 21_318, 21_313, 21_314, 21_315]
  let place = fn(held) {
    placed_with_tables(
      tables:,
      stored: collect.holding_spawns_in(tables:, worlds: held),
      factions: creature_faction.none(),
      kills: set.from_list([21_290]),
      clicks: set.from_list(mines),
    )
  }
  let before = place([world])
  let after = place(worlds)
  // The creatures of the collect objectives the fixture holds (the roots' Creature2 rows
  // linked to a type 4 objective): every other click row is a type 5 or 32 objective's.
  let collectors = [
    9695, 10_218, 17_129, 11_277, 12_209, 12_328, 11_898, 11_899, 11_900, 12_392,
    31_760, 18_854, 53_310, 53_449, 37_589,
  ]
  let is_collect = fn(row: Row) { list.contains(collectors, row.creature_id) }
  let collected_rows = list.filter(after.click_rows, is_collect)
  assert collected_rows != [] as "the collect objectives place rows"
  let collect_ids = numbers_of(collected_rows)
  let others =
    list.flatten([
      numbers_of(after.rows),
      numbers_of(
        list.filter(after.click_rows, fn(row: Row) { !is_collect(row) }),
      ),
      numbers_of(
        list.filter(after.stand_rows, fn(row: Row) { row.world_id == world }),
      ),
    ])
  assert list.all(collect_ids, fn(number) {
    number >= first_placed_id
    && number <= int4_largest
    && !spawn_source.is_run_only_id(SpawnId(number))
    && list.all(others, fn(other) { number > other })
  })
    as "each collect id is above every kill, click and training-world stand id"
  assert list.sort(collect_ids, int.compare) == collect_ids
    && list.unique(collect_ids) == collect_ids
    as "the collect rows come in id order, each id once"
  let in_world = fn(rows: List(Row)) {
    numbers_of(list.filter(rows, fn(row: Row) { row.world_id == world }))
  }
  assert numbers_of(before.rows) == in_world(after.rows)
    && numbers_of(before.click_rows)
    == in_world(
      list.filter(after.click_rows, fn(row: Row) { !is_collect(row) }),
    )
    && in_world(before.stand_rows) == in_world(after.stand_rows)
    as "no kill, click or stand row of World 3460 takes another id for the collect rows"
}

pub fn a_collect_row_takes_its_creatures_faction_and_unit_type_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = collect.placed_in(tables:, worlds: [22, 790, 825])
  let row_of = fn(creature) {
    let assert [row] = click_of(placed:, creatures: [creature])
      as "one row of the creature"
    row
  }
  // Creature2 10218 (quest 3292's objective 4275, World 790): factionId 539, CreationTypeEnum
  // 0; 17129 (quest 4645's objective 6372, markers 12668 and 12669 in World 825): factionId
  // 170, type 8; 11277: 219, type 8; 11898: 219, type 10.
  assert row_of(10_218).faction_id == 539 && row_of(10_218).entity_type == 0
  assert list.length(click_of(placed:, creatures: [17_129])) == 2
  let assert [first, ..] = click_of(placed:, creatures: [17_129])
  assert first.faction_id == 170 && first.entity_type == 8
  assert row_of(11_277).faction_id == 219 && row_of(11_277).entity_type == 8
  assert row_of(11_898).faction_id == 219 && row_of(11_898).entity_type == 10
}

pub fn a_collect_use_is_no_linked_use_and_counts_for_no_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  assert !objective_kind.is_linked_use(
    objective_kind.CollectItem(id.Item2Id(6497)),
  )
    as "type 4 stays out of the linked uses: the use the player makes of the standing creature takes no progress"
  let counted =
    objective.counts(
      tables:,
      event: objective_event.Used(
        target: quest_support.unit_of(creature: 11_277),
        checklist_index: 0,
        unit: quest_support.unit_ref(unit_id: 1),
        by_item: False,
      ),
      quest_id: 3503,
      index: 0,
      objective: quest_support.objective_at(tables:, quest_id: 3503, index: 0),
      scripts: objective.no_rows(),
    )
  assert !counted as "a use counts for no type 4 objective"
  assert list.length(collected(tables:, creature: 11_277, worlds: [22])) == 1
    as "control: the creature that the use is of stands"
}

pub fn a_collect_marker_with_no_worldlocation2_row_is_skipped_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let no_row = 9_999_999
  use changed <- fixture_tables.changed(
    table: "QuestObjective",
    id: 4511,
    with: [#("worldLocationsIdIndicator00", Integer(no_row))],
  )
  let tables = character_tables.content_over(tables: changed)
  let placed = collect.placed_in(tables:, worlds: [22])
  assert click_of(placed:, creatures: [11_277]) == []
    as "the marker has no row, so nothing stands there"
  assert list.contains(
    placed.click_skipped,
    objective_spawn.Skipped(
      objective_id: 4511,
      why: objective_spawn.NoMarkerRow(marker_id: no_row),
    ),
  )
    as "skipped as having no marker row"
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.contains(line, "4511") && string.contains(line, "9999999")
  })
    as "the report names the objective and the marker"
  assert list.length(
      collected(
        tables: character_tables.content_tables(),
        creature: 11_277,
        worlds: [22],
      ),
    )
    == 1
    as "control: with its own marker the creature stands"
}

/// The creatures the tests below name by objective kind, over the content tables
/// (`table_rows -- QuestObjective 21296 21290 1892 4202 4570 21347 4511`): the type 2
/// objective 21296 names the boss 73499; the type 8 objective 21290 the group 14356's 73492 and
/// 73567; the type 16 objective 1892 the group 307's 5006 and 5007; the type 5 objective 4202,
/// when the kill table holds it, its reward pane's group 7873 (9612); the type 3 talk 21347
/// Creature2 74778; Creature2 73463 links the click objective 4813 and Creature2 11277 the
/// collect objective 4511; the type 15 objective 4570 names 10709 and 1890 names 4976. The
/// receivers it names are those of the worlds the `stored` rows are in.
fn named_over(
  tables tables: store.Tables,
  kills kills: Set(Int),
  clicks clicks: Set(Int),
  stored stored: List(Row),
) -> Set(Int) {
  objective_spawn.named_creatures(tables:, kills:, clicks:, stored:)
}

pub fn named_creatures_lists_what_each_objective_kind_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let named =
    named_over(
      tables:,
      kills: set.from_list([4202]),
      clicks: set.from_list([16_170]),
      stored: [],
    )
  let missing = fn(creatures) {
    list.filter(creatures, fn(creature) { !set.contains(named, creature) })
  }
  assert missing([boss, 73_492, 73_567]) == []
    as "a type 2 objective names its creature and a type 8 objective its group's"
  assert missing([5006, 5007]) == []
    as "a type 16 objective names its group's creatures"
  assert missing([9612]) == []
    as "a type 5 objective of the kill table names its reward pane group's creatures"
  assert missing([juro]) == [] as "a talk objective names its creature"
  assert missing([mine]) == []
    as "a creature linked to a click objective is named"
  assert missing([11_277]) == []
    as "a creature linked to a collect objective is named"
  assert missing([51_440]) == []
    as "the creature of the click objective 16170 and of the kill 10256 is named"
  let without_the_table =
    named_over(tables:, kills: set.new(), clicks: set.new(), stored: [])
  assert !set.contains(without_the_table, 9612)
    as "the kill table's objective names its pane's group only when the table holds it"
  assert !set.contains(named, 4976) && !set.contains(named, 10_709)
    as "types 15 and 46 set the kill result in the client, but placement reads neither, so neither names a creature here"
}

/// Quest2 4294's receiver circle (WorldLocation2 12817) is in World 51, and Creature2 17364 and
/// 34936 each receive one quest, so 17364 is the receiver the placement stands there. The
/// creature is named only when a stored spawn is in World 51: a receiver in a world with none
/// never stands, so nothing reads its name or guesses its attack.
pub fn a_receiver_is_named_only_in_a_world_that_holds_a_stored_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let named_with = fn(worlds: List(Int)) {
    named_over(
      tables:,
      kills: set.new(),
      clicks: set.new(),
      stored: list.index_map(worlds, fn(world_id, index) {
        stored(tables:, id: index + 1, creature_id: filler, world_id:)
      }),
    )
  }
  assert set.contains(named_with([22, 51]), 17_364)
    as "a receiver of a world that holds a stored spawn is named"
  assert !set.contains(named_with([22]), 17_364)
    as "a receiver of a world with no stored spawn is not named"
  assert !set.contains(named_with([]), 17_364)
    as "with no stored spawn in any world no receiver is named"
  assert !set.contains(named_with([22, 51]), 34_936)
    as "the other creature that receives the quest is not named: the placement stands one receiver for it"
}

pub fn placement_and_the_guess_read_the_same_named_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let kills = set.from_list([4202])
  let clicks = set.from_list([16_170])
  let stored = [
    stored(tables:, id: 1, creature_id: filler, world_id: world),
    stored(tables:, id: 2, creature_id: filler, world_id: 22),
    stored(tables:, id: 3, creature_id: filler, world_id: 426),
  ]
  let placed =
    placed_with_tables(
      tables:,
      stored:,
      factions: creature_faction.none(),
      kills:,
      clicks:,
    )
  let named = named_over(tables:, kills:, clicks:, stored:)
  let creatures = fn(rows: List(Row)) {
    list.map(rows, fn(row) { row.creature_id })
  }
  assert placed.rows != [] && placed.click_rows != [] && placed.stand_rows != []
    as "the placement places kill, click and stand rows here"
  assert list.all(
    list.flatten([
      creatures(placed.rows),
      creatures(placed.click_rows),
      creatures(placed.stand_rows),
    ]),
    fn(creature) { set.contains(named, creature) },
  )
    as "every creature the placement places is one the guess reads: both call named_creatures' reading of the objectives"
}

// A receiver is one a player can see at the turn-in, and a checklist has as many units as it
// asks for. Evidence, read from the client's rows (`table_rows -- <table> <id>`): a
// Prerequisite row of QuestState conditions (type 6, comparison 1 equals) names the quest and
// the states it shows in (0 not taken, 1 accepted, 2 achieved, 3 completed).

/// The row at a WorldLocation2 row's centre.
fn at_circle(
  tables tables: store.Tables,
  row row: Row,
  circle_id circle_id: Int,
) -> Row {
  let circle = the_marker_of(tables:, marker_id: circle_id)
  spawn.Row(
    ..row,
    x: circle.position0,
    y: circle.position1,
    z: circle.position2,
    world_id: circle.world_id,
  )
}

/// The stored row of Creature2 16664, the receiver of Quest2 3765 that the world database
/// stands at the quest's receiver circle, WorldLocation2 12381 (world 51).
fn kormak(tables tables: store.Tables) -> Row {
  at_circle(
    tables:,
    row: stored(tables:, id: 1, creature_id: 16_664, world_id: 51),
    circle_id: 12_381,
  )
}

/// The stored unit of QuestObjective 6170, Creature2 16655, at the place `circle_id`.
fn outpost_unit(
  tables tables: store.Tables,
  id id: Int,
  circle_id circle_id: Int,
) -> Row {
  at_circle(
    tables:,
    row: stored(tables:, id:, creature_id: 16_655, world_id: 51),
    circle_id:,
  )
}

/// Whether the rows stand at the centres of the circles, one at each, in the circles' order.
fn at_the_centres(
  tables tables: store.Tables,
  rows rows: List(Row),
  circle_ids circle_ids: List(Int),
) -> Bool {
  list.length(rows) == list.length(circle_ids)
  && list.all(list.zip(rows, circle_ids), fn(pair) {
    let #(row, circle_id) = pair
    let circle = the_marker_of(tables:, marker_id: circle_id)
    row.world_id == circle.world_id
    && stands_at(
      row:,
      x: circle.position0,
      y: circle.position1,
      z: circle.position2,
    )
  })
}

/// The outcome of the quest's receiver with these stored rows.
fn receiver_group(
  tables tables: store.Tables,
  stored stored: List(Row),
  quest_id quest_id: Int,
) -> objective_spawn.ReceiverGroup {
  let assert Ok(outcome) =
    objective_spawn.receiver_outcomes(tables:, stored:)
    |> list.find(fn(outcome) { outcome.quest_id == quest_id })
    as "a creature receives the quest"
  outcome.group
}

pub fn a_receiver_stands_when_the_stored_one_hides_once_the_quest_is_achieved_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 16664 shows only while Quest2 3765 is not taken or accepted (Prerequisite 6904:
  // states 0 or 1) and 21263 only once it is achieved or completed (6910: states 2 or 3).
  // Both receive 3765, whose receiver circle is 12381, where 16664 is stored.
  let stored = [kormak(tables:)]
  let placed = collect.placed_over(tables:, stored:)
  let assert [row] = stood_in(placed:, creature: 21_263, world_id: 51)
    as "21263 stands once in the world of the receiver circle"
  assert at_the_centres(tables:, rows: [row], circle_ids: [12_381])
    as "at the circle 3765 names for its receiver"
  assert stood(placed:, creature: 16_664) == []
    as "the stored receiver is not stood a second time"
  assert receiver_group(tables:, stored:, quest_id: 3765)
    == objective_spawn.ReceiverPlaced
    as "the coverage says the receiver of 3765 is placed"
}

pub fn a_stored_receiver_that_shows_at_the_turn_in_still_stands_no_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Prerequisite 7267: Creature2 20120 shows while Quest2 5165 is in state 0, 3 or 2, so it is
  // there at the turn-in. Its other receiver, 22222, is not stood.
  let stored = [
    at_circle(
      tables:,
      row: stored(tables:, id: 1, creature_id: 20_120, world_id: 51),
      circle_id: 14_899,
    ),
  ]
  let placed = collect.placed_over(tables:, stored:)
  assert stood(placed:, creature: 22_222) == []
    as "no other receiver of 5165 is stood"
  assert receiver_group(tables:, stored:, quest_id: 5165)
    == objective_spawn.ReceiverServed
    as "the stored receiver serves 5165"
}

pub fn a_stored_receiver_whose_check_names_another_quest_still_serves_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest2 3769 is received by 16664 and 21263 too, but 16664's Prerequisite 6904 reads the
  // state of 3765, which the turn-in of 3769 says nothing about: it hides nothing.
  assert receiver_group(tables:, stored: [kormak(tables:)], quest_id: 3769)
    == objective_spawn.ReceiverServed
}

pub fn a_quest_whose_every_receiver_hides_is_a_named_skip_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Creature2 26489 is the one receiver of Quest2 5941 and shows only while the quest is not
  // taken (Prerequisite 9104: state 0). It is stored in world 22 at the receiver circle 19789.
  let row =
    spawn.Row(
      ..at_circle(
        tables:,
        row: stored(tables:, id: 1, creature_id: 26_489, world_id: 22),
        circle_id: 19_789,
      ),
      entity_type: 10,
    )
  let placed = collect.placed_over(tables:, stored: [row])
  assert list.contains(
    placed.stand_skipped,
    objective_spawn.Skipped(
      objective_id: 5941,
      why: objective_spawn.EveryReceiverHides(creature_ids: [26_489]),
    ),
  )
    as "the quest is reported with its reason"
  assert stood(placed:, creature: 26_489) == []
    as "and its stored receiver is not stood again"
}

pub fn a_checklist_with_fewer_stored_units_than_its_count_stands_the_rest_at_its_direction_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // QuestObjective 6170 (type 14) asks for 4 units of TargetGroup 1582, Creature2 16655. One
  // is stored, at WorldLocation2 12371. QuestDirection 791 names the places 12371 to 12374
  // (its entries 1574 to 1577) and 40243 (entry 1442), a circle of 200 m that holds the
  // stored unit.
  let placed =
    collect.placed_over(tables:, stored: [
      outpost_unit(tables:, id: 1, circle_id: 12_371),
    ])
  assert at_the_centres(
    tables:,
    rows: collect.checklist_units(placed:, creature: 16_655),
    circle_ids: [12_372, 12_373, 12_374],
  )
    as "the three missing units stand at the places with none"
}

pub fn a_direction_place_that_holds_a_stored_unit_gets_no_second_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    collect.placed_over(tables:, stored: [
      outpost_unit(tables:, id: 1, circle_id: 12_373),
    ])
  assert at_the_centres(
    tables:,
    rows: collect.checklist_units(placed:, creature: 16_655),
    circle_ids: [12_371, 12_372, 12_374],
  )
    as "12373 holds the stored unit and 40243 reaches it"
}

pub fn a_short_checklist_with_no_direction_stands_the_rest_on_its_markers_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // QuestObjective 9195 (type 14) asks for 7 units of TargetGroup 4005, the seven creatures
  // below, at marker 20338 (world 22, radius 1) and has no QuestDirection. One, 26919, is
  // stored. Where the six others stand is the server's marked guess: the marker's ring.
  let others = [26_910, 26_911, 26_912, 26_917, 26_932, 26_953]
  let held = stored(tables:, id: 1, creature_id: 26_919, world_id: 22)
  let placed = collect.placed_over(tables:, stored: [held])
  let rows =
    list.flat_map([26_919, ..others], collect.checklist_units(
      placed:,
      creature: _,
    ))
  assert list.sort(list.map(rows, fn(row) { row.creature_id }), int.compare)
    == others
    as "each creature of the group with no stored unit stands once"
  let marker = the_marker_of(tables:, marker_id: 20_338)
  assert list.all(rows, fn(row) { inside(row:, circle: marker) })
    as "in the marker's circle"
  assert list.length(list.unique(list.map(rows, fn(row) { #(row.x, row.z) })))
    == 6
    as "each at its own place of the ring"
}

/// A stored unit of QuestObjective 18202 `east` and `south` metres off the centre of the place
/// `circle_id` (world 1061), as the world database stands it.
fn unit_off_its_place(
  tables tables: store.Tables,
  creature_id creature_id: Int,
  circle_id circle_id: Int,
  east east: Float,
  south south: Float,
) -> Row {
  let row =
    at_circle(
      tables:,
      row: stored(tables:, id: creature_id, creature_id:, world_id: 1061),
      circle_id:,
    )
  spawn.Row(..row, x: row.x +. east, z: row.z +. south)
}

pub fn a_stored_unit_just_off_its_place_leaves_that_place_taken_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // QuestObjective 18202 (type 14, Quest2 9537) asks for 6 units of TargetGroup 10229, Creature2
  // 51952 to 51957, at the places of QuestDirection 2132, circles of 1 m. The world database
  // stores four, up to 3.6 m off their places: 46061, 46058, 46062 and 46057. So the two it
  // lacks, 51955 and 51956, belong at 46059 and 46060.
  let stored = [
    unit_off_its_place(
      tables:,
      creature_id: 51_952,
      circle_id: 46_061,
      east: -2.98,
      south: -2.06,
    ),
    unit_off_its_place(
      tables:,
      creature_id: 51_953,
      circle_id: 46_058,
      east: -0.21,
      south: 1.04,
    ),
    unit_off_its_place(
      tables:,
      creature_id: 51_954,
      circle_id: 46_062,
      east: -2.55,
      south: -1.62,
    ),
    unit_off_its_place(
      tables:,
      creature_id: 51_957,
      circle_id: 46_057,
      east: 0.12,
      south: 0.08,
    ),
  ]
  let placed = collect.placed_over(tables:, stored:)
  assert at_the_centres(
    tables:,
    rows: collect.checklist_units(placed:, creature: 51_955),
    circle_ids: [46_059],
  )
    as "51955 stands at the first place with no stored unit of its own"
  assert at_the_centres(
    tables:,
    rows: collect.checklist_units(placed:, creature: 51_956),
    circle_ids: [46_060],
  )
    as "51956 stands at the next"
}

pub fn a_checklist_with_enough_stored_units_stands_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let stored =
    list.index_map([12_371, 12_372, 12_373, 12_374], fn(circle_id, index) {
      outpost_unit(tables:, id: index + 1, circle_id:)
    })
  assert collect.checklist_units(
      placed: collect.placed_over(tables:, stored:),
      creature: 16_655,
    )
    == []
}

pub fn circuits_of_the_pane_keep_the_marker_rule_from_adding_more_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // QuestObjective 13965 and 14622 (type 14) ask for 6 units of TargetGroup 4685, Creature2
  // 37853 alone, at the markers 32779 and 29997 (world 1061). The other five circuits of the
  // Dominion ship and the six of the Exile's are units of the goals' reward panes. With six
  // of each ship stored, neither goal is short.
  let circuits = [
    37_853, 39_974, 39_975, 39_976, 39_977, 39_978, 50_601, 50_603, 50_604,
    50_605, 50_606, 50_607,
  ]
  let stored =
    list.index_map(circuits, fn(creature_id, index) {
      stored(tables:, id: index + 1, creature_id:, world_id: 1061)
    })
  let placed = collect.placed_over(tables:, stored:)
  assert list.flat_map(circuits, collect.checklist_units(placed:, creature: _))
    == []
}

pub fn the_new_stands_take_ids_after_every_other_and_move_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // Quest2 4929 is received by 18597, which shows only while the quest is not taken or
  // accepted (Prerequisite 5835), and 19017, only once it is achieved or completed (5842); no
  // other quest is received by 19017, so the rank space held no rank for it at the circle
  // 13555. Before: each receiver and unit asked for is stored. After: 18597 alone, and one unit
  // of the four.
  let receiver = fn(id, creature_id) {
    at_circle(
      tables:,
      row: stored(tables:, id:, creature_id:, world_id: 51),
      circle_id: 13_555,
    )
  }
  let units =
    list.index_map([12_371, 12_372, 12_373, 12_374], fn(circle_id, index) {
      outpost_unit(tables:, id: index + 3, circle_id:)
    })
  let full =
    collect.placed_over(tables:, stored: [
      receiver(1, 18_597),
      receiver(2, 19_017),
      ..units
    ])
  let short =
    collect.placed_over(tables:, stored: [
      receiver(1, 18_597),
      outpost_unit(tables:, id: 3, circle_id: 12_371),
    ])
  let before = objective_spawn.rows_of(full)
  let after = objective_spawn.rows_of(short)
  assert list.all(before, fn(row) { list.contains(after, row) })
    as "no other stand moves or changes its id"
  let new =
    list.filter(after, fn(row) {
      row.creature_id == 19_017 || row.creature_id == 16_655
    })
  assert list.length(new) == 4 as "one receiver and three units are new"
  let highest = list.fold(numbers_of(before), 0, int.max)
  assert list.all(numbers_of(new), fn(number) {
    number > highest && number <= int4_largest
  })
    as "each new id is above every other"
  assert list.length(list.unique(numbers_of(after))) == list.length(after)
    as "each id is once"
}

pub fn a_missing_units_id_is_the_same_whichever_receivers_are_hidden_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 18597 hides at the turn-in of Quest2 4929 by Prerequisite 5835, so 19017 is stood
  // in its place. With a condition of that row turned into one the server does not read (type
  // 43), 18597 hides nothing: the units a short checklist misses keep the ids quests save.
  use changed <- fixture_tables.changes(edits: [
    #("Prerequisite", 5835, [#("prerequisiteTypeId0", Integer(43))]),
  ])
  let placed = fn(tables) {
    collect.placed_over(tables:, stored: [
      at_circle(
        tables:,
        row: stored(tables:, id: 1, creature_id: 18_597, world_id: 51),
        circle_id: 13_555,
      ),
      outpost_unit(tables:, id: 2, circle_id: 12_371),
    ])
  }
  let ids = fn(placed) {
    numbers_of(collect.checklist_units(placed:, creature: 16_655))
  }
  let hiding = placed(character_tables.content_tables())
  let shown = placed(character_tables.content_over(tables: changed))
  assert list.length(stood(placed: hiding, creature: 19_017)) == 1
  assert stood(placed: shown, creature: 19_017) == []
    as "the changed row hides 18597 no more"
  assert ids(hiding) == ids(shown) as "the missing units keep their ids"
}

/// Whether the creature is shown to a player of whom only this is known: the quest is
/// achieved.
fn shows_once_achieved(
  tables tables: store.Tables,
  creature creature: creature2.Creature2,
  quest_id quest_id: Int,
) -> Bool {
  use <- bool.guard(
    when: creature.prerequisite_id_visibility == 0,
    return: True,
  )
  let assert Ok(found) =
    prerequisite.load(
      id: PrerequisiteId(creature.prerequisite_id_visibility),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "a receiver's visibility prerequisite loads"
  prerequisite.check_for_visibility(
    prerequisite: found,
    subject: prerequisite.of_achieved_quest(quest_id:),
  )
  != prerequisite.Fails
}

pub fn no_receiver_of_the_real_tables_is_stood_beside_a_stored_one_that_shows_at_the_turn_in_test() -> Nil {
  // deadline: the world database is imported and the client's tables read once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.tag("real_tables")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  let receivers =
    creature_quest.creatures_by_quest(
      creatures: creature2.all(tables),
      listed: creature_quest.distinct_received_quest_ids,
      held: fn(creature) { creature },
    )
  let shown_and_stored =
    list.filter_map(quest2.all(tables), fn(quest) {
      use circle <- result.try(world_location2.get(
        tables:,
        id: WorldLocation2Id(quest.world_location2_id_receiver),
      ))
      use candidates <- result.try(dict.get(receivers, quest.id))
      case
        list.any(candidates, fn(creature) {
          set.contains(held, #(circle.world_id, creature.id))
          && shows_once_achieved(tables:, creature:, quest_id: quest.id)
        })
      {
        True -> Ok(quest.id)
        False -> Error(Nil)
      }
    })
    |> set.from_list
  assert set.size(shown_and_stored) > 0 as "some quests have such a receiver"
  let not_served =
    objective_spawn.receiver_outcomes(tables:, stored:)
    |> list.filter(fn(outcome) {
      set.contains(shown_and_stored, outcome.quest_id)
      && outcome.group != objective_spawn.ReceiverServed
    })
    |> list.map(fn(outcome) { outcome.quest_id })
  assert not_served == []
}
