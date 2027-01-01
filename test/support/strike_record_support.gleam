//// The two records of a strike, `Offence` (what the attacker brings) and `Rolls` (the random
//// draws), as tests build them. A test states what it is about with a record update, and a
//// field it does not name takes the value here. No other test module builds either record
//// from nothing, so a new field gets its value for the tests here. Also the target's vitals
//// and the periodic damage of a planted cast, which more than one test module strikes with.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{
  type Blow, type Offence, type Rolls, Offence, Rolls,
}
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{Always}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/ticking

/// A strike with no blow, no chance of a critical hit and no strikethrough, at a player's base
/// critical severity of 1.5 (UnitProperty2 127).
pub const offence =
  Offence(
    blows: [],
    crit_chance: 0.0,
    crit_severity: 1.5,
    strikethrough: 0.0,
    multi_chance: 0.0,
    multi_size: 0.0,
  )

/// Every roll one half: a chance of one half or less does not come up.
pub const rolls = Rolls(crit: 0.5, deflect: 0.5, glance: 0.5, multi: 0.5)

/// `offence` with these blows: for a record update that names every other field, since the
/// compiler refuses an update that names them all.
pub fn striking(blows blows: List(Blow)) -> Offence {
  Offence(..offence, blows:)
}

/// Every roll at `roll`: the base for rolls that `rolls` is not.
pub fn every_roll(roll roll: Float) -> Rolls {
  Rolls(crit: roll, deflect: roll, glance: roll, multi: roll)
}

/// A target at `health` and `shield`, each its maximum.
pub fn vitals(health health: Int, shield shield: Int) -> damage.Vitals {
  damage.Vitals(health:, max_health: health, shield:, max_shield: shield)
}

/// One periodic damage row of an area: Magic, three ticks 2 seconds apart.
pub fn periodic() -> List(spell_area.TickingDamage) {
  [
    spell_area.TickingDamage(
      damage: spell_area.DamageEffect(
        effect_id: Spell4EffectsId(96_125),
        damage_type: 3,
        delay_ms: 0,
        phase_flags: -1,
        aim: spell_plan.AimsAtArea,
        formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
          damage.Parameter(kind: 10, value: 8.14),
        ]),
        threat_multiplier: 1.0,
        condition: Always,
        tag: spend.always,
      ),
      schedule: ticking.Schedule(
        delay_ms: 0,
        tick_ms: 2000,
        duration_ms: 6000,
        count: ticking.Ticks(3),
      ),
    ),
  ]
}
