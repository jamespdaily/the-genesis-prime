//// What the rider's unit process does for the ride rule's effects
//// (genesis_prime/shared/spell/ride): the mount made and left.
////
//// ```
//// Boarded ─▶ 0x262 mount, 0x86f, 0x636(mount, echo), 0x638 rider on it, 0x933 the board
////         ─▶ a move to each viewer that says the ride
//// Left    ─▶ 0x638 rider at the mount's place, 0x8c7, 0x636(rider, echo), 0x355 mount, 0x933
////         ─▶ a move to each viewer that says no ride
////
//// a move or an appearance says another ride than the viewer shows (`shown_as_told`):
////   end   ─▶ 0x638 rider off, at the move's place, 0x8c7, 0x355 mount, 0x933
////   start ─▶ 0x262 mount, at the move's place, 0x86f, 0x638 rider on it, 0x933
//// ```
////
//// - **The control** is the mount's while the player rides, so the client's 0x637 gives the
////   mount's place, which is the player's: no other place is kept.
//// - **A lift**: a rider that stands on a platform gets off on it, so its 0x638 names the
////   platform and the place in the platform's frame, and the movement stays on it.
//// - **The fence**: boarding and leaving each send a 0x636, so each takes the next move number
////   as its echo and drops the 0x637s until the client gives it back
////   (genesis_prime/unit/movement/in_world_move).
//// - **The board** of a hoverboard is shown on the rider's ItemSlot 65, to each client by
////   itself as it boards and leaves; the look the server keeps is unchanged.
//// - **The viewers** are told the ride by the rider's moves, not by the map, so the mount and
////   the moves of it cannot arrive in the wrong order.
////
//// | What goes wrong | What happens |
//// |---|---|
//// | The mount's creature has no row, health or display | no ride: the cast ends, one error line (genesis_prime/unit/spell/casting) |
//// | The client never gives an echo back | its moves are dropped until it does |
//// | The rider's unit process ends | the player is taken away with its mount; the new unit stands on foot |
//// | A viewer cannot make the mount | it shows the rider on foot, one error line |

import genesis_prime/data/gap
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, Platform, Position, Rotation,
}
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/shared/server_clock
import genesis_prime/shared/spell/ride.{type Ride}
import genesis_prime/shared/unit/mount_unit
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/unit_frame
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/weapons
import genesis_prime/unit/sight/frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
    told: movement_step.ridden(entered:, ride:),
    owner_unit_id: entered.unit_id,
    place: movement.place(state: entered.movement),
    server_time: server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now.monotonic_ms,
    ),
  ))
  let on_the_mount =
    in_world_move.movement_frame(
      entered:,
      commands: on_commands(mount_unit_id: ride.unit_id),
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
          ..board(
            unit_id: entered.unit_id,
            ride:,
            display_id: ride.mount.board_display_id,
          )
        ],
        out.Write,
      ),
      sheathed,
      tells_the_viewers(entered:, now:, ride: Some(ride)),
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
      commands: off_commands(platform_unit_id:, place:),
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
    list.append(
      list.map(
        [
          off_the_mount,
          mount_unit.seat_left(
            mount_unit_id: ride.unit_id,
            rider_unit_id: entered.unit_id,
          ),
          control,
          unit_frame.unit_removed_frame(unit_id: ride.unit_id),
          ..board(unit_id: entered.unit_id, ride:, display_id: 0)
        ],
        out.Write,
      ),
      tells_the_viewers(entered:, now:, ride: None),
    ),
  )
}

