//// How a strike's states meet a unit's Interrupt Armor: the rule a creature's side
//// (`genesis_prime/unit/creature/creature_control`) and a player's
//// (`genesis_prime/unit/life/player_life`) share. The client reads no Interrupt Armor before
//// a state (`UnitProperty2.InterruptArmor_Threshold`), so whether one lands is the server's
//// rule; a row's dataBits03 is the armor its state removes (`Spell4Effects.effectType.4`).

import genesis_prime/data/message/crowd_control_result.{type CrowdControlResult}
import genesis_prime/shared/creature/creature_combat.{type InterruptArmor}
import gleam/int
import gleam/list

/// What a strike's states come to on a unit's armor.
pub type Met {
  /// No armor is left: the states land.
  Lands
  /// The armor keeps every state of the strike off: `left` is the armor after, and `lines`
  /// says of each state, in order, what it took and how the combat log names that
  /// (`opcode.0x247.cc_state`).
  Blocks(left: Int, lines: List(Line))
}

pub type Line {
  Line(points: Int, result: CrowdControlResult)
}

/// The states of one strike, each removing its `points`, on a unit whose armor is `current`
/// of `maximum`. Guesses: the armor is met once for the whole strike, before a point is
/// taken, so no state lands while any is left, also when the points are more than it; each
/// state takes its points from what is left; a state that takes nothing is blocked.
pub fn met(
  maximum maximum: InterruptArmor,
  current current: Int,
  points points: List(Int),
) -> Met {
  case maximum {
    creature_combat.NoArmor -> Lands
    creature_combat.InfiniteArmor ->
      Blocks(
        left: current,
        lines: list.map(points, fn(_) {
          Line(
            points: 0,
            result: crowd_control_result.TargetInfiniteInterruptArmor,
          )
        }),
      )
    creature_combat.Armor(..) if current <= 0 -> Lands
    creature_combat.Armor(..) -> {
      let #(left, lines) =
        list.map_fold(over: points, from: current, with: fn(left, asked) {
          case int.min(asked, left) {
            0 -> #(
              left,
              Line(
                points: 0,
                result: crowd_control_result.TargetInterruptArmorBlocked,
              ),
            )
            taken -> #(
              left - taken,
              Line(
                points: taken,
                result: crowd_control_result.TargetInterruptArmorReduced,
              ),
            )
          }
        })
      Blocks(left:, lines:)
    }
  }
}
