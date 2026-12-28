//// What the rider's unit process does for the ride rule's effects
//// (genesis_prime/shared/spell/ride): the mount made and left.
////
//// ```
//// Boarded ─▶ 0x262 mount, 0x86f, 0x636(mount, echo), 0x638 rider on it, 0x933 the board
//// Left    ─▶ 0x638 rider at the mount's place, 0x8c7, 0x636(rider, echo), 0x355 mount, 0x933
//// ```
////
//// - **The control** is the mount's while the player rides, so the client's 0x637 gives the
////   mount's place, which is the player's: no other place is kept.
//// - **A lift**: a rider that stands on a platform gets off on it, so its 0x638 names the
////   platform and the place in the platform's frame, and the movement stays on it.
//// - **The fence**: boarding and leaving each send a 0x636, so each takes the next move number
////   as its echo and drops the 0x637s until the client gives it back
////   (genesis_prime/unit/movement/in_world_move).
//// - **The board** of a hoverboard is shown on the rider's ItemSlot 65 to the rider's client
////   alone; the look the server keeps is unchanged.
////
//// | What goes wrong | What happens |
//// |---|---|
//// | The mount's creature has no row, health or display | no ride: the cast ends, one error line (genesis_prime/unit/spell/casting) |
//// | The client never gives an echo back | its moves are dropped until it does |
//// | The rider's unit process ends | the player is taken away with its mount; the new unit stands on foot |

import genesis_prime/data/gap
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/relayed_movement.{Platform, Position, Rotation}
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/server_clock
import genesis_prime/shared/spell/ride.{type Ride}
import genesis_prime/shared/unit/mount_unit
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/unit_frame
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/weapons
import genesis_prime/unit/sight/frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The ItemSlot a hoverboard's board is shown in on its rider (`ItemSlot.mount_slots`).
const board_slot = 65

/// The mount of `ride` made where the rider stands and the rider seated on it, its weapon put
/// away; an error when the mount cannot be made, and then nothing is changed.
pub fn boarded(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  ride ride: Ride,
) -> Result(#(unit_state.State, List(Out)), pet_unit.BodyError) {
  use create <- result.map(mount_unit.create(
    tables: unit_settings.tables,
    ride:,
    owner_unit_id: entered.unit_id,
    level: unit_state.level_of(entered:),
    faction_id: entered.unit.tail.faction_id,
    place: movement.place(state: entered.movement),
    server_time: server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now.monotonic_ms,
    ),
  ))
  let on_the_mount =
    in_world_move.movement_frame(
      entered:,
      commands: [
        Platform(MovementPlatform(unit_id: ride.unit_id)),
        Position(UnitPositionCommand(x: 0, y: 0, z: 0, blends: 0)),
        Rotation(MovementRotation(yaw: 0, pitch: 0, roll: 0, blends: 0)),
      ],
      now:,
    )
  let #(entered, control) = control_given(entered:, to: ride.unit_id)
  // The client puts the passenger's weapon away at the seat (`opcode.0x86f`), so the server
  // keeps it sheathed and tells the viewers.
  let #(entered, sheathed) =
    weapons.took(entered:, toggle: ToggleWeapons(sheathe: 1))
  #(
    entered,
    list.flatten([
      list.map(
        [
          create,
          mount_unit.seat_taken(
            mount_unit_id: ride.unit_id,
            rider_unit_id: entered.unit_id,
          ),
          control,
          on_the_mount,
          ..board(entered:, ride:, display_id: ride.mount.board_display_id)
        ],
        out.Write,
      ),
      sheathed,
    ]),
  )
}

/// The rider back on foot at the mount's last place, on the platform the mount stands on if
/// it stands on one, out of its seat, and the mount taken away.
pub fn left(
  entered entered: unit_state.State,
  now now: Now,
  ride ride: Ride,
) -> #(unit_state.State, List(Out)) {
  let platform = movement.aboard(state: entered.movement)
  let #(platform_unit_id, place) =
    option.unwrap(platform, #(0, movement.place(state: entered.movement)))
  let off_the_mount =
    in_world_move.movement_frame(
      entered:,
      commands: [
        Platform(MovementPlatform(unit_id: platform_unit_id)),
        ..in_world_move.commands(place:)
      ],
      now:,
    )
  let #(fenced, control) = control_given(entered:, to: entered.unit_id)
  // The fence puts the movement in the world's frame, where a rider on a platform is not.
  let entered = case platform {
    Some(_) -> unit_state.State(..fenced, movement: entered.movement)
    None -> fenced
  }
  #(
    entered,
    list.map(
      [
        off_the_mount,
        mount_unit.seat_left(
          mount_unit_id: ride.unit_id,
          rider_unit_id: entered.unit_id,
        ),
        control,
        unit_frame.unit_removed_frame(unit_id: ride.unit_id),
        ..board(entered:, ride:, display_id: 0)
      ],
      out.Write,
    ),
  )
}

/// The 0x636 that gives the client the control of the unit `to`, and the rider behind its
/// fence, its movement in the world's own frame.
fn control_given(
  entered entered: unit_state.State,
  to unit_id: Int,
) -> #(unit_state.State, Frame) {
  let echo_value = entered.move_seq + 1
  #(
    in_world_move.fenced(
      entered:,
      place: movement.place(state: entered.movement),
      echo_value:,
    ),
    in_world_move.control_frame(unit_id:, echo_value:),
  )
}

/// The 0x933 that shows the board of a hoverboard on the rider, or empties its slot with the
/// display 0 (`opcode.0x933.empty_display`); none for a mount with no board.
fn board(
  entered entered: unit_state.State,
  ride ride: Ride,
  display_id display_id: Int,
) -> List(Frame) {
  case ride.mount.board_display_id {
    0 -> []
    _ -> [
      frames.item_visuals_frame(unit_id: entered.unit_id, item_visuals: [
        ItemVisual(slot: board_slot, display_id:, item_color_set_id: 0, dye: 0),
      ]),
    ]
  }
}

/// What a ride leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    "other players see the rider run, not ride: they are told its moves and nothing of the mount",
    "sprinting has no effect on a mount",
    "a Disembark effect on the rider does nothing",
    "dataBits02 of a SummonMount row is not read",
    "the server does not check that a zone or water allows the ride: the client asks to leave",
    "a throw (knockback, pushback, pull) on a rider is not seen: the rider only gets off",
    "a mount summoned on a lift is made at the last place in the world's own frame",
    "a SummonMount row's delay is not waited for: the mount is made at the go",
    "a trade with a rider is not refused, though the client's rule names it",
    "a rider's bots run at their own speed and fall behind",
  ]
  |> list.map(fn(missing) { gap.Entry(area: "Mounts", missing:) })
}
