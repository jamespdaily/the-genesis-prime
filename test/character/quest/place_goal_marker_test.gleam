//// Where a goal with a stored place counts (genesis_prime/character/quest/objective `settle`).
//// Expected values come from these places.
//// - `QuestObjective.type.22` and its text: the place to reach. The stored places are the
////   rows of migration 0199.
//// - `QuestObjective.type.17` and `WorldZone.parentZoneId`: a zone goal counts in the zone the
////   client reports or one above it.
//// - `QuestObjective.flags`: 9092 and 9097 have flags 3, so they stay closed until the goals
////   before them are done; 12769 has flags 3 and 12982 has 43.

import genesis_prime/character/quest/objective.{SendProgress}
import genesis_prime/character/quest/place_objective
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/creature/spawn_support
import support/fixture_tables
import support/quest_plan_support
import support/quest_support
import tools/owned_test

const unix_ms = 1_745_526_400_000

fn stored_places() -> dict.Dict(Int, List(place_objective.StoredPlace)) {
  dict.from_list([
    #(8489, [20_522]),
    #(8609, [20_521]),
    #(9088, [24_938]),
    #(9092, [24_937]),
    #(9093, [24_936]),
    #(9097, [24_935]),
    #(12_615, [25_464]),
    #(12_734, [25_459, 25_993]),
    #(12_971, [26_552]),
    #(12_974, [26_555]),
  ])
  |> dict.map_values(fn(_, ids) {
    list.map(ids, place_objective.StoredPlace(
      world_location2_id: _,
      reach: None,
    ))
  })
}

/// The index of the goal among the quest's objectives.
fn index_of(quest_id quest_id: Int, objective_id objective_id: Int) -> Int {
  let assert Ok(quest) =
    quest_row.quest_of(tables: fixture_tables.shared(), id: quest_id)
    as "the tables hold the quest"
  let assert Ok(found) =
    list.index_map(quest.objectives, fn(objective, index) {
      #(objective.objective_id, index)
    })
    |> list.key_find(objective_id)
    as "the quest lists the goal"
  found
}

/// The progress the client is told of the quest's goals when the player, holding the quest
/// with the goals of `done` counted, settles at the marker's centre in the zones the client
/// reports there.
fn counted_at(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  done done: List(Int),
  location location: Int,
  zones zones: List(Int),
) -> List(Int) {
  let settled =
    objective.settle(
      log: quest_support.logged(tables:, quest_id:, done:),
      tables:,
      items: [],
      materials: [],
      tradeskills: [],
      zones:,
      place: quest_plan_support.place_of(location),
      standing: fn() { [] },
      numbers: spawn_support.numbers,
      arrival_objectives: set.new(),
      scripts: objective.ScriptRows(
        ..objective.no_rows(),
        stored_places: stored_places(),
      ),
      held_objectives: set.new(),
      unix_ms:,
      now_ms: 0,
    )
  list.filter_map(settled.effects, fn(effect) {
    case effect {
      SendProgress(objective_index:, ..) -> Ok(objective_index)
      _ -> Error(Nil)
    }
  })
}

fn reported_at(location: Int) -> List(Int) {
  top_zone.chain_or_zone(
    tables: fixture_tables.shared(),
    world_zone_id: start_place.world_zone_id(quest_plan_support.place_of(
      location,
    )),
  )
}

// A guard: the zone walk counts these without a new rule.
pub fn a_landing_counts_the_zone_goal_of_its_pad_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // #(goal, its quest, the goals done before it, the landing)
  let rows = [
    #(7734, 4851, [], 16_000),
    #(8519, 5714, [0], 20_522),
    #(12_604, 6878, [0], 25_081),
    #(12_675, 6911, [], 25_764),
    #(12_714, 6969, [0, 1], 26_540),
    #(16_526, 8837, [], 38_356),
    #(16_217, 9011, [0, 1, 2], 38_357),
    #(16_578, 9091, [0, 1], 41_718),
  ]
  list.each(rows, fn(row) {
    let #(goal, quest_id, done, landing) = row
    assert list.contains(
      counted_at(
        tables:,
        quest_id:,
        done:,
        location: landing,
        zones: reported_at(landing),
      ),
      index_of(quest_id:, objective_id: goal),
    )
      as int.to_string(goal)
  })
}

