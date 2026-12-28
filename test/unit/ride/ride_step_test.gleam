//// A ride on a running game connection: the tutorial's hoverboard from the projector's use to
//// its end. Expected values come from these places:
//// - `opcode.0x262.mount`, `opcode.0x86f`, `opcode.0x636`, `opcode.0x638`: boarding is the
////   mount's create, the seat, the control of the mount and the rider put on it (a Platform of
////   the mount at position and rotation 0). `opcode.0x8c7`, `opcode.0x355`: leaving. That order
////   is bezgelor's.
//// - `opcode.0x635`: the client gives the value of a 0x636 back, so a 0x637 before it comes
////   from before the placement. `0x14057a630`: the client's 0x637 then gives the mount's place.
//// - Spell4Effects 224965: Creature2 58424, whose UnitVehicle is 536, and ItemDisplay 8581.
////   `ItemSlot` row 65 holds the board a hoverboard shows on its rider.
//// - Spell4 56476 (Daze) takes a player off a mount; that one hit does not is this server's
////   guess.

import bots/game_client
import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_visual
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_stat_value
import genesis_prime/data/message/vehicle_seat_left.{VehicleSeatLeft}
import genesis_prime/data/message/vehicle_seat_taken
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{OwnEffect}
import genesis_prime/root/server
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/ride
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out
import genesis_prime/unit/ride/ride_step
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import shared/spell/crowd_control_support
import support/connection_rule_support as rule_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/game_wire_support
import support/planted_table
import support/ride_support
import support/unit_driver
import tools/owned_test

fn ids(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// The board (ItemSlot 65) each 0x933 of the frames gives the rider.
fn boards(frames: List(Frame)) -> List(Int) {
  connection_support.decoded(
    frames,
    unit_item_visuals_changed.message_id,
    unit_item_visuals_changed.decode,
  )
  |> list.filter(fn(changed) { changed.unit_id == ride_support.rider })
  |> list.flat_map(fn(changed) { changed.item_visuals })
  |> list.filter(fn(visual: item_visual.ItemVisual) { visual.slot == 65 })
  |> list.map(fn(visual) { visual.display_id })
}

fn position(x x: Int, y y: Int, z z: Int) {
  relayed_movement.Position(UnitPositionCommand(x:, y:, z:, blends: 0))
}

pub fn a_ride_begins_with_the_mount_then_the_seat_then_the_control_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, frames) = ride_support.boarded()
  let assert [mount] = ride_support.mounts(frames:) as "one mount is created"
  assert mount.creature_id == ride_support.hoverboard
  assert mount.vehicle_id == 536
    as "Creature2 58424's unitVehicleId is the UnitVehicle"
  assert mount.owner_unit_id == ride_support.rider && mount.seats == []
  assert unit_id_range.bot_owner(mount.unit_id) == Error(Nil)
  assert list.any(mount.tail.stats, fn(stat) {
    stat.stat_id == unit_fields.health_stat
    && case stat.value {
      unit_stat_value.Integer(health) -> health.value > 0
      unit_stat_value.Float(_) -> False
    }
  })
    as "opcode.0x262.mount: a mount with no health is created dead"
  let assert [seat] =
    connection_support.decoded(
      frames,
      vehicle_seat_taken.message_id,
      vehicle_seat_taken.decode,
    )
  assert seat.vehicle_unit_id == mount.unit_id
    && seat.seat.passenger_unit_id == ride_support.rider
    && seat.seat.seat_type == 0
  let assert [#(controlled, _)] = ride_support.controls(frames:)
  assert controlled == mount.unit_id
    as "opcode.0x636: the client moves the mount"
  let assert [placed] =
    ride_support.movements_of(frames:, unit_id: ride_support.rider)
  assert placed.commands
    == [
      relayed_movement.Platform(MovementPlatform(unit_id: mount.unit_id)),
      position(x: 0, y: 0, z: 0),
      relayed_movement.Rotation(MovementRotation(
        yaw: 0,
        pitch: 0,
        roll: 0,
        blends: 0,
      )),
    ]
  let boarding =
    list.filter(ids(frames), fn(id) {
      id == 0x0262 || id == 0x086F || id == 0x0636 || id == 0x0638
    })
  assert boarding == [0x0262, 0x086F, 0x0636, 0x0638]
}

