//// What a viewer's connection writes of a rider it shows, which is unit 9 here. Expected
//// values come from these places:
//// - `opcode.0x262.mount`, `opcode.0x86f`, `opcode.0x638`: a mount is created, its rider
////   seated on it and put on it, a Platform of the mount at position and rotation 0. A
////   passenger the client does not hold is not seated, so the rider's own create comes first.
////   The reset bit, which both Platform changes set as the rider's own client gets them,
////   ends a blend and stands the unit where it is before the commands (`0x1405b3cf0`).
//// - `opcode.0x8c7`, `opcode.0x355`: leaving. Removing the rider's unit does not remove the
////   mount (`0x1403d9590`).
//// - `ItemSlot.mount_slots`: slot 65 holds the board a hoverboard shows on its rider.
//// - The order (off the platform, the seat, the mount's end, and a late viewer's rider before
////   the mount) is bezgelor's.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/item_visual
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_mount
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/vehicle_seat.{VehicleSeat}
import genesis_prime/data/message/vehicle_seat_left.{VehicleSeatLeft}
import genesis_prime/data/message/vehicle_seat_taken.{VehicleSeatTaken}
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/generation
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionEvent, type Event}
import genesis_prime/shared/spell/ride
import genesis_prime/shared/unit/move_stamp.{type Move}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{Appeared}
import genesis_prime/unit/exchange.{type Answer, type Message}
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import support/connection_rule_support as rule_support
import support/game_connection_support.{
  Appears, AppearsLater, MapSaysGone, Removes,
} as connection_support
import support/game_wire_support
import support/ride_support
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

/// The rider's unit id at its viewer.
const rider = 9

const server_time = 7

/// An id past the last row of Creature2.
const no_creature = Creature2Id(262_143)

/// The frames that tell a viewer of a ride and its moves, by id.
const create = 0x0262

const seat_taken = 0x086F

const moved = 0x0638

const seat_left = 0x08C7

const removed = 0x0355

const visuals = 0x0933

/// The training hoverboard as the `count`th mount of the rider.
fn board(count count: Int) -> ride.Ride {
  ride.Ride(
    key: ride.Key(cast_id: 7 + count, effect_id: Spell4EffectsId(224_965)),
    mount: ride_support.board(),
    unit_id: unit_id_range.mount_unit_id(rider:, count:),
  )
}

/// A ground mount (Spell4Effects 4742, Creature2 8725), which has no board.
fn ground(count count: Int) -> ride.Ride {
  ride.Ride(
    key: ride.Key(cast_id: 7 + count, effect_id: Spell4EffectsId(4742)),
    mount: ride_support.ground(),
    unit_id: unit_id_range.mount_unit_id(rider:, count:),
  )
}

fn told(ride ride: ride.Ride) -> ride.Ridden {
  ride.Ridden(ride:, level: 3, faction_id: 166)
}

fn place(x x: Float, yaw yaw: Float) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x:,
      y: -853.5,
      z: -560.0,
      facing: start_place.Facing(yaw:, pitch: 0.0, roll: 0.0),
    )
    as "World 3460 is a world"
  place
}

/// A move of the rider with the ride and the place it says.
fn move(
  ride ride: Option(ride.Ridden),
  at place: Place,
  commands commands: List(RelayedMovement),
) -> Move {
  move_stamp.Move(
    ..connection_support.moving(
      unit_id: rider,
      generation: generation.first(),
      server_time_ms: server_time,
      commands:,
    ),
    ride:,
    place:,
  )
}

/// The move a start and an end of a ride are told with: the rider's place alone.
fn placed(ride ride: Option(ride.Ridden), at place: Place) -> Move {
  move(ride:, at: place, commands: in_world_move.commands(place:))
}

/// The rider's 0x262 with its ride.
fn riding_appears(
  ride ride: ride.Ride,
  at place: Place,
) -> Event(ConnectionEvent(Message, Answer)) {
  let assert Appeared(..) as bare =
    connection_support.appeared(
      unit: connection_support.another_unit(),
      generation: generation.first(),
    )
  connection_support.sent_by_a_peer(connection_support.news_of(
    unit_id: rider,
    news: Appeared(..bare, ride: Some(told(ride)), place:),
  ))
}

fn fed(
  state state: game_connection.State,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> #(game_connection.State, List(Frame)) {
  let #(state, taken) = connection_support.feed(state:, event:)
  #(state, connection_support.written(taken:))
}

