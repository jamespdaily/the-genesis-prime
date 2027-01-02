//// The teleporter pads of the quests of levels 8 to 17 and of the three sim cores, and the
//// rows of the two content tables the same migration adds, as the migrations store them.
//// Expected values come from these places.
//// - The client's markers: QuestDirection entries and objective markers name each pad,
////   `WorldZone.worldLocation2IdExit` each landing. The landings 16000 and 41718 are
////   bezgelor's.
//// - The goals: `QuestObjective` type 22 and its text, which names the place to reach.

import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/standing_creature
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/id.{WorldZoneId}
import genesis_prime/data/table/world_zone
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/standing_creature as content_standing_creature
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unit/movement/pad_support

/// Each pad and its landing.
const pairs = [
  #(18_545, 20_522),
  #(18_762, 20_521),
  #(19_426, 20_523),
  #(24_937, 24_938),
  #(24_935, 24_936),
  #(25_080, 25_081),
  #(25_082, 25_083),
  #(25_084, 25_464),
  #(25_763, 25_764),
  #(41_154, 38_357),
  #(16_051, 16_000),
  #(25_326, 26_540),
  #(25_383, 26_552),
  #(25_453, 26_555),
  #(38_355, 38_356),
  #(41_717, 41_718),
]

pub fn the_low_level_pads_lead_in_and_back_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows =
    list.map(pad_support.stored_teleporter_rows(), fn(row) {
      #(row.from_world_location2_id, row.to_world_location2_id)
    })
  list.each(pairs, fn(pair) {
    let name = "the pad at " <> int.to_string(pair.0)
    assert list.key_find(rows, pair.0) == Ok(pair.1) as name
    assert list.key_find(rows, pair.1) == Ok(pair.0) as { name <> ", back" }
  })
}

// 16000 and 41718 are not named: zone 1118's exit marker lies outside its lab, and zone 2537
// has none.
pub fn each_low_level_landing_is_its_zones_exit_marker_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // #(the zone a pad leads into, the pad)
  let zones = [
    #(1293, 18_545),
    #(1275, 18_762),
    #(1322, 19_426),
    #(1353, 24_937),
    #(1354, 24_935),
    #(406, 25_080),
    #(407, 25_082),
    #(331, 25_084),
    #(1737, 25_763),
    #(2536, 41_154),
    #(376, 25_326),
    #(378, 25_383),
    #(1780, 25_453),
    #(2534, 38_355),
  ]
  assert list.length(zones) == list.length(pairs) - 2
  let stored =
    list.map(pad_support.stored_teleporter_rows(), fn(row) {
      #(row.from_world_location2_id, row.to_world_location2_id)
    })
  list.each(zones, fn(row) {
    let #(zone_id, pad) = row
    let name = "WorldZone " <> int.to_string(zone_id)
    let assert Ok(zone) = world_zone.get(tables:, id: WorldZoneId(zone_id))
      as name
    assert list.key_find(stored, pad) == Ok(zone.world_location2_id_exit)
      as name
  })
}

pub fn the_stored_place_and_creature_rows_are_taken_by_the_load_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let database = database_support.new_database(on: database_support.shared())
  let db = content_support.connect(database:)
  let assert Ok(places) = content_place_goal_marker.rows(db)
  // The pads' 11, the wider circle of Deepfreeze Containment (migration 0204), the four
  // of Exo-Lab XC42 (0205), the two of With Great Power's first goal (0207), the two
  // last goals of Drusera's second story quests (0210) and the deck of Grimvault's saved
  // captain (0212).
  assert list.length(places) == 21
  let assert Ok(taken) =
    place_goal_marker.select(
      rows: places,
      tables:,
      exit_goals: set.new(),
      elsewhere: set.new(),
    )
    as "the load takes every stored place"
  assert dict.size(taken) == 19 as "12734 and 15041 have two places each"
  let assert Ok(creatures) = content_standing_creature.rows(db)
  let assert Ok(standing) = standing_creature.select(rows: creatures, tables:)
    as "the load takes every stored creature"
  assert standing
    == set.from_list([
      30_808, 31_721, 32_970, 32_971, 32_975, 32_994, 33_183, 13_663, 13_809,
      13_993, 30_224, 39_374, 48_657, 58_572, 71_582, 24_119, 24_120, 24_121,
      24_122, 24_358, 24_359, 24_360, 24_361, 24_362, 24_376, 26_210, 26_286,
      26_717, 31_054, 33_720, 33_887, 35_625, 34_727, 37_790, 41_796, 42_418,
      47_030, 51_479, 58_900, 58_989, 62_404, 62_418, 63_359, 70_251,
    ])
}

const row_9088 =
  place_goal_marker.Row(
    objective_id: 9088,
    world_location2_id: 24_938,
    reach: None,
  )

pub fn a_place_goal_row_the_game_could_not_count_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let refused = fn(tables, rows, exit_goals, name: String, goal: Int) {
    let assert Error([refusal, ..]) =
      place_goal_marker.select(
        rows:,
        tables:,
        exit_goals:,
        elsewhere: set.new(),
      )
      as name
    assert refusal.row == RowId(goal) as name
  }
  let none = set.new()
  refused(
    tables,
    [place_goal_marker.Row(..row_9088, objective_id: 999_999)],
    none,
    "no such goal",
    999_999,
  )
  refused(
    tables,
    [place_goal_marker.Row(..row_9088, objective_id: 12_769)],
    none,
    "a zone goal, type 17",
    12_769,
  )
  refused(
    tables,
    [place_goal_marker.Row(..row_9088, world_location2_id: 999_999)],
    none,
    "no such place",
    9088,
  )
  refused(tables, [row_9088], set.from_list([9088]), "an exit's goal", 9088)
  refused(tables, [row_9088, row_9088], none, "the same pair twice", 9088)
  // No client row is a type 22 goal that no quest lists, so a copy of 9088 stands for one.
  fixture_tables.added(
    table: "QuestObjective",
    copy_of: 9088,
    id: 99_999,
    with: [],
    body: fn(tables) {
      refused(
        tables,
        [place_goal_marker.Row(..row_9088, objective_id: 99_999)],
        none,
        "a goal no quest lists",
        99_999,
      )
    },
  )
  // Nor is a listed goal with a count above 1, which an arrival does not count.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 9088,
    with: [#("count", Integer(2))],
    body: fn(tables) {
      refused(tables, [row_9088], none, "a count above 1", 9088)
    },
  )
}