pub fn a_ride_ends_with_the_rider_at_the_mounts_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  let assert [mount] = ride_support.mounts(frames:) as "one mount is created"
  let assert [#(_, value)] = ride_support.controls(frames:)
  let #(state, _) = ride_support.echo_back(state:, value:)
  let #(state, _) = ride_support.ride_to_the_course(state:)
  let #(_, left) = ride_support.leave(state:)
  let frames = connection_support.written(taken: left)
  assert list.filter(ids(frames), fn(id) {
      id == 0x0638 || id == 0x08C7 || id == 0x0636 || id == 0x0355
    })
    == [0x0638, 0x08C7, 0x0636, 0x0355]
  let assert [placed] =
    ride_support.movements_of(frames:, unit_id: ride_support.rider)
  let assert [
    relayed_movement.Platform(MovementPlatform(unit_id: 0)),
    relayed_movement.Position(at),
    relayed_movement.Rotation(_),
  ] = placed.commands
  assert at
    == UnitPositionCommand(
      x: float32.to_bits(ride_support.course_x),
      y: float32.to_bits(ride_support.course_y),
      z: float32.to_bits(ride_support.course_z),
      blends: 0,
    )
    as "the mount's last place"
  assert connection_support.decoded(
      frames,
      vehicle_seat_left.message_id,
      vehicle_seat_left.decode,
    )
    == [
      VehicleSeatLeft(
        vehicle_unit_id: mount.unit_id,
        passenger_unit_id: ride_support.rider,
      ),
    ]
  let assert [#(controlled, _)] = ride_support.controls(frames:)
  assert controlled == ride_support.rider
  assert game_wire_support.destroyed_units(frames) == [mount.unit_id]
}

/// The rider on its mount, ridden onto the lift, unit 77: kind 2 and kind 14 are then in the
/// lift's own frame (`opcode.0x637`).
fn on_a_lift() -> game_connection.State {
  let #(state, frames) = ride_support.boarded()
  let assert [_] = ride_support.mounts(frames:) as "one mount is created"
  let assert [#(_, value)] = ride_support.controls(frames:)
  let #(state, _) = ride_support.echo_back(state:, value:)
  let #(state, _) = ride_support.ride_to_the_course(state:)
  ride_support.moved(state:, commands: [
    movement_command.Platform(MovementPlatform(unit_id: 77)),
    game_client.position_command(x: 1.0, y: 0.5, z: -2.0),
    game_client.rotation_command(yaw: 1.5, pitch: 0.0, roll: 0.0),
  ]).0
}

pub fn a_rider_on_a_lift_gets_off_on_the_lift_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, left) = ride_support.leave(state: on_a_lift())
  let assert [placed] =
    ride_support.movements_of(
      frames: connection_support.written(taken: left),
      unit_id: ride_support.rider,
    )
  assert placed.commands
    == [
      relayed_movement.Platform(MovementPlatform(unit_id: 77)),
      position(
        x: float32.to_bits(1.0),
        y: float32.to_bits(0.5),
        z: float32.to_bits(-2.0),
      ),
      relayed_movement.Rotation(MovementRotation(
        yaw: float32.to_bits(1.5),
        pitch: 0,
        roll: 0,
        blends: 0,
      )),
    ]
}

/// A viewer is told the lift and the place on it, as the rider is: the rider's later moves are
/// in the lift's frame and do not name it again (`opcode.0x637`).
pub fn a_viewer_of_a_rider_who_gets_off_on_a_lift_is_told_the_lift_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = connection_support.watched_by(state: on_a_lift(), viewers: [3])
  let #(_, left) = ride_support.leave(state:)
  let assert [placed] =
    ride_support.movements_of(
      frames: connection_support.written(taken: left),
      unit_id: ride_support.rider,
    )
  let assert Ok(relayed_movement.Platform(MovementPlatform(unit_id: 77))) =
    list.first(placed.commands)
  assert list.filter_map(rule_support.effects_of(left), fn(effect) {
      case effect {
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMove(move:)),
          ..,
        )) -> Ok(#(move.ride, move.commands))
        _ -> Error(Nil)
      }
    })
    == [#(None, placed.commands)]
}

