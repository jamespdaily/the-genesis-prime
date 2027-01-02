//// The five energy shards of Wilderrun over this server's stored places and the client's
//// whole tables. Expected values come from these places.
//// - `support/touch_support`: quest 7759, Creature2 58900 and its five stored spawns.
//// - Prerequisite 28688, the shard's visibility: its one condition the server reads is
////   type 43, comparison 1, quest 7759 slot 1, so the client is shown a shard only while
////   that goal is open; slot 1 opens when the charger of slot 0 is pressed.

import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/visibility
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/client_tables
import support/database_support
import support/game_connection_support as connection_support
import support/quest_support
import support/touch_support
import support/whole_data
import tools/owned_test
import unitest

/// Whether the shard's prerequisite hides it from a level 40 character with these quest rows.
fn hidden(tables: table_store.Tables, quests: List(QuestRow)) -> Bool {
  let gate = PrerequisiteId(28_688)
  let assert Ok(loaded) =
    prerequisite.load(id: gate, lookups: prerequisite.lookups_of(tables:))
    as "the client's rows hold the prerequisite"
  visibility.hidden_at_entry(
    gates: [visibility.of_no_unit(loaded)],
    tables:,
    character: store.Character(
      ..connection_support.world_character(),
      level: 40,
    ),
    place: touch_support.beside(dx: 0.0, dz: 0.0),
    quests: quest_support.view_of(quests),
    health: None,
    open_sets: [],
  )
  |> set.contains(visibility.EveryUnit(gate))
}

/// Quest 7759 accepted with this progress and these objectives done.
fn held(progress: List(Int), done_mask: Int) -> List(QuestRow) {
  [
    quest_support.active(
      quest_id: touch_support.quest,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask:,
      progress:,
    ),
  ]
}

pub fn the_five_shards_start_and_show_only_while_their_goal_is_open_test() -> Nil {
  // deadline: the place files and the whole client tables
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let tables = client_tables.with_content_tables()
  let started = touch_support.started(database:, tables:)
  assert list.map(started, fn(one: creature_spawn.Spawn) { one.visibility })
    == list.repeat(Some(visibility.EveryUnit(PrerequisiteId(28_688))), 5)
    as "the five stored shards, each shown by its prerequisite"

  assert hidden(tables, []) as "without the quest"
  assert hidden(tables, held([0, 0, 0], 0)) as "before the charger is pressed"
  assert !hidden(tables, held([1, 0, 0], 1)) as "while the goal is open"
  assert hidden(tables, held([1, 5, 3], 7)) as "when the five are counted"
}
