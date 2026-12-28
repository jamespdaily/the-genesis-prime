//// What the walk tests of a dungeon's or an expedition's event share: the run over a list of
//// stored units or over the stored rows of a world, the inputs of the one player and how a
//// goal stands in what that player was last told of it.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus,
}
import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon_event.{type Goal, DungeonEvent}
import genesis_prime/data/world/dungeon_rows.{Selected}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type Input, type State, UsedUnit} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/shared/public_event/news.{type News}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import support/content_support
import support/database_support
import support/fixture_tables
import support/owned_key
import support/public_event_support as news_of

/// The world's event run with these steps, and no other rule, over these stored units.
pub fn over_units(
  world_id world_id: Int,
  event_id event_id: Int,
  steps steps: List(List(Goal)),
  stored stored: List(target_group.Unit),
) -> State {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(
    key:,
    selected: Selected(dungeons: [], pads: [], events: [
      DungeonEvent(
        event_id: PublicEventId(event_id),
        steps:,
        bonus: [],
        timer: option.None,
        medals: option.None,
        held: [],
        doors: [],
        walks: [],
        windows: [],
        waits: [],
      ),
    ]),
  )
  let tables = table_store.with_content(tables: fixture_tables.shared(), key:)
  run_of(tables, world_id, stored)
}

/// The world's events over the stored spawns and dungeon rows of a migrated database, with
/// those units.
pub fn over_stored_rows(
  world_id world_id: Int,
) -> #(State, List(target_group.Unit)) {
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: fixture_tables.shared(),
    )
  let stored =
    content_support.units_of_world(
      rows: content_support.stored_spawns(database:),
      tables:,
      world_id:,
    )
  #(run_of(tables, world_id, stored), stored)
}

fn run_of(
  tables: table_store.Tables,
  world_id: Int,
  stored: List(target_group.Unit),
) -> State {
  events.new(
    tables:,
    events: public_event.of_world(tables:, world_id:),
    records: [],
    stored: news_of.stored(stored),
    found: set.new(),
  )
}

/// The first `count` stored units of these creatures, which the world must hold.
pub fn first(
  stored: List(target_group.Unit),
  creature_ids: List(Int),
  count: Int,
) -> List(target_group.Unit) {
  let found =
    list.filter(stored, fn(one) {
      list.contains(creature_ids, one.creature_id.value)
    })
    |> list.take(count)
  assert list.length(found) == count
    as { "stored units of " <> int.to_string(list.length(found)) }
  found
}

/// Each use of a unit of the list, each of another spawn.
pub fn uses(units: List(target_group.Unit), from spawn: Int) -> List(Input) {
  list.index_map(units, fn(unit, index) {
    UsedUnit(spawn: SpawnId(spawn + index), unit:, index:)
  })
}

/// How the goal stands in what player 1 was last told of it: its status and count.
pub fn stands(
  news: List(#(UnitAddress, News)),
  goal: Int,
) -> Result(#(PublicEventObjectiveStatus, Int), Nil) {
  news_of.told_of(news, 1, goal)
  |> list.last
  |> result.map(fn(one) { #(one.status, one.count) })
}