fn sent(
  state state: game_connection.State,
  move move: Move,
) -> #(game_connection.State, List(Frame)) {
  fed(state:, event: connection_support.sent_by_a_mover(move))
}

/// A viewer that shows the rider on foot.
fn viewing() -> game_connection.State {
  fed(
    state: connection_support.in_world(),
    event: connection_support.event_of(Appears),
  ).0
}

fn movements(frames: List(Frame)) -> List(unit_movement.UnitMovement) {
  connection_support.decoded(
    frames,
    unit_movement.message_id,
    unit_movement.decode,
  )
}

/// The display each 0x933 of the frames puts in the rider's ItemSlot 65.
fn boards(frames: List(Frame)) -> List(Int) {
  connection_support.decoded(
    frames,
    unit_item_visuals_changed.message_id,
    unit_item_visuals_changed.decode,
  )
  |> list.filter(fn(changed) { changed.unit_id == rider })
  |> list.flat_map(fn(changed) { changed.item_visuals })
  |> list.filter(fn(visual: item_visual.ItemVisual) { visual.slot == 65 })
  |> list.map(fn(visual) { visual.display_id })
}

/// Where the viewer's picture has the rider.
fn pictured(state: game_connection.State) -> #(Float, Float) {
  let assert Some(entered) = unit_driver.unit_of(state:)
    as "the viewer is in the world"
  let assert Ok(shown.ShownPlayer(state: player)) =
    dict.get(entered.shown, rider)
    as "the rider is a shown player"
  let assert Some(place) = player.place as "the rider has a place"
  #(start_place.x(place), start_place.z(place))
}

/// The rider's 0x638 that puts it on the mount.
fn onto(mount_unit_id: Int) -> unit_movement.UnitMovement {
  UnitMovement(
    unit_id: rider,
    server_time:,
    reset_movement: 1,
    kept: 0,
    commands: [
      relayed_movement.Platform(MovementPlatform(unit_id: mount_unit_id)),
      relayed_movement.Position(UnitPositionCommand(x: 0, y: 0, z: 0, blends: 0)),
      relayed_movement.Rotation(MovementRotation(
        yaw: 0,
        pitch: 0,
        roll: 0,
        blends: 0,
      )),
    ],
  )
}

/// The rider's 0x638 that takes it off the mount and puts it at `place`.
fn off(place: Place) -> unit_movement.UnitMovement {
  UnitMovement(
    unit_id: rider,
    server_time:,
    reset_movement: 1,
    kept: 0,
    commands: [
      relayed_movement.Platform(MovementPlatform(unit_id: 0)),
      ..in_world_move.commands(place:)
    ],
  )
}

/// A move as the viewer relays it, under `unit_id`.
fn relayed(unit_id: Int, move: Move) -> unit_movement.UnitMovement {
  UnitMovement(
    unit_id:,
    server_time:,
    reset_movement: 0,
    kept: 0,
    commands: move.commands,
  )
}

/// The commands of a mount's create that put it at `place`.
fn standing_commands(place: Place) -> List(start_movement.StartMovement) {
  let #(position, rotation) = player_unit.standing(place:)
  [start_movement.Position(position), start_movement.Rotation(rotation)]
}

pub fn a_viewer_sees_a_ride_begin_before_its_first_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let start = placed(ride: Some(told(mount)), at: place(x: 30.0, yaw: 1.5))
  let #(state, frames) = sent(state: viewing(), move: start)
  assert cast_support.ids(frames) == [create, seat_taken, moved, visuals, moved]
  let assert [created] = ride_support.mounts(frames:)
  assert #(
      created.unit_id,
      created.creature_id,
      created.vehicle_id,
      created.owner_unit_id,
      created.seats,
    )
    == #(mount.unit_id, ride_support.hoverboard, 536, rider, [])
  assert list.all(standing_commands(place(x: 30.0, yaw: 1.5)), list.contains(
    created.tail.movement_commands,
    _,
  ))
    as "the mount is made where the rider is"
  assert connection_support.decoded(
      frames,
      vehicle_seat_taken.message_id,
      vehicle_seat_taken.decode,
    )
    == [
      VehicleSeatTaken(
        vehicle_unit_id: mount.unit_id,
        seat: VehicleSeat(
          seat_type: 0,
          seat_position: 0,
          passenger_unit_id: rider,
        ),
      ),
    ]
  assert movements(frames)
    == [onto(mount.unit_id), relayed(mount.unit_id, start)]
  let next = placed(ride: Some(told(mount)), at: place(x: 45.0, yaw: 1.5))
  let #(state, frames) = sent(state:, move: next)
  assert movements(frames) == [relayed(mount.unit_id, next)]
  assert pictured(state) == #(45.0, -560.0)
    as "a heal or a strike finds the rider where the mount is"
}

