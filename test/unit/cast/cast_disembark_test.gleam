//// The cast rule for a Disembark effect (`Spell4Effects.effectType.132`): its target gets off
//// its ride. Spell4 60333, a riding licence item's spell, holds Spell4Effects 194723, a
//// Disembark row aimed at the primary target, which an item's cast makes the caster.

import genesis_prime/shared/spell/ride
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type State} as cast_state
import gleam/list
import gleam/option.{None}
import support/ride_support
import tools/owned_test
import unit/cast/cast_support as support

/// The tests' player once it has cast the spell with the Disembark row, and whether that cast
/// took a ride from it.
fn disembarked(state state: State) -> #(State, Bool) {
  let #(state, effects) =
    cast.level_up_started(
      cast: state,
      caster: support.caster(),
      spell: ride_support.instant(spell4_id: 60_333),
      now: support.at(ms: 2000),
    )
  let #(state, effects) =
    support.answered_with_no_targets(state:, effects:, at: 2000)
  #(
    state,
    list.any(effects, fn(effect) {
      case effect {
        cast_state.RideLeft(..) -> True
        _ -> False
      }
    }),
  )
}

pub fn a_disembark_effect_takes_its_target_off_test() -> Nil {
  use <- owned_test.run(60_000)
  let riding =
    ride_support.started(
      state: cast_state.new(),
      spell: ride_support.instant(spell4_id: ride_support.ground_spell),
      at: 1000,
    )
  assert ride.riding(state: riding.ride) != None as "the caster rides"
  let #(after, left) = disembarked(state: riding)
  assert left as "the rider is put back and its mount taken away"
  assert ride.riding(state: after.ride) == None
  let #(on_foot, left) = disembarked(state: cast_state.new())
  assert !left && ride.riding(state: on_foot.ride) == None
    as "a player on foot stays as it is"
}
