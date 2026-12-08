//// The data the row bot plays by besides its connection (`row_data`). The expected values
//// are the loaded values themselves: the places and creatures of a world are the places
//// and creatures of the spawns and static objects it holds, and the plan's sources are the
//// tables, landings, kinds and scripts the settings hold.

import bots/row_data
import genesis_prime/character/quest/objective
import genesis_prime/connection/state as connection_state
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{StaticObject}
import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/list
import gleam/option
import gleam/set
import pog
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/login_support
import support/place_support
import support/tutorial_bot_support
import tools/owned_test
import unit/movement/projector_support

/// A place in World 3460's Warfare Woods at the point.
fn at(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: spawn_support.warfare_woods,
    x:,
    y:,
    z:,
  )
}

pub fn the_shared_places_join_spawn_rows_and_static_objects_by_creature_test() -> Nil {
  use <- owned_test.run(5000)
  let beast = 73_464
  let holoring = 73_416
  let first = at(x: 10.0, y: 1.0, z: 2.0)
  let second = at(x: 20.0, y: 3.0, z: 4.0)
  let third = at(x: 30.0, y: 5.0, z: 6.0)

  // A creature with two spawns: its places list both.
  let two_spawns =
    spawn.world_spawns(
      spawns: [
        spawn_support.beast_at(number: 1, place: first),
        spawn_support.beast_at(number: 2, place: second),
      ],
      objects: [],
    )
  assert row_data.creatures_of(world: two_spawns) == set.from_list([beast])
    as "the creatures of a world with two spawns of one creature are that creature"
  let assert Ok(beast_places) =
    dict.get(row_data.places_of(world: two_spawns), beast)
    as "the places hold the creature of the two spawns"
  assert list.sort(beast_places, fn(left, right) {
      float.compare(left.0, right.0)
    })
    == [#(10.0, 1.0, 2.0), #(20.0, 3.0, 4.0)]
    as "the places of a creature with two spawns list both"
  assert dict.size(row_data.places_of(world: two_spawns)) == 1
    as "the places of two spawns of one creature hold no other creature"

  // A creature with a spawn and a static object: its places join them, the spawn's first.
  let spawn_and_object =
    spawn.world_spawns(
      spawns: [spawn_support.beast_at(number: 1, place: first)],
      objects: [
        StaticObject(
          ..spawn_support.holoring(number: 3, place: second),
          creature_id: Creature2Id(beast),
        ),
        spawn_support.holoring(number: 4, place: third),
      ],
    )
  assert row_data.creatures_of(world: spawn_and_object)
    == set.from_list([beast, holoring])
    as "the creatures of a world hold the creatures of its spawns and of its static objects"
  let places = row_data.places_of(world: spawn_and_object)
  assert dict.get(places, beast) == Ok([#(10.0, 1.0, 2.0), #(20.0, 3.0, 4.0)])
    as "a creature's spawn and static object join in its places, the spawn's first"
  assert dict.get(places, holoring) == Ok([#(30.0, 5.0, 6.0)])
    as "a creature with a static object alone has that object's place"

  // A world with no spawns: no creature, no place.
  assert row_data.creatures_of(world: spawn.no_spawns()) == set.new()
    as "a world with no spawns holds no creature"
  assert row_data.places_of(world: spawn.no_spawns()) == dict.new()
    as "a world with no spawns holds no place"
}

pub fn the_shared_sources_hold_the_tables_landings_kinds_and_scripts_of_the_given_settings_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let veteran_landing =
    tutorial_bot_support.veteran_landing_of(tables:, creation_id: 477)
  // Settings whose sets differ, so a field read from another one's place is told apart.
  let scripts =
    objective.ScriptRows(
      kills: set.from_list([1]),
      clicks: set.from_list([2]),
      tools: set.from_list([3]),
      virtual_panes: set.from_list([4]),
    )
  let served =
    login_support.settings(
      pool: pog.default_config(process.new_name("pool")),
      time: driven_time.new(),
    )
  let settings =
    server.Settings(
      ..served,
      game: server.Served(
        ..served.game,
        settings: connection_state.Settings(
          ..served.game.settings,
          projector_landings: projector_support.landings(),
          arrival_objectives: set.from_list([21_325]),
          held_objectives: set.from_list([21_356]),
          script_rows: scripts,
        ),
      ),
    )

  let sources = row_data.sources(tables:, settings:, veteran_landing:)

  assert sources.tables == tables as "the sources hold the tables given"
  assert sources.landings == projector_support.landings()
    as "the sources hold the projector landings of the settings"
  assert sources.kinds == content_creature_kind.kinds(settings.world.spawns)
    as "the sources hold the creature kinds the settings' content loaded"
  assert sources.veteran_landing == veteran_landing
    as "the sources hold the Veteran landing given"
  assert sources.zone_family == option.None
    as "the sources hold no starting zone's family: the caller that goes on past the landing sets it"
  assert sources.scripts.arrivals == set.from_list([21_325])
    as "the sources' arrival scripts are the settings' arrival objectives"
  assert sources.scripts.held == set.from_list([21_356])
    as "the sources' held scripts are the settings' held objectives"
  assert sources.scripts.rows == scripts
    as "the sources' script rows are the settings' script rows"
}
