//// The effects and rows the sitting bot's rules for the combat sitting's checks read,
//// built as the tests of those rules feed them (`bots/sitting_bot/effects`).

import bots/sitting_bot/effects.{type Effect, type Row}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type

/// The start of cast `cast_id` of Spell4 `spell4_id` by the unit `caster_unit_id`.
pub fn cast_started(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  caster_unit_id caster_unit_id: Int,
) -> Effect {
  effects.CastStarted(
    cast_id:,
    spell4_id:,
    root_spell4_id: spell4_id,
    parent_spell4_id: 0,
    caster_unit_id:,
  )
}

/// The go of cast `cast_id` of Spell4 `spell4_id` with the rows it lands, each under the
/// unit it lands on.
pub fn cast_went(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  rows rows: List(#(Int, List(Row))),
) -> Effect {
  effects.CastWent(cast_id:, spell4_id:, phase: 0, rows:)
}

/// One Tech hit as a go's row, the kind the bot reads from a creature's strike.
pub fn hit(
  amount amount: Int,
  overkill overkill: Int,
  absorbed absorbed: Int,
  shield_absorbed shield_absorbed: Int,
) -> Row {
  effects.Described(
    effect_id: 1,
    damage_type: damage_type.Tech,
    amount:,
    overkill:,
    absorbed:,
    shield_absorbed:,
    combat_result: combat_result.to_value(combat_result.Hit),
  )
}
