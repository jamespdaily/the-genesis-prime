//// The data the row bot plays by besides its connection and its clock: the places and
//// creatures of the spawns a world loaded, and what the plan reads of the tables and the
//// server's settings. It lives in `dev/` so the measure's test, the real-start node and the
//// tutorial bot's tests, and a `gleam run` tool, build the same values from the same
//// loaded settings instead of each writing its own.

import bots/quest_plan
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import gleam/dict.{type Dict}
import gleam/set.{type Set}

/// What the tutorial bot plans its quests from on this server: the tables, the projector
/// landings the server serves and the creature kinds it loaded (the turrets' guards).
pub fn sources(
  tables _tables: table_store.Tables,
  settings _settings: server.Settings,
  veteran_landing _veteran_landing: Place,
) -> quest_plan.Sources {
  panic as "the sources are not built yet"
}

/// The Creature2 ids of the spawns a world holds: its creatures and its static objects.
pub fn creatures_of(world _world: WorldSpawns) -> Set(Int) {
  set.new()
}

/// Where the spawns of a world stand, by creature: the places of its creatures and of its
/// static objects.
pub fn places_of(
  world _world: WorldSpawns,
) -> Dict(Int, List(#(Float, Float, Float))) {
  dict.new()
}
