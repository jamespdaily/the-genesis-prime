//// A crowd-control state a creature's strike holds on a player stops the player's own
//// moves (`genesis_prime/unit/movement/movement` `held`, taken by `movement_step`): the
//// client drops the player's own movement input while its unit holds a state whose CCStates
//// flags hold the value 2 (`UnitHasCCStateFlag02`, `0x14045e630`), and `stopping_mask` is
//// those states: 0 (Stun), 1, 2 (Root), 7, 8 (Knockdown), 12, 16 to 19 and 26 hold it in the
//// client's CCStates rows, and Silence (4) and Snare (21, flags 129) do not. A refusal would end the connection, so the server
//// drops the move: marked guess.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Knockdown, Root, Silence, Snare, Stun,
}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/shared/combat/strike_tell.{ControlLanded, ControlTell}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import genesis_prime/unit/cast/press
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_control
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/readiness
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/option.{type Option, None}
import root/unit_take_support
import support/fixture_tables
import support/spell_tables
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

/// The unit's answer to a 0x637 of these commands at monotonic time 2,000 ms.
fn taking(
  entered entered: unit_state.State,
  commands commands: List(movement_command.MovementCommand),
) -> #(unit_state.State, List(Out), Option(Int)) {
  movement_step.take(
    entered:,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    movement: intent_unit.PlayerMoved(moves: PlayerMovement(
      client_clock: 2000,
      commands:,
    )),
  )
}

/// The unit after the client's own move to x 10, z 10.
fn moved(entered entered: unit_state.State) -> unit_state.State {
  taking(entered:, commands: [
    game_client.position_command(x: 10.0, y: 0.0, z: 10.0),
  ]).0
}

/// Kind 24, the client's state flags: bit 0x2 says it is moving.
fn flags(flags: Int) -> movement_command.MovementCommand {
  movement_command.StateFlags(MovementStateFlags(flags:))
}

/// The verdict on a press of Meditate (Spell4 32818), whose caster conditions refuse a moving
/// caster (Spell4Conditions bit 8).
fn meditate_verdict(entered entered: unit_state.State) -> cast_state.Verdict {
  press.verdict(
    cast: cast_state.new(),
    caster: casting.caster_of(tables: fixture_tables.shared(), entered:),
    spell: spell_tables.client_spell(32_818),
    now_ms: 3000,
    is_release: False,
    target_subject: None,
    level_refusal: None,
  )
}

pub fn a_move_dropped_for_a_held_state_still_gives_its_state_flags_test() -> Nil {
  use <- owned_test.run(60_000)
  let running = taking(entered: held_in(Silence), commands: [flags(2)]).0
  assert meditate_verdict(running)
    == cast_state.Refuse(result: cast_result.CasterCannotBeMoving)
  // The client zeroes its movement input under the Stun, so it says it stands still, and
  // it does not say so again after the Stun ends (`0x140799e80`).
  let stunned = unit_state.State(..running, controls: held_in(Stun).controls)
  let #(during, outs, _) =
    taking(entered: stunned, commands: [
      game_client.position_command(x: 50.0, y: 0.0, z: 50.0),
      flags(0),
    ])
  assert movement.place(state: during.movement)
    == movement.place(state: stunned.movement)
    as "the place of the dropped move is not taken"
  assert during.move_seq == stunned.move_seq && outs == []
    as "and no one is told of it"
  let after = unit_state.State(..during, controls: player_control.new())
  assert meditate_verdict(after)
    != cast_state.Refuse(result: cast_result.CasterCannotBeMoving)
    as "the player stands, so the press is not refused as a moving one"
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
