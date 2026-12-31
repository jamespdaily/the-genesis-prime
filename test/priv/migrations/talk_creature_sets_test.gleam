//// The Calmwater chanters of the talk-sets migration and the content load's start of them.
//// Expected values come from these places.
//// - Jabbithole's pages `calmwater-lightning-chanter-2` (captured 2016-07-15) and
////   `calmwater-lightningchanter-2` (2017-06-14): three chanters of the Calmwater ritual at
////   x and z (2724, 1177), (2714, 1184) and (2734, 1183).
//// - Creature2 34846 (factionId 325), QuestObjective 8895 (world 51, TargetGroup 2787, set
////   word 25575, count 3).

import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set
import gleam/float
import gleam/int
import gleam/list
import shared/creature/spawn_support
import support/character_tables
import support/content_support
import support/database_support
import tools/owned_test

const chanter = 34_846

pub fn the_chanters_stand_at_the_places_of_the_retail_pages_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.creature_id == chanter })
  assert list.map(rows, fn(row) {
      #(row.world_id, float.truncate(row.x), float.truncate(row.z))
    })
    |> list.sort(fn(a, b) { int.compare(a.1, b.1) })
    == [#(51, 2714, 1184), #(51, 2724, 1177), #(51, 2734, 1183)]
    as "one chanter at each of the pages' three places"

  // The content load starts all three, each with the set and a checklist index of its own.
  let tables = character_tables.content_tables()
  let assert Ok(set_rows) =
    content_creature_set.rows(db: content_support.connect(database:))
    as "the query ran"
  let started =
    spawn_support.started_in_world(
      world_id: 51,
      tables:,
      rows:,
      kinds: spawn_support.kinds(),
      sets: creature_set.taken_of(rows: set_rows, tables:),
    )
  assert list.map(started, fn(spawn) { spawn.set_id })
    == [25_575, 25_575, 25_575]
    as "three chanters start, each with the set of TargetGroup 2787"
  assert list.map(started, fn(spawn) { spawn.checklist_index })
    |> list.sort(int.compare)
    == [0, 1, 2]
    as "each with a bit of the goal's checklist"
}