pub fn a_late_viewer_sees_the_rider_and_then_the_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let at = place(x: 30.0, yaw: 1.5)
  let #(_, frames) =
    fed(state: connection_support.in_world(), event: riding_appears(mount, at:))
  assert cast_support.ids(frames)
    == [create, create, seat_taken, moved, visuals]
  let assert [first, second, ..] = frames
  let assert Ok(player) = unit_create_player.decode(first.body)
  assert player.unit_id == rider as "the client holds the passenger first"
  let assert Ok(created) = unit_create_mount.decode(second.body)
  assert created.unit_id == mount.unit_id
  assert list.all(standing_commands(at), list.contains(
    created.tail.movement_commands,
    _,
  ))
  assert movements(frames) |> list.map(fn(frame) { frame.unit_id }) == [rider]
}

pub fn a_viewer_who_arrives_as_the_ride_ends_keeps_no_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let end = placed(ride: None, at: place(x: 45.0, yaw: 1.5))
  let #(state, held) = sent(state: connection_support.in_world(), move: end)
  assert held == []
  let #(state, frames) =
    fed(state:, event: riding_appears(mount, at: place(x: 30.0, yaw: 1.5)))
  assert cast_support.ids(frames)
    == [
      create, create, seat_taken, moved, visuals, moved, seat_left, removed,
      visuals, moved,
    ]
  assert game_wire_support.destroyed_units(frames) == [mount.unit_id]
  let next = placed(ride: None, at: place(x: 50.0, yaw: 1.5))
  let #(_, frames) = sent(state:, move: next)
  assert movements(frames) == [relayed(rider, next)]
}

pub fn a_viewer_sees_the_rider_get_off_where_the_mount_stood_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let #(state, _) =
    sent(
      state: viewing(),
      move: placed(ride: Some(told(mount)), at: place(x: 30.0, yaw: 0.5)),
    )
  let at = place(x: 45.0, yaw: 2.5)
  let end = placed(ride: None, at:)
  let #(state, frames) = sent(state:, move: end)
  assert cast_support.ids(frames) == [moved, seat_left, removed, visuals, moved]
  assert movements(frames) == [off(at), relayed(rider, end)]
  assert connection_support.decoded(
      frames,
      vehicle_seat_left.message_id,
      vehicle_seat_left.decode,
    )
    == [
      VehicleSeatLeft(vehicle_unit_id: mount.unit_id, passenger_unit_id: rider),
    ]
  assert game_wire_support.destroyed_units(frames) == [mount.unit_id]
  let next =
    move(ride: None, at: place(x: 46.0, yaw: 2.5), commands: [
      relayed_movement.Mode(MovementMode(mode: 3)),
    ])
  let #(_, frames) = sent(state:, move: next)
  assert movements(frames) == [relayed(rider, next)]
}

pub fn a_rider_who_leaves_sight_takes_the_mount_along_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  list.each([Removes, MapSaysGone], fn(leaving) {
    let #(state, _) =
      sent(
        state: viewing(),
        move: placed(ride: Some(told(mount)), at: place(x: 30.0, yaw: 0.5)),
      )
    let #(state, frames) =
      fed(state:, event: connection_support.event_of(leaving))
    assert game_wire_support.destroyed_units(frames) == [mount.unit_id, rider]
    // The ride is forgotten with the unit: a rider shown again on foot has no mount to
    // take away.
    case leaving {
      Removes -> {
        let #(state, frames) =
          fed(state:, event: connection_support.event_of(AppearsLater))
        assert cast_support.ids(frames) == [create]
        let later =
          move_stamp.Move(
            ..placed(ride: None, at: place(x: 45.0, yaw: 0.5)),
            generation: generation.after(generation: generation.first()),
          )
        let #(_, frames) = sent(state:, move: later)
        assert movements(frames) == [relayed(rider, later)]
        assert cast_support.ids(frames) == [moved]
      }
      _ -> Nil
    }
  })
}

