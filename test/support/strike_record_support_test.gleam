//// The defaults of `strike_record_support`, checked where they are set.

import genesis_prime/data/message/combat_result
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{Blow, Defence, Offence, Worked}
import support/strike_record_support
import tools/owned_test

pub fn the_default_strike_lands_with_no_deflect_and_no_critical_hit_test() -> Nil {
  use <- owned_test.run(5000)
  // The hit rule: a strike is deflected, and a blow critical, when its roll is below the
  // chance (genesis_prime/shared/combat/hit). The target deflects on a roll below a half.
  // A blow of 18 leaves 34 of 52 health.
  let assert hit.Landed(descriptions: [struck], health:, ..) =
    hit.apply(
      target: damage.Vitals(
        health: 52,
        max_health: 52,
        shield: 0,
        max_shield: 0,
      ),
      absorbs: [],
      offence: Offence(..strike_record_support.offence, blows: [
        Blow(
          spell4_effects_id: 62_159,
          damage_type: 3,
          damage: Worked(18),
          delay_ms: 0,
          threat_multiplier: 1.0,
        ),
      ]),
      defence: Defence(..hit.unprotected, deflect_chance: 0.5),
      rolls: strike_record_support.rolls,
      least_health: 0,
    )
    as "the default strike lands"
  assert struck.damage.combat_result == combat_result.Hit
  assert health == 34
}
