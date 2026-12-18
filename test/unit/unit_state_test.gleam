//// What the unit tells the character's rules of what controls the player's own unit
//// (genesis_prime/unit/state `own_control`). Expected values come from these places.
//// - The client moves the unit itself once it has finished loading the world
////   (`opcode.0x14e`, `unit.0xd50`): the readiness `ClientReady` and no other.
//// - A crowd control state the unit holds is one the cast rule keeps in `cast.restrictions`,
////   one for each effect (genesis_prime/unit/cast/control `restrictions_numbered`).

import character/world_entry_support
import genesis_prime/data/message/crowd_control_state.{Root, Stun}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/unit/unit_facts.{OwnControl}
import genesis_prime/shared/unit/unit_properties.{Source}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/int
import gleam/list
import tools/owned_test

fn entering() -> unit_state.State {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start:,
      placement:,
      unit_settings: world_entry_support.unit_settings(),
    )
    as "the tables hold the level's rows"
  unit
}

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
    unit_state.State(..entering(), readiness: readiness.ClientLoading)
  let ready = unit_state.State(..entering(), readiness: readiness.ClientReady)
  assert unit_state.own_control(entered: loading)
    == OwnControl(client_moves: False, held_states: [])
    as "a client still loading the world does not move the unit"
  assert unit_state.own_control(entered: ready)
    == OwnControl(client_moves: True, held_states: [])
    as "a ready client moves the unit, and a unit with no restriction holds no state"
}

pub fn the_states_of_the_casters_restrictions_are_the_held_states_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = holding(unit: entering(), held: [#(1, Stun), #(2, Root)])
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
