//// The creatures a unit's picture shows facing each unit: faced unit id to the ids of the
//// creatures whose face is `Unit` of it (genesis_prime/shared/creature/creature_turn). The
//// picture's yaw pass reads it to resolve only the creatures an event can change
//// (genesis_prime/unit/sight/shown `with_resolved_ids`).
////
//// - A creature holds one key at most: the unit its face names. A face that is a point, a fixed
////   way, the spawn's facing or none holds no key.
//// - A key whose last creature left is dropped.
//// - A key stays when its unit is forgotten: the creatures still face it, and find its place when
////   it is shown again.

import genesis_prime/shared/creature/creature_turn.{type Face}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// The creatures facing each unit.
pub opaque type Facers {
  Facers(by_unit: Dict(Int, Set(Int)))
}

/// No creature faces a unit.
pub fn new() -> Facers {
  Facers(by_unit: dict.new())
}

/// The index after the creature `creature_id` changed its face from `was` to `now`.
pub fn changed(
  facers facers: Facers,
  creature_id _creature_id: Int,
  was _was: Option(Face),
  now _now: Option(Face),
) -> Facers {
  facers
}

/// The ids of the creatures that face the unit, in no order.
pub fn facing(facers _facers: Facers, unit_id _unit_id: Int) -> List(Int) {
  []
}
