//// The records a 0x7f4 go and a 0x262 cast entry share: a unit's target info and each
//// effect info on it. The go (`unit/cast/frame`), a creature's applied effects and a
//// unit's cast list (`shared/unit/unit_casts`) build them here, so the three write the same
//// bytes for the same fields. This module imports only message records, so each of
//// them can import it.

import genesis_prime/data/message/combat_result.{type CombatResult}
import genesis_prime/data/message/spell_effect_bit.{SpellEffectBit}
import genesis_prime/data/message/spell_effect_info.{
  type SpellEffectInfo, SpellEffectInfo,
}
import genesis_prime/data/message/spell_effect_result.{type SpellEffectResult}
import genesis_prime/data/message/spell_target_info.{
  type SpellTargetInfo, SpellTargetInfo,
}
import gleam/int
import gleam/list
import gleam/set.{type Set}

/// The one target flag the client reads (`opcode.0x7f4.target_flags`): the unit is one the
/// cast's each-target visuals and telegraphs belong to.
const area_flag = 4

/// One unit's target info: its place in the list, the cast's count on it, the combat result
/// and its target flags, `area_flag` or 0. A unit is marked in either of two cases:
/// - `in_area`: the area of a player's go or of a bot's pulse chose it, whether or not the go
///   lists an effect on it. The client's test reads no effect count (`0x140541130`); what the
///   retail server sent for a unit with none is a guess.
/// - One of the `effects` is of a row in `area_effects`, the rows of the cast's spell aimed
///   at the area (`spell_plan.area_effects`). This marks the units of a creature's go and of
///   a bot's blow, which pass no chosen ids, and in a player's go the primary target the
///   strike appends outside the area when an area row reaches it.
///
/// Guesses: that a unit reached by both an area row and a row at it alone is marked; that a
/// caster a row of targetFlags 5 or 7 names is marked though only the caster half of its aim
/// reached it; and that a caster the area did not choose, reached only by its own rows, is
/// not.
pub fn target(
  index index: Int,
  unit_id unit_id: Int,
  instance_count instance_count: Int,
  combat_result combat_result: CombatResult,
  effects effects: List(SpellEffectInfo),
  in_area in_area: Bool,
  area_effects area_effects: Set(Int),
) -> SpellTargetInfo {
  SpellTargetInfo(
    unit_id:,
    index:,
    flags: case
      in_area
      || list.any(effects, fn(effect) {
        set.contains(area_effects, effect.spell4_effects_id)
      })
    {
      True -> area_flag
      False -> 0
    },
    instance_count:,
    combat_result:,
    effects:,
  )
}

/// One effect info: the Spell4Effects id, its instance id, the delay still to run
/// and the lifetime (`opcode.0x7f4.effect_delay`, `opcode.0x7f4.effect_time`).
pub fn effect(
  effect_id effect_id: Int,
  instance_id instance_id: Int,
  delay_ms delay_ms: Int,
  lifetime_ms lifetime_ms: Int,
  result result: SpellEffectResult,
) -> SpellEffectInfo {
  SpellEffectInfo(
    spell4_effects_id: effect_id,
    instance_id:,
    delay_ms:,
    lifetime_ms:,
    result:,
  )
}

/// The delay an effect info tells for an effect whose delay still to run is `delay_ms`, on
/// a node whose effects have the delays `node_delays_ms` and that holds an effect lasting
/// until removed or not. The client builds no buff for a node whose earliest start (its
/// smallest delay) plus longest lifetime is 0 in 32 bits, and an effect that lasts until
/// removed has all bits as its lifetime, so when the node's smallest delay is 1 and it holds
/// one, a delay of 1 is told as 2. A node with an effect at delay 0 sums to all bits and
/// every delay is told as it is (`opcode.0x7f4.first_start`).
pub fn told_delay_ms(
  delay_ms delay_ms: Int,
  node_delays_ms node_delays_ms: List(Int),
  holds_until_removed holds_until_removed: Bool,
) -> Int {
  case delay_ms, holds_until_removed, list.reduce(node_delays_ms, int.min) {
    1, True, Ok(1) -> 2
    _, _, _ -> delay_ms
  }
}

/// The result of an effect that tells no value: the bit whose meaning the client's
/// reader does not use.
pub fn bit() -> SpellEffectResult {
  spell_effect_result.Bit(SpellEffectBit(unread_2: 0))
}