pub fn a_viewer_that_lost_moves_shows_the_ride_of_the_next_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let at = place(x: 30.0, yaw: 1.5)
  let turning = [relayed_movement.Mode(MovementMode(mode: 3))]
  list.each([in_world_move.commands(place: at), turning], fn(commands) {
    let next = move(ride: Some(told(mount)), at:, commands:)
    let #(state, frames) = sent(state: viewing(), move: next)
    assert cast_support.ids(frames)
      == [create, seat_taken, moved, visuals, moved]
    assert movements(frames)
      == [onto(mount.unit_id), relayed(mount.unit_id, next)]
    let assert [created] = ride_support.mounts(frames:)
    assert list.all(standing_commands(at), list.contains(
      created.tail.movement_commands,
      _,
    ))
      as "a move with no position still says where the rider is"
    // The end was lost too: the next move says the rider is on foot.
    let walking = move(ride: None, at:, commands: turning)
    let #(_, frames) = sent(state:, move: walking)
    assert cast_support.ids(frames)
      == [moved, seat_left, removed, visuals, moved]
    assert movements(frames) == [off(at), relayed(rider, walking)]
  })
}

pub fn a_mount_that_cannot_be_made_leaves_the_rider_on_foot_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount =
    ride.Ride(
      ..ground(count: 0),
      mount: ride.Mount(..ride_support.ground(), creature_id: no_creature),
    )
  let at = place(x: 30.0, yaw: 1.5)
  let start = placed(ride: Some(told(mount)), at:)
  let #(state, taken) =
    connection_support.feed(
      state: viewing(),
      event: connection_support.sent_by_a_mover(start),
    )
  assert movements(connection_support.written(taken:))
    == [relayed(rider, start)]
  assert cast_support.ids(connection_support.written(taken:)) == [moved]
  assert list.length(rule_support.logs_of(step: taken, level: step.LogError))
    == 1
  // The next move of the same ride tries no mount again, and the end leaves none.
  let #(state, taken) =
    connection_support.feed(
      state:,
      event: connection_support.sent_by_a_mover(start),
    )
  assert rule_support.logs_of(step: taken, level: step.LogError) == []
  let #(_, frames) = sent(state:, move: placed(ride: None, at:))
  assert cast_support.ids(frames) == [moved]
}

pub fn another_mount_replaces_the_first_in_a_viewers_sight_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = board(count: 0)
  let second = ground(count: 1)
  let at = place(x: 30.0, yaw: 1.5)
  let #(state, _) =
    sent(state: viewing(), move: placed(ride: Some(told(first)), at:))
  let replacing = placed(ride: Some(told(second)), at:)
  let #(state, frames) = sent(state:, move: replacing)
  assert cast_support.ids(frames)
    == [moved, seat_left, removed, visuals, create, seat_taken, moved, moved]
  assert game_wire_support.destroyed_units(frames) == [first.unit_id]
  assert movements(frames)
    == [off(at), onto(second.unit_id), relayed(second.unit_id, replacing)]
  // The mount takes its rider's level: a level gained is no new ride.
  let levelled =
    placed(
      ride: Some(ride.Ridden(ride: second, level: 4, faction_id: 166)),
      at:,
    )
  let #(_, frames) = sent(state:, move: levelled)
  assert cast_support.ids(frames) == [moved]
  assert movements(frames) == [relayed(second.unit_id, levelled)]
}

pub fn a_board_shows_on_the_rider_for_every_viewer_test() -> Nil {
  use <- owned_test.run(60_000)
  let mount = board(count: 0)
  let at = place(x: 30.0, yaw: 1.5)
  let #(state, started) =
    sent(state: viewing(), move: placed(ride: Some(told(mount)), at:))
  assert boards(started) == [8581] as "Spell4Effects 224965's dataBits04"
  let #(_, ended) = sent(state:, move: placed(ride: None, at:))
  assert boards(ended) == [0]
    as "opcode.0x933.empty_display: display 0 empties the slot"
  let #(_, late) =
    fed(state: connection_support.in_world(), event: riding_appears(mount, at:))
  assert boards(late) == [8581]
  let #(state, grounded) =
    sent(
      state: viewing(),
      move: placed(ride: Some(told(ground(count: 0))), at:),
    )
  assert list.contains(cast_support.ids(grounded), create)
  let #(_, left) = sent(state:, move: placed(ride: None, at:))
  assert !list.contains(cast_support.ids(list.append(grounded, left)), visuals)
}