pub fn a_place_goal_with_no_marker_counts_at_its_stored_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // #(goal, its quest, the goals done before it, the place)
  let rows = [
    #(8609, 5758, [0], 20_521),
    #(8489, 5693, [], 20_522),
    #(9088, 5992, [], 24_938),
    #(9092, 5992, [0, 1], 24_937),
    #(9093, 5993, [], 24_936),
    #(9097, 5993, [0, 1, 2], 24_935),
    #(12_615, 6882, [], 25_464),
    #(12_734, 6880, [], 25_459),
    #(12_734, 6880, [], 25_993),
  ]
  list.each(rows, fn(row) {
    let #(goal, quest_id, done, location) = row
    assert counted_at(tables:, quest_id:, done:, location:, zones: [])
      == [index_of(quest_id:, objective_id: goal)]
      as { int.to_string(goal) <> " at " <> int.to_string(location) }
  })
}

pub fn the_goal_on_a_pad_and_the_zone_goal_after_it_count_at_the_landing_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // #(the quest, the goals done before, the landing, the goal on the pad, the zone goal)
  let rows = [
    #(6970, [0], 26_552, 12_971, 12_769),
    #(6971, [], 26_555, 12_974, 12_982),
  ]
  list.each(rows, fn(row) {
    let #(quest_id, done, landing, on_pad, zone_goal) = row
    assert counted_at(
        tables:,
        quest_id:,
        done:,
        location: landing,
        zones: reported_at(landing),
      )
      == [
        index_of(quest_id:, objective_id: on_pad),
        index_of(quest_id:, objective_id: zone_goal),
      ]
      as int.to_string(quest_id)
  })
}

pub fn a_place_goal_does_not_count_at_another_goals_stored_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // 9092, open, at the landing of 9088's pad; 9088, open, at 9092's place.
  assert counted_at(
      tables:,
      quest_id: 5992,
      done: [0, 1],
      location: 24_938,
      zones: [],
    )
    == []
  assert counted_at(
      tables:,
      quest_id: 5992,
      done: [],
      location: 24_937,
      zones: [],
    )
    == []
}

pub fn the_goal_to_come_back_stays_closed_on_the_way_in_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  // 9092 while 9091 is open, and 9097 while the goals before it are.
  assert counted_at(
      tables:,
      quest_id: 5992,
      done: [0],
      location: 24_937,
      zones: [],
    )
    == []
  assert counted_at(
      tables:,
      quest_id: 5993,
      done: [0],
      location: 24_935,
      zones: [],
    )
    == []
}

pub fn a_goal_with_a_stored_place_is_not_unmarked_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let unmarked = fn(stored) {
    place_objective.unmarked(tables:, stored:)
    |> list.map(fn(row) { row.id })
  }
  assert list.contains(unmarked(dict.new()), 9088)
    as "the client gives 9088 no marker"
  assert !list.contains(unmarked(stored_places()), 9088)
}

pub fn a_stored_place_does_not_count_on_the_floors_above_it_test() -> Nil {
  use <- owned_test.run(30_000)
  // #(what, the goal, its place, metres above it, whether it counts)
  [
    #("the landing in Exo-Lab 79", 8489, 20_522, 0.0, True),
    #("the jump's end in its pad's height", 8489, 20_522, 7.9, True),
    #("the cave over the lab, -996.6", 8489, 20_522, 200.5, False),
    #("the hive entrance on the surface, -957", 8489, 20_522, 240.1, False),
    #("the ground over Exo-Lab 78, -920", 8609, 20_521, 163.9, False),
    #("the lab floor under a wing, -961.6", 12_734, 25_993, -110.0, False),
    // 12971's own marker is the pad's, and the client tests no height there.
    #("the goal's own marker", 12_971, 25_383, 200.0, True),
  ]
  |> list.each(fn(row) {
    let #(what, objective_id, location, above, counts) = row
    let centre = quest_plan_support.place_of(location)
    let assert Ok(place) =
      start_place.place(
        world_id: start_place.world_id(centre),
        world_zone_id: start_place.world_zone_id(centre),
        x: start_place.x(centre),
        y: start_place.y(centre) +. above,
        z: start_place.z(centre),
        facing: start_place.facing(centre),
      )
    assert place_objective.at_marker(
        tables: fixture_tables.shared(),
        stored: stored_places(),
        objective_id:,
        place:,
      )
      == counts
      as what
  })
}
