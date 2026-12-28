//// The ways of the walkers of the dungeons' events, built at the load.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/spawn.{type WalkLeg, type WorldSpawns}

/// The legs of a walk of these parts from `from`.
pub fn legs(
  tables _tables: Tables,
  from _from: Place,
  parts _parts: List(dungeon_event.Part),
) -> Result(List(WalkLeg), List(Refusal)) {
  Ok([])
}

/// The spawns of the world with the walks of its dungeon events' walkers.
pub fn added(
  tables _tables: Tables,
  world_id _world_id: Int,
  spawns spawns: WorldSpawns,
) -> Result(WorldSpawns, List(Refusal)) {
  Ok(spawns)
}