pub fn a_server_move_takes_the_rider_off_its_lift_too_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Some(unit) = unit_driver.unit_of(state: on_a_lift())
  let #(_, outs) =
    casting.server_moved(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      place: connection_support.entry_place(),
    )
  // The leave's 0x638, then the placement's, which names no platform (`opcode.0x638`).
  let assert [left, _] =
    ride_support.movements_of(
      frames: out.frames(outs:),
      unit_id: ride_support.rider,
    )
  assert list.first(left.commands)
    == Ok(relayed_movement.Platform(MovementPlatform(unit_id: 0)))
}

pub fn a_mount_that_cannot_be_made_ends_the_cast_with_one_error_line_test() -> Nil {
  use <- owned_test.run(60_000)
  // The hoverboard's creature with no display group, so it has no body to show.
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: ride_support.hoverboard,
    with: [#("creature2DisplayGroupId", planted_table.Integer(0))],
  )
  let state = ride_support.at_the_projector()
  unit_driver.use_unit_settings(unit_settings: server.unit_settings_of(
    settings: connection_state.Settings(
      ..connection_support.settings(),
      tables:,
    ),
  ))
  let #(state, steps) = ride_support.project(state:)
  let frames = ride_support.frames_of(steps:)
  assert !list.any(ids(frames), fn(id) {
    id == 0x0262 || id == 0x086F || id == 0x0636
  })
  assert list.length(
      list.flat_map(steps, rule_support.logs_of(step: _, level: step.LogError)),
    )
    == 1
  let assert Some(unit) = unit_driver.unit_of(state:)
  assert ride.riding(state: unit.cast.ride) == None as "no ride is held"
  assert !list.any(cast_state.holders(cast: unit.cast), fn(entry) {
    { entry.1 }.spell.spell4_id == Spell4Id(85_562)
  })
    as "and the ride's cast has ended"
}

pub fn a_move_sent_before_the_client_took_the_mount_is_dropped_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  let assert [_] = ride_support.mounts(frames:) as "one mount is created"
  let assert [#(_, value)] = ride_support.controls(frames:)
  let #(state, early) = ride_support.ride_to_the_course(state:)
  assert connection_support.moves_told(early) == []
  let #(state, _) = ride_support.echo_back(state:, value:)
  let #(_, moved) = ride_support.ride_to_the_course(state:)
  assert list.length(connection_support.moves_told(moved)) == 1
}

pub fn a_riders_move_is_the_players_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  let assert [_] = ride_support.mounts(frames:) as "one mount is created"
  let assert [#(_, value)] = ride_support.controls(frames:)
  let #(state, _) = ride_support.echo_back(state:, value:)
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  let #(_, moved) = ride_support.ride_to_the_course(state:)
  let course = #(
    ride_support.course_x,
    ride_support.course_y,
    ride_support.course_z,
  )
  let at = fn(place) {
    #(start_place.x(place), start_place.y(place), start_place.z(place))
  }
  assert list.map(connection_support.places_told(moved), at) == [course]
    as "the map is told the mount's place as the player's"
  assert list.map(connection_support.targets_told(moved), at) == [course]
    as "and so is a creature that fights the player"
}

