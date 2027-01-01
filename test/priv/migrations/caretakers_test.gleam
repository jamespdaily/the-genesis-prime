//// The Caretakers of Augment Facility X426 (quests 5823 to 5827, Whitevale) and the place
//// that counts Deepfreeze Containment, as the migrations store them. Expected values come
//// from these places.
//// - Creature2 26054, 26056, 26058, 26059 and 26060: the Caretakers. 26054 stands from the
////   world database (its spawn 25456); each of the others has its stand at a WorldLocation2
////   place (19460 to 19463).
//// - `Creature2.prerequisiteIdVisibility`: Prerequisite 8861 to 8864, each met by the panel
////   goal of the quest before (type 68) or by that quest being achieved or completed (type
////   6).
//// - QuestObjective 13147, a type 22 goal at WorldLocation2 27002, radius 1, inside a closed
////   dome; WorldLocation2 19382 has the same middle and a radius of 50.

import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/data/world/start_place
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/visibility
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import shared/quest/prerequisite_support
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/place_support
import support/quest_support
import tools/owned_test
import unitest

/// The stands the migrations and the place files store, the world database's not among them.
fn stored_stands() -> List(Row) {
  content_support.stored_spawns(
    database: database_support.new_database_with_places(
      on: database_support.shared(),
    ),
  )
}

fn stands_of(rows: List(Row), creature: Int) -> List(Row) {
  list.filter(rows, fn(row) { row.creature_id == creature })
}

/// Each Caretaker with a stored stand, and its WorldLocation2 place.
const stored_caretakers = [
  #(26_056, 19_460),
  #(26_058, 19_461),
  #(26_059, 19_462),
  #(26_060, 19_463),
]

const first_caretaker = 26_054

/// Where the world database stands 26054 (its spawn 25456).
const first_place = #(2443.707, -1036.674, 426.5148)

pub fn each_caretaker_stands_once_at_its_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  // A test's database lacks the world database, so its stand of the first Caretaker is put
  // in here: without it the receiver rule would stand a second creature for its quests.
  let world_row =
    spawn.Row(
      ..collect.stored(
        tables:,
        id: 1,
        creature_id: first_caretaker,
        world_id: 51,
      ),
      x: first_place.0,
      y: first_place.1,
      z: first_place.2,
    )
  let stored = [world_row, ..stored_stands()]
  let rows =
    list.append(
      stored,
      objective_spawn.rows_of(collect.placed_over(tables:, stored:)),
    )
  let stands_once = fn(creature, x, y, z) {
    let name = "Creature2 " <> int.to_string(creature)
    let assert [stand] = stands_of(rows, creature) as { name <> " stands once" }
    assert stand.world_id == 51 as name
    assert collect.close(stand.x, x) as { name <> ", x" }
    assert collect.close(stand.y, y) as { name <> ", y" }
    assert collect.close(stand.z, z) as { name <> ", z" }
    stand
  }
  stands_once(first_caretaker, first_place.0, first_place.1, first_place.2)
  list.each(stored_caretakers, fn(one) {
    let #(creature, location) = one
    let marker = collect.circle_of(tables:, circle_id: location)
    let stand =
      stands_once(
        creature,
        marker.position0,
        marker.position1,
        marker.position2,
      )
    let facing =
      start_place.facing_of_quaternion(
        x: marker.facing0,
        y: marker.facing1,
        z: marker.facing2,
        w: marker.facing3,
      )
    assert float.loosely_equals(
      stand.rotation_x,
      facing.yaw,
      tolerating: 0.00001,
    )
      as { "the marker's facing, Creature2 " <> int.to_string(creature) }
    assert stand.area_id == marker.world_zone_id
  })
}

/// Whether the player who holds this log is shown the creature.
fn shown(creature_id: Int, log: QuestLog) -> Bool {
  let tables = character_tables.shared()
  let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
    as "the fixture holds the Caretaker"
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(creature.prerequisite_id_visibility),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the fixture holds the visibility prerequisite"
  let subject =
    prerequisite.Subject(
      ..prerequisite_support.holding(held: [], second_unit: option.None),
      quests: option.Some(quest_log.view(log:)),
    )
  visibility.hidden([gate], subject) == set.new()
}

pub fn a_caretaker_is_shown_only_after_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let stored = stored_stands()
  // #(the Caretaker, the quest before it, that quest's goals before the panel's, with it)
  list.each(
    [
      #(26_056, 5823, [0], [0, 1]),
      #(26_058, 5824, [0], [0, 1]),
      #(26_059, 5825, [0], [0, 1]),
      #(26_060, 5826, [0, 1], [0, 1, 2]),
    ],
    fn(row) {
      let #(creature, quest_id, before, after) = row
      let name = "Creature2 " <> int.to_string(creature)
      let assert [stand] = stands_of(stored, creature)
        as { name <> " has a stored stand" }
      let logged = fn(done) { quest_support.logged(tables:, quest_id:, done:) }
      assert !shown(stand.creature_id, quest_support.log_of(rows: []))
        as { name <> " is hidden with no quest" }
      assert !shown(stand.creature_id, logged(before))
        as { name <> " is hidden before the panel is used" }
      assert shown(stand.creature_id, logged(after))
        as { name <> " is shown once the panel is used" }
      assert shown(
        stand.creature_id,
        quest_support.log_of(rows: [
          quest_support.completed(quest_id:, at: 1000),
        ]),
      )
        as { name <> " is shown once the quest is completed" }
    },
  )
}

pub fn deepfreeze_containment_counts_outside_the_dome_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_place_goal_marker.rows(content_support.connect(database:))
    as "the stored places read"
  let assert Ok(stored) =
    place_goal_marker.select(rows:, tables:, exit_goals: set.new())
    as "the load takes every stored place"
  let middle = collect.circle_of(tables:, circle_id: 27_002)
  // #(who stands there, metres from the middle, whether the goal counts)
  list.each(
    [
      #("where bezgelor's report stood", 39.0, True),
      #("past the wider circle", 60.0, False),
      #("at the marker itself", 0.0, True),
    ],
    fn(row) {
      let #(name, metres, counts) = row
      let place =
        place_support.at(
          world_id: middle.world_id,
          world_zone_id: middle.world_zone_id,
          x: middle.position0 +. metres,
          y: middle.position1,
          z: middle.position2,
        )
      assert place_objective.at_marker(
          tables:,
          stored:,
          objective_id: 13_147,
          place:,
        )
        == counts
        as name
    },
  )
}
