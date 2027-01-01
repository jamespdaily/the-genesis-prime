//// What the bot kills before a press that a fight refuses. Some activate spells ask for a
//// caster out of combat (`quest_plan.activation_needs_calm_caster`; 0x7fc, result 59,
//// Caster_CannotBeInCombat), and enemies stand beside some of their units, so the bot goes to
//// the unit and ends the fight there first.
////
//// ```
//// beside the unit ─▶ own unit in a fight? ─ no ─▶ press
////                      └ yes ─▶ a hostile unit in a fight: kill one of its creature, look again
////                               none: wait
//// ```
////
//// - A unit is in a fight by its last 0x89a (`opcode.0x89a`).

import genesis_prime/shared/creature/creature_route
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What the bot does before it presses.
pub type Before {
  /// The bot's unit is in no fight.
  Press
  /// A unit of this creature fights: one of it is killed first.
  Kill(creature: Int)
  /// The bot's unit is in a fight and no hostile unit is in one: it waits.
  Wait
}

/// The step before a press: of the living `hostiles`, each with its place, a unit of the one
/// in a fight nearest `from` is killed. A unit of a `pressed` creature is never killed, since
/// the press needs it.
pub fn before(
  own own: Int,
  fighting fighting: Set(Int),
  hostiles hostiles: List(#(Int, #(Float, Float, Float))),
  creatures creatures: Dict(Int, Int),
  pressed pressed: List(Int),
  from from: #(Float, Float, Float),
) -> Before {
  use <- bool.guard(when: !set.contains(fighting, own), return: Press)
  let nearest_first =
    list.sort(hostiles, fn(left, right) {
      float.compare(
        creature_route.distance(from, left.1),
        creature_route.distance(from, right.1),
      )
    })
  let foe =
    list.find_map(nearest_first, fn(unit) {
      use <- bool.guard(
        when: !set.contains(fighting, unit.0),
        return: Error(Nil),
      )
      use creature <- result.try(dict.get(creatures, unit.0))
      case list.contains(pressed, creature) {
        True -> Error(Nil)
        False -> Ok(creature)
      }
    })
  case foe {
    Ok(creature) -> Kill(creature:)
    Error(Nil) -> Wait
  }
}