pub fn a_hoverboard_shows_its_board_on_the_rider_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  assert boards(frames) == [8581] as "Spell4Effects 224965's dataBits04"
  let assert [#(_, value)] = ride_support.controls(frames:)
  let #(state, _) = ride_support.echo_back(state:, value:)
  let #(_, left) = ride_support.leave(state:)
  assert boards(connection_support.written(taken: left)) == [0]
    as "opcode.0x933.empty_display: display 0 empties the slot"
  // A ground mount (Spell4Effects 4742, Creature2 8725) has no board.
  let assert Ok(#(_, outs)) =
    ride_step.boarded(
      entered: unit_take_support.entered(),
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      ride: ride.Ride(
        key: ride.Key(cast_id: 1, effect_id: Spell4EffectsId(4742)),
        mount: ride_support.ground(),
        unit_id: unit_id_range.mount_unit_id(rider: 9, count: 0),
      ),
    )
  let frames = out.frames(outs:)
  assert list.contains(ids(frames), 0x0262) as "the ground mount is created"
  assert !list.contains(ids(frames), unit_item_visuals_changed.message_id)
}

pub fn a_hit_leaves_the_rider_on_the_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let fought = fn() {
    let #(state, frames) = ride_support.boarded()
    let assert [mount] = ride_support.mounts(frames:) as "one mount is created"
    let #(state, _) =
      connection_support.feed(
        state:,
        event: connection_support.foe(strike_tell.Threatened(
          unit_id: 7,
          life: 3,
        )),
      )
    #(state, mount.unit_id)
  }
  let #(state, _) = fought()
  let #(_, hit) =
    connection_support.feed(
      state:,
      event: connection_support.a_strike_dealing(damage: 12),
    )
  assert game_wire_support.destroyed_units(connection_support.written(
      taken: hit,
    ))
    == []
    as "one hit does not throw the rider off"
  list.each([crowd_control_state.Knockdown, crowd_control_state.Daze], fn(held) {
    let #(state, mount) = fought()
    let #(_, hit) =
      connection_support.feed(
        state:,
        event: connection_support.a_strike_carrying(damage: 12, controls: [
          crowd_control_support.holding(
            state: held,
            duration_ms: 3000,
            instance_id: 1,
          ),
        ]),
      )
    assert game_wire_support.destroyed_units(connection_support.written(
        taken: hit,
      ))
      == [mount]
  })
}