/// The move that tells each viewer of the player its ride, or that it has none: the player's
/// place as position and rotation, so a rider that stands still is seen. On a platform it is
/// the place there, behind the platform's unit id: a viewer takes the rider off its mount in
/// the world's frame first.
fn tells_the_viewers(
  entered entered: unit_state.State,
  now now: Now,
  ride ride: Option(Ride),
) -> List(Out) {
  let commands = case movement.aboard(state: entered.movement) {
    Some(#(platform_unit_id, place)) -> off_commands(platform_unit_id:, place:)
    None ->
      in_world_move.commands(place: movement.place(state: entered.movement))
  }
  movement_step.sends_the_move_of_a_ride(entered:, now:, commands:, ride:)
}

/// The end of the ride, sent ahead of the news of the rider's death; nothing for a player on
/// foot.
pub fn tells_the_death_of_a_ride(
  entered entered: unit_state.State,
  now now: Now,
) -> List(Out) {
  case ride.riding(state: entered.cast.ride) {
    Some(_) -> tells_the_viewers(entered:, now:, ride: None)
    None -> []
  }
}

/// The ride whose mount this client shows under the player `unit_id`; none for a player on foot
/// and for one whose mount could not be made.
pub fn mount_shown(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Option(Ride) {
  case dict.get(entered.rides_shown, unit_id) {
    Ok(ride.Seen(ride: on, made: True)) -> Some(on)
    Ok(ride.Seen(made: False, ..)) | Error(Nil) -> None
  }
}

/// The viewer brought to the ride it is told the rider `unit_id` is on, None for on foot,
/// and what it writes for that; nothing when it shows that mount already, so a level the
/// mount gained is no new ride. A mount it shows is left first, then the told one made, the
/// rider standing at `place`. A mount that cannot be made leaves the rider on foot, with one
/// error line.
pub fn shown_as_told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  unit_id unit_id: Int,
  told told: Option(ride.Ridden),
  place place: Place,
  server_time server_time: Int,
) -> #(unit_state.State, List(Out)) {
  let was = option.from_result(dict.get(entered.rides_shown, unit_id))
  use <- bool.guard(
    when: option.map(was, fn(seen) { seen.ride.unit_id })
      == option.map(told, fn(next) { next.ride.unit_id }),
    return: #(entered, []),
  )
  let left = case mount_shown(entered:, unit_id:) {
    Some(on) ->
      seen_left(rider_unit_id: unit_id, ride: on, place:, server_time:)
      |> list.map(out.Write)
    None -> []
  }
  let #(rides_shown, boarded) = case told {
    None -> #(dict.delete(entered.rides_shown, unit_id), [])
    Some(next) -> {
      let #(made, written) = case
        seen_boarded(
          tables: unit_settings.tables,
          rider_unit_id: unit_id,
          told: next,
          place:,
          server_time:,
        )
      {
        Ok(frames) -> #(True, list.map(frames, out.Write))
        Error(why) -> #(False, [
          out.Log(
            level: LogError,
            text: "no mount of Creature2 "
              <> int.to_string(next.ride.mount.creature_id.value)
              <> " is made for unit "
              <> int.to_string(unit_id)
              <> ": "
              <> pet_unit.body_error_text(why),
          ),
        ])
      }
      #(
        dict.insert(
          entered.rides_shown,
          unit_id,
          ride.Seen(ride: next.ride, made:),
        ),
        written,
      )
    }
  }
  #(unit_state.State(..entered, rides_shown:), list.append(left, boarded))
}

/// What a viewer writes as a ride it is told of begins: the mount made where the rider
/// stands, the rider seated on it and put on it, and the board of a hoverboard.
fn seen_boarded(
  tables tables: table_store.Tables,
  rider_unit_id rider_unit_id: Int,
  told told: ride.Ridden,
  place place: Place,
  server_time server_time: Int,
) -> Result(List(Frame), pet_unit.BodyError) {
  let ride = told.ride
  use create <- result.map(mount_unit.create(
    tables:,
    told:,
    owner_unit_id: rider_unit_id,
    place:,
    server_time:,
  ))
  [
    create,
    mount_unit.seat_taken(mount_unit_id: ride.unit_id, rider_unit_id:),
    frames.unit_placed_at_once_frame(
      unit_id: rider_unit_id,
      server_time_ms: server_time,
      commands: on_commands(mount_unit_id: ride.unit_id),
    ),
    ..board(
      unit_id: rider_unit_id,
      ride:,
      display_id: ride.mount.board_display_id,
    )
  ]
}

/// What a viewer writes as a ride it shows ends: the rider off the mount where it stands now,
/// out of its seat, the mount taken away and the board with it.
fn seen_left(
  rider_unit_id rider_unit_id: Int,
  ride ride: Ride,
  place place: Place,
  server_time server_time: Int,
) -> List(Frame) {
  [
    frames.unit_placed_at_once_frame(
      unit_id: rider_unit_id,
      server_time_ms: server_time,
      commands: off_commands(platform_unit_id: 0, place:),
    ),
    mount_unit.seat_left(mount_unit_id: ride.unit_id, rider_unit_id:),
    unit_frame.unit_removed_frame(unit_id: ride.unit_id),
    ..board(unit_id: rider_unit_id, ride:, display_id: 0)
  ]
}

/// The commands that put the rider on its mount: the mount its platform, at the platform's
/// origin.
fn on_commands(mount_unit_id mount_unit_id: Int) -> List(RelayedMovement) {
  [
    Platform(MovementPlatform(unit_id: mount_unit_id)),
    Position(UnitPositionCommand(x: 0, y: 0, z: 0, blends: 0)),
    Rotation(MovementRotation(yaw: 0, pitch: 0, roll: 0, blends: 0)),
  ]
}

/// The commands that take the rider off its mount and stand it at `place` in the frame of the
/// platform, the world's for 0.
fn off_commands(
  platform_unit_id platform_unit_id: Int,
  place place: Place,
) -> List(RelayedMovement) {
  [
    Platform(MovementPlatform(unit_id: platform_unit_id)),
    ..in_world_move.commands(place:)
  ]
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
  unit_id unit_id: Int,
  ride ride: Ride,
  display_id display_id: Int,
) -> List(Frame) {
  case ride.mount.board_display_id {
    0 -> []
    _ -> [
      frames.item_visuals_frame(unit_id:, item_visuals: [
        ItemVisual(slot: board_slot, display_id:, item_color_set_id: 0, dye: 0),
      ]),
    ]
  }
}

/// What a ride leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    "another player's mount cannot be selected or inspected: it is no unit of the server",
    "another player's dismount writes no combat log line (0x247 type 25)",
    "dataBits00 of a Disembark row is not read",
    "a Disembark row another unit's cast aims at the player does not take the rider off",
    "a mount whose text says riding skill does not affect it gets the riding licence's speed: no column that names such a mount is found",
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
