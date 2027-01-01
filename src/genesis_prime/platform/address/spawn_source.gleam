//// Where a started creature's spawn comes from: the server's stored spawn table,
//// or a run-only spawn that a development command made for one run of a map
//// (genesis_prime/character/chat/dev_command). A leaf module: a creature's start
//// (genesis_prime/platform/step/step `CreatureStart`) names its source here, and
//// genesis_prime/shared/creature/spawn, which cannot be imported by the step module
//// (it reaches the step module through the creature's strike rule), builds the
//// spawn of either.
////
//// ```
//// stored   Stored(id)          ─▶ the creature start reads the world's term: by_id(id)
//// run-only RunOnly(summoned)   ─▶ the creature start builds it again with the world's
////                                 SummonChecks (genesis_prime/shared/creature/spawn `summoned`),
////                                 as the map did when it answered the summon
//// of event OfEvent(summoned,   ─▶ the same, by `spawn.brought`, as the map did when the Soldier event
////          duty)                  brought it
//// ```
////
//// - **A run-only spawn id is negative**, counting down from -1. A stored spawn's
////   id is an identity value above 0 (migration 0008's `spawn_id_is_positive`),
////   and a map's sweep timer is 0, so no run-only id is ever a stored id, a timer
////   or 0. A server choice: a run-only spawn is a test creature, an event's creature,
////   a decor's prop or a duel's flag, which no spawn row names, so it takes an id no stored
////   spawn can hold. A static object with a run-only id is a prop or a flag, whose use counts
////   for nothing, which genesis_prime/unit/spell/casting `spawned_unit` relies on.
//// - **A run-only spawn is not saved.** A map that ends or restarts loses its run
////   spawns with the rest of its state.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import gleam/option.{type Option}

/// What a run-only spawn is made from: a creature, the level it stands at if the
/// summon named one (else its own minLevel), and the place it stands at, as the
/// player who summoned it stands (position and facing). Its display,
/// outfit and factions are worked out from the creature's Creature2 row
/// (genesis_prime/shared/creature/spawn `summoned`), so the same value gives the same
/// spawn in the map and in the creature's start.
pub type Summoned {
  Summoned(
    id: SpawnId,
    creature_id: Creature2Id,
    level: Option(Int),
    place: Place,
  )
}

/// What a creature that a Soldier event brings is there for.
pub type Duty {
  /// It attacks the event's participants, or the units they defend.
  Attacker
  /// The participants defend it: it fights no one, and it starts at `health_share` of its
  /// health.
  Defended(health_share: Float)
}

/// The spawn a creature is started at.
pub type SpawnSource {
  /// A row of the stored spawn table, by its id.
  Stored(id: SpawnId)
  /// A spawn made for this run of the map only.
  RunOnly(summoned: Summoned)
  /// A spawn that a Soldier event brought for this run of the map only. A public event's is
  /// `RunOnly`.
  OfEvent(summoned: Summoned, duty: Duty)
}

/// The id of the first run-only spawn of a map's run.
pub const first_run_only_id = SpawnId(-1)

/// The run-only id after `id`: one lower, so it is never a stored id.
pub fn run_only_id_after(id id: SpawnId) -> SpawnId {
  let SpawnId(number) = id
  SpawnId(number - 1)
}

/// Whether the id is a run-only id: below 0, as `first_run_only_id` and
/// `run_only_id_after` count.
pub fn is_run_only_id(id id: SpawnId) -> Bool {
  let SpawnId(number) = id
  number < 0
}

/// Whether the spawn was made for this run only, so its creature does not
/// respawn after it dies.
pub fn is_run_only(source source: SpawnSource) -> Bool {
  case source {
    Stored(..) -> False
    RunOnly(..) | OfEvent(..) -> True
  }
}

/// The id of the source's spawn.
pub fn id(source source: SpawnSource) -> SpawnId {
  case source {
    Stored(id:) -> id
    RunOnly(summoned:) | OfEvent(summoned:, ..) -> summoned.id
  }
}
