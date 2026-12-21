//// What the unit tells the character's rules of what controls the player's own unit
//// (genesis_prime/unit/state `own_control`). Expected values come from these places.
//// - The client moves the unit itself once it has finished loading the world
////   (`opcode.0x14e`, `unit.0xd50`): the readiness `ClientReady` and no other.
//// - A crowd control state the unit holds is one the cast rule keeps in `cast.restrictions`,
////   one for each effect (genesis_prime/unit/cast/control `restrictions_numbered`).
//// - A state a creature's strike put on the player is held too, whoever cast it: the client's
////   sit request (0x1403a0f80) is refused by `UnitHasCCStateFlag02` (0x14045e630), which
////   reads the states on the unit without asking their source.

import genesis_prime/data/message/crowd_control_state.{Root, Stun}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/combat/strike_tell.{ControlTell}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_facts.{OwnControl}
import genesis_prime/shared/unit/unit_properties.{Source}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/player_control
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import root/unit_take_support
import support/properties_support
import tools/owned_test

fn holding(
  unit unit: unit_state.State,
  held held: List(#(Int, crowd_control_state.CrowdControlState)),
) -> unit_state.State {
  unit_state.State(
    ..unit,
    cast: cast_state.State(
      ..unit.cast,
      restrictions: dict.from_list(
        list.map(held, fn(one) {
          #(
            Source(cast_id: one.0, effect_id: Spell4EffectsId(one.0)),
            cast_state.HeldRestriction(state: one.1, instance_id: one.0),
          )
        }),
      ),
    ),
  )
}

pub fn the_client_moves_the_unit_once_it_is_ready_test() -> Nil {
  use <- owned_test.run(5000)
  let loading =
    unit_state.State(
      ..unit_take_support.entering(),
      readiness: readiness.ClientLoading,
    )
  let ready =
    unit_state.State(
      ..unit_take_support.entering(),
      readiness: readiness.ClientReady,
    )
  assert unit_state.own_control(entered: loading)
    == OwnControl(client_moves: False, held_states: [])
    as "a client still loading the world does not move the unit"
  assert unit_state.own_control(entered: ready)
    == OwnControl(client_moves: True, held_states: [])
    as "a ready client moves the unit, and a unit with no restriction holds no state"
}

pub fn the_states_of_the_casters_restrictions_are_the_held_states_test() -> Nil {
  use <- owned_test.run(5000)
  let unit =
    holding(unit: unit_take_support.entering(), held: [#(1, Stun), #(2, Root)])
  let control = unit_state.own_control(entered: unit)
  assert list.sort(control.held_states, by: fn(first, second) {
      int.compare(
        crowd_control_state.to_value(first),
        crowd_control_state.to_value(second),
      )
    })
    == [Stun, Root]
    as "each restriction the cast rule holds on the player is one held state"
}

pub fn a_state_a_creatures_strike_put_on_the_player_is_a_held_state_test() -> Nil {
  use <- owned_test.run(5000)
  let tell =
    ControlTell(
      keeps_full_length: False,
      effect_id: 138_106,
      instance_id: 28_673,
      row: Row(
        state: Stun,
        delay_ms: 0,
        lasts: lasts.For(duration_ms: 4500),
        armor_removed: 1,
      ),
      throw: None,
    )
  let #(controls, _) =
    player_control.hold(
      state: player_control.new(),
      cast_id: 2_147_500_100,
      landed: player_control.proposed(
        told: [tell],
        properties: properties_support.fresh(level: 1),
        level: 1,
        now_ms: 10_000,
      ),
    )
  let unit =
    unit_state.State(..unit_take_support.entering(), controls: controls)
  assert unit_state.own_control(entered: unit).held_states == [Stun]
    as "a state of a creature's strike is held like one of the player's own casts, so a sit and a move are refused by it"
  Nil
}