pub fn the_death_of_a_rider_ends_the_ride_first_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  let assert [mount] = ride_support.mounts(frames:) as "one mount is created"
  let #(_, dead) = connection_support.killed(state)
  let frames = connection_support.written(taken: dead)
  let order =
    list.filter_map(frames, fn(frame) {
      case
        ride_support.controls(frames: [frame]),
        game_wire_support.destroyed_units([frame])
      {
        [#(unit, _)], _ -> Ok(#("control", unit))
        _, [unit] -> Ok(#("destroyed", unit))
        _, _ -> Error(Nil)
      }
    })
  assert order
    == [
      #("control", ride_support.rider),
      #("destroyed", mount.unit_id),
      #("control", unit_id_range.ghost_unit_id(ride_support.rider)),
    ]
}

/// The ride each move to a viewer says, the place it says and its commands.
fn said(outs: List(out.Out)) -> List(move_stamp.Move) {
  list.filter_map(outs, fn(sent) {
    case sent {
      out.TellMove(move:, ..) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// The unit, seen by the player of connection 3.
fn seen(entered: unit_state.State) -> unit_state.State {
  unit_state.State(
    ..entered,
    viewers: dict.from_list([
      #(
        connection_support.viewer_address(3),
        player_address.Viewer(
          unit_id: connection_support.viewer_unit_id(3),
          generation: connection_support.viewer_sight(3),
        ),
      ),
    ]),
  )
}

fn unit_of(state: game_connection.State) -> unit_state.State {
  let assert Some(entered) = unit_driver.unit_of(state:)
    as "the player is in the world"
  entered
}

pub fn a_ride_that_stands_still_is_seen_test() -> Nil {
  use <- owned_test.run(60_000)
  let entered = seen(unit_take_support.entered())
  let mount =
    ride.Ride(
      key: ride.Key(cast_id: 1, effect_id: Spell4EffectsId(224_965)),
      mount: ride_support.board(),
      unit_id: unit_id_range.mount_unit_id(rider: entered.unit_id, count: 0),
    )
  let assert Ok(#(riding, outs)) =
    ride_step.boarded(
      entered:,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      ride: mount,
    )
  let place = movement.place(state: riding.movement)
  let assert [start] = said(outs) as "a start with no move is told"
  assert start.unit_id == entered.unit_id
  assert start.ride
    == Some(ride.Ridden(
      ride: mount,
      level: unit_state.level_of(entered:),
      faction_id: entered.unit.tail.faction_id,
    ))
  assert start.place == place
  assert start.commands == in_world_move.commands(place:)
    as "the position and the facing"
  let #(_, outs) =
    ride_step.left(entered: riding, now: world_entry_support.now(), ride: mount)
  let assert [end] = said(outs) as "and so is its end"
  assert end.ride == None && end.commands == in_world_move.commands(place:)
}

pub fn a_rider_who_dies_or_is_moved_is_off_the_mount_first_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = ride_support.boarded_seen_by(viewers: [3])
  let #(_, dead) = connection_support.killed(state)
  let order =
    list.filter_map(rule_support.effects_of(dead), fn(effect) {
      case effect {
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMove(move:)),
          ..,
        )) ->
          case move.ride {
            None -> Ok("off the mount")
            Some(_) -> Ok("riding")
          }
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
            news: unit_news.PeerNews(news: unit_news.Health(dead: True, ..), ..),
            ..,
          ))),
          ..,
        )) -> Ok("dead at health 0")
        OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
            news: unit_news.PeerNews(news: unit_news.Died, ..),
            ..,
          ))),
          ..,
        )) -> Ok("died")
        _ -> Error(Nil)
      }
    })
  // The end is told ahead of the health 0 that marks the rider dead (`opcode.0x937`), and once
  // more when the ride itself ends, which says nothing new.
  assert order == ["off the mount", "dead at health 0", "died", "off the mount"]
  let entered = unit_of(state)
  let was = movement.place(state: entered.movement)
  let to =
    start_place.moved(
      place: was,
      x: ride_support.course_x,
      y: ride_support.course_y,
      z: ride_support.course_z,
    )
  let #(_, outs) =
    casting.server_moved(
      entered:,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      place: to,
    )
  assert list.map(said(outs), fn(move) { #(move.ride, move.place) })
    == [#(None, was), #(None, to)]
}

/// The two halves of a second summon, told in order: the old ride's end says no ride,
/// though the unit holds the new one by then.
pub fn a_second_summon_tells_the_end_and_then_the_new_ride_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = ride_support.boarded_seen_by(viewers: [3])
  let entered = unit_of(state)
  let #(_, outs) =
    casting.ride_stepped(
      entered:,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      input: ride.Mounted(
        owner: entered.unit_id,
        key: ride.Key(cast_id: 900, effect_id: Spell4EffectsId(4742)),
        mount: ride_support.ground(),
        alive: True,
      ),
    )
  assert list.map(said(outs), fn(move) {
      option.map(move.ride, fn(told) { told.ride.unit_id })
    })
    == [
      None,
      Some(unit_id_range.mount_unit_id(rider: entered.unit_id, count: 1)),
    ]
}

pub fn a_leave_that_crosses_the_boardings_echo_keeps_the_fence_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, frames) = ride_support.boarded()
  let assert [_] = ride_support.mounts(frames:) as "one mount is created"
  let assert [#(_, boarding)] = ride_support.controls(frames:)
  let #(state, left) = ride_support.leave(state:)
  let assert [#(_, leaving)] =
    ride_support.controls(frames: connection_support.written(taken: left))
  assert leaving != boarding
  let #(state, _) = ride_support.echo_back(state:, value: boarding)
  let #(state, early) = ride_support.ride_to_the_course(state:)
  assert connection_support.moves_told(early) == []
  let #(state, _) = ride_support.echo_back(state:, value: leaving)
  let #(_, moved) = ride_support.ride_to_the_course(state:)
  assert list.length(connection_support.moves_told(moved)) == 1
}
