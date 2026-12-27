//// The creatures a unit's picture shows facing each unit: faced unit id to the ids of the
//// creatures whose face is `Unit` of it (genesis_prime/shared/creature/creature_turn). The
//// picture's yaw pass reads it to resolve the creatures that face a unit when that unit moves
//// (genesis_prime/unit/sight/shown `with_resolved_ids`), besides the creature of its own news.
//// Time can also change a pose, and the index does not follow it: a creature that walks its own
//// path onto the point or unit it faces holds the yaw stamped at its own last news, the bearing
//// at the start of its walk, until its next face news. The pass that stamped every creature at
//// every event held the bearing of the leg before the arrival.
////
//// - A creature holds one key at most: the unit its face names. A face that is a point, a fixed
////   way, the spawn's facing or none holds no key.
//// - A key whose last creature left is dropped.
//// - A key stays when its unit is forgotten: the creatures still face it, and find its place when
////   it is shown again.

import genesis_prime/shared/creature/creature_turn.{type Face}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None, Some}
import gleam/result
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
  creature_id creature_id: Int,
  was was: Option(Face),
  now now: Option(Face),
) -> Facers {
  Facers(
    by_unit: facers.by_unit
    |> leaving(creature_id:, unit: faced_unit(face: was))
    |> joining(creature_id:, unit: faced_unit(face: now)),
  )
}

/// The ids of the creatures that face the unit, in no order.
pub fn facing(facers facers: Facers, unit_id unit_id: Int) -> List(Int) {
  dict.get(facers.by_unit, unit_id)
  |> result.map(set.to_list)
  |> result.unwrap([])
}

/// The unit a face names: only a face of a unit holds a key.
fn faced_unit(face face: Option(Face)) -> Option(Int) {
  case face {
    Some(creature_turn.Unit(unit_id:)) -> Some(unit_id)
    Some(creature_turn.Point(..))
    | Some(creature_turn.Fixed(..))
    | Some(creature_turn.Home(..))
    | Some(creature_turn.Spinning(..))
    | None -> None
  }
}

/// The index with the creature no longer under the unit, and the unit's key dropped when it was
/// the last.
fn leaving(
  by_unit by_unit: Dict(Int, Set(Int)),
  creature_id creature_id: Int,
  unit unit: Option(Int),
) -> Dict(Int, Set(Int)) {
  case unit {
    None -> by_unit
    Some(unit_id) ->
      case dict.get(by_unit, unit_id) {
        Error(Nil) -> by_unit
        Ok(creatures) -> {
          let left = set.delete(creatures, creature_id)
          case set.is_empty(left) {
            True -> dict.delete(by_unit, unit_id)
            False -> dict.insert(by_unit, unit_id, left)
          }
        }
      }
  }
}

/// The index with the creature under the unit.
fn joining(
  by_unit by_unit: Dict(Int, Set(Int)),
  creature_id creature_id: Int,
  unit unit: Option(Int),
) -> Dict(Int, Set(Int)) {
  case unit {
    None -> by_unit
    Some(unit_id) -> {
      let creatures = dict.get(by_unit, unit_id) |> result.unwrap(set.new())
      dict.insert(by_unit, unit_id, set.insert(creatures, creature_id))
    }
  }
}
