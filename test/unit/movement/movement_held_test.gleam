//// A crowd-control state a creature's strike holds on a player stops the player's own
//// moves (`genesis_prime/unit/movement/movement` `held`, taken by `movement_step`): the
//// client drops the player's own movement input while its unit holds a state whose CCStates
//// flags hold the value 2 (`UnitHasCCStateFlag02`, `0x14045e630`), and `stopping_mask` is
//// those states: 0 (Stun), 1, 2 (Root), 7, 8 (Knockdown), 12, 16 to 19 and 26 hold it in the
//// client's CCStates rows, and Silence (4) and Snare (21, flags 129) do not. A refusal would end the connection, so the server
//// drops the move: marked guess.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Knockdown, Root, Silence, Snare, Stun,
}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/shared/combat/strike_tell.{ControlLanded, ControlTell}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_control
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import gleam/option.{None}
import root/unit_take_support
import support/fixture_tables
import tools/owned_test

fn tell_of(state: CrowdControlState) -> strike_tell.ControlTell {
  ControlTell(
    keeps_full_length: False,
    effect_id: 138_106,
    instance_id: 28_673,
    row: Row(
      state:,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 4500),
      armor_removed: 0,
    ),
    throw: None,
  )
}

/// The ready player of the take tests, holding `state` from a creature's strike.
fn held_in(state: CrowdControlState) -> unit_state.State {
  let #(controls, _) =
    player_control.hold(
      state: player_control.new(),
      cast_id: 2_147_500_100,
      landed: [
        ControlLanded(
          tell: tell_of(state),
          ends_at_ms: lasts.EndsAtMs(ms: 5500),
          interrupted: None,
        ),
      ],
    )
  unit_state.State(
    ..unit_take_support.entered(),
    readiness: readiness.ClientReady,
    controls:,
  )
}

/// The unit after the client's own move to x 10, z 10 at monotonic time 2,000 ms.
fn moved(entered entered: unit_state.State) -> unit_state.State {
  movement_step.take(
    entered:,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    movement: intent_unit.PlayerMoved(
      moves: PlayerMovement(client_clock: 2000, commands: [
        game_client.position_command(x: 10.0, y: 0.0, z: 10.0),
      ]),
    ),
  ).0
}

pub fn a_held_stun_knockdown_or_root_drops_the_players_move_and_another_state_lets_it_through_test() -> Nil {
  use <- owned_test.run(5000)
  let stopped_by = crowd_control.stopping_mask(tables: fixture_tables.shared())
  assert movement.held(held: [], stopped_by:) == False
    as "a player holding no state is not held"
  assert movement.held(held: [Stun], stopped_by:)
    as "Stun, flags 30, stops the move"
  assert movement.held(held: [Root], stopped_by:)
    as "Root, flags 195, stops the move"
  assert movement.held(held: [Knockdown], stopped_by:)
    as "Knockdown, state 8 of the mask, stops the move"
  assert !movement.held(held: [Silence], stopped_by:)
    as "Silence, state 4 outside the mask, lets the move through"
  assert !movement.held(held: [Snare], stopped_by:)
    as "Snare, flags 129, lets the move through"
  assert movement.held(held: [Silence, Root], stopped_by:)
    as "one held state in the mask is enough"
  let free = held_in(Silence)
  assert moved(entered: free).movement != free.movement
    as "a player holding Silence takes its move"
  let stunned = held_in(Stun)
  assert moved(entered: stunned).movement == stunned.movement
    as "a player holding a Stun drops its move: the movement is as it was"
}
