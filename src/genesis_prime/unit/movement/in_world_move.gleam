//// The server's move of a player inside its world: the four messages the client's own code
//// takes as a placement, the movement the move leaves and the fence that drops the
//// client's 0x637 until it has taken the placement. The tutorial's projectors move the
//// player this way (`genesis_prime/unit/movement/projector`).
////
//// ```
//// begin ─▶ 0x83c, 0x639, 0x638 (place at once), 0x636 (echo)    readiness Placed(echo_value, before)
//// the client ─▶ 0x635(echo), 0x637 at the new place, 0x63a       echoed ─▶ before
//// ```
////
//// - **The frames** are the loading screen's (0x83c, empty), the withdrawal of the control
////   (0x639, empty), the player's unit at the place (0x638 with reset 1, kept 0, a kind 2
////   position and a kind 14 rotation with their blend bits clear, which place the unit at
////   once) and the control given back (0x636, reset 1, carrying `echo_value`)
////   (`opcode.0x83c`, `opcode.0x639`, `opcode.0x638`, `opcode.0x636`).
//// - **The fence** is `readiness.Placed(echo_value, before)`: a 0x637 the client sent from
////   the old place before it took the placement is decoded, checked and dropped, as a
////   ghost's is. The client's 0x635 gives the value of the 0x636 back; the one that gives
////   `echo_value` back lifts the fence and returns the readiness the move replaced, an
////   earlier one (the entry's, 0) does not.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | A 0x637 arrives while the player is `Placed` | Decoded, checked, dropped; the map is told nothing | `connection/movement` |
//// | A 0x635 of another value arrives while `Placed` | Taken; the fence stays | `echoed` |
//// | A 0x635 arrives when the player is not `Placed` | Taken; nothing changes | `echoed` |

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/client_control_withdrawn
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, Position, Rotation,
}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/world_loading_screen_shown
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/server_clock
import genesis_prime/shared/unit/player_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/readiness.{type Readiness}
import genesis_prime/unit/state as unit_state

/// The movement commands that place the player's unit at `place` at once: the kind 2 at
/// its position and the kind 14 at its facing, which the 0x638 carries and the players
/// who see the unit are sent.
pub fn commands(place place: Place) -> List(RelayedMovement) {
  let #(position, rotation) = player_unit.standing(place:)
  [Position(position), Rotation(rotation)]
}

/// The player placed at `place` for the 0x636 value `echo_value`: its movement keeps the place
/// and its readiness is the fence, with the four frames to write, in order. `now` stamps
/// the 0x638 from the map's clock (`server_clock.server_time`).
pub fn begin(
  entered entered: unit_state.State,
  place place: Place,
  echo_value echo_value: Int,
  now now: Now,
) -> #(unit_state.State, List(Frame)) {
  let unit_body =
    bit_stream.must(
      UnitMovement(
        unit_id: entered.unit_id,
        server_time: server_clock.server_time(
          origin_ms: entered.clock_origin_ms,
          monotonic_ms: now.monotonic_ms,
        ),
        reset_movement: 1,
        kept: 0,
        commands: commands(place:),
      ),
      unit_movement.encode,
    )
  let granted_body =
    bit_stream.must(
      ClientControlGranted(
        echo_value:,
        reset_movement: 1,
        unit_id: entered.unit_id,
      ),
      client_control_granted.encode,
    )
  let shown_body =
    bit_stream.must(
      world_loading_screen_shown.WorldLoadingScreenShown,
      world_loading_screen_shown.encode,
    )
  let withdrawn_body =
    bit_stream.must(
      client_control_withdrawn.ClientControlWithdrawn,
      client_control_withdrawn.encode,
    )
  #(
    unit_state.State(
      ..entered,
      movement: movement.placed(state: entered.movement, place:),
      readiness: readiness.Placed(
        echo_value:,
        before: readiness.before_the_move(entered.readiness),
      ),
    ),
    [
      Frame(message_id: world_loading_screen_shown.message_id, body: shown_body),
      Frame(
        message_id: client_control_withdrawn.message_id,
        body: withdrawn_body,
      ),
      Frame(message_id: unit_movement.message_id, body: unit_body),
      Frame(message_id: client_control_granted.message_id, body: granted_body),
    ],
  )
}

/// The readiness after the client's 0x635 gave back `echo_value`: a placed player whose
/// move had that value holds the placement, so the fence is lifted and it is as ready as
/// it was before the move; anything else stays.
pub fn echoed(
  readiness readiness: Readiness,
  echo_value echo_value: Int,
) -> Readiness {
  case readiness {
    readiness.Placed(echo_value: placed, before:) if placed == echo_value ->
      before
    readiness.Placed(..)
    | readiness.ClientLoading
    | readiness.InWorldLoading
    | readiness.ClientReady -> readiness
  }
}
