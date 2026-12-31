//// What a viewer is told of a platform that moves (`genesis_prime/unit/sight/viewers`): its 0x262, then a 0x638
//// with its path, and the 0x638 again at the client's first terrain-ready report. Expected values come from these
//// places.
//// - `opcode.0x638`: the two bits are 0, so nothing of the unit is reset and it is not lifted onto the ground;
////   kind 0 is the time, kind 24 the state, kind 14 the yaw, pitch and roll and kind 5 the path
////   (`movement_command.kind_5.fields`, speed -1 the spline's own timing).
//// - Spline2 12025, the lift to a generator's ledge in Grimvault: its nodes hold a turn about the upright of
////   quaternion (0, -0.5169144, 0, 0.8560371), a yaw of -1.086485; it stands 3 s at its first travelled node
////   (y -936.760), reaches the second (y -890.025) at 6.124 s and the third (y -884.397) at 6.531 s, stands 3 s at
////   the last and comes back the same way, so a turn there and back takes 20.285 s.
//// - The lift starts from the map's clock: at the clock's origin it is at its spawn's node.

import bots/bot_frames
import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_movement.{type UnitMovement}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import genesis_prime/shared/creature/creature_route.{type Route}
import genesis_prime/shared/creature/creature_route_book.{SpawnRoute}
import genesis_prime/shared/creature/static_object.{type Created, StaticObject}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/out
import genesis_prime/unit/sight/frames
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None}
import gleam/string
import root/unit_take_support
import support/character_tables
import support/owned_key
import tools/owned_test

const path = 12_025

/// The lift's spawn and unit.
const lift_spawn = 1

const lift_unit = 70

/// A platform whose spawn has no path.
const still_spawn = 2

const still_unit = 71

/// The first travelled node of the lift's path.
const foot = #(1568.092, -936.76, -1368.0)

/// A turn there and back.
const turn_ms = 20_285

/// The last travelled node of the lift's path, on the ledge, where the path stands 3 s from 7.142 s on.
const ledge = #(1581.309, -884.397, -1374.961)

/// The unit settings over a content key that holds the lift's route, and the route, for a spawn at the foot.
fn scene() -> #(UnitSettings, Route) {
  scene_at(spawn: foot)
}

/// `scene` for a spawn that stands at the place given.
fn scene_at(spawn spawn: #(Float, Float, Float)) -> #(UnitSettings, Route) {
  let tables = character_tables.content_tables()
  let assert Ok(book) =
    creature_route_book.build(
      routes: [
        SpawnRoute(
          spawn_id: lift_spawn,
          world_id: 1061,
          spline_id: path,
          mode: 6,
          speed: -1.0,
          offset: #(0.0, 0.0, 0.0),
        ),
      ],
      places: dict.from_list([#(lift_spawn, spawn)]),
      splines: spline2.all(tables),
      nodes: spline2_node.all(tables),
    )
    as "the lift's path is a route"
  let key = owned_key.new_fixture_key()
  creature_route_book.put(key:, book:)
  let settings = world_entry_support.unit_settings()
  let assert Ok(route) = creature_route_book.route(book:, spawn_id: lift_spawn)
    as "the book holds the lift"
  #(
    UnitSettings(
      ..settings,
      tables: table_store.with_content(tables: settings.tables, key:),
    ),
    route,
  )
}

/// A player in the world whose map's clock began at 0.
fn player() -> unit_state.State {
  unit_state.State(..unit_take_support.entered(), clock_origin_ms: 0)
}

/// The 0x262 of an Eldan Elevator (Creature2 43196) standing at the foot of the path as the unit given.
fn platform(spawn spawn: Int, unit unit: Int) -> #(spawn_id.SpawnId, Created) {
  let assert Ok(place) =
    start_place.place(
      world_id: 1061,
      world_zone_id: 2127,
      x: foot.0,
      y: foot.1,
      z: foot.2,
      facing: start_place.unturned,
    )
    as "a place in Grimvault"
  #(
    SpawnId(spawn),
    static_object.create(
      object: StaticObject(
        id: SpawnId(spawn),
        unit_type: static_object.Platform,
        creature_id: Creature2Id(43_196),
        place:,
        level: None,
        health: None,
        faction_id: 219,
        base_faction_id: 219,
        display_info_id: 25_552,
        outfit_info_id: 0,
        checklist_index: 0,
        world_object_id: 0,
        world_socket_id: 0,
        visibility: None,
      ),
      unit_id: unit,
      stand: None,
      server_time_estimate_start: 0,
    ),
  )
}

/// The unit and what it writes when the map says its player sees the objects at `monotonic_ms`.
fn seeing(
  entered entered: unit_state.State,
  settings settings: UnitSettings,
  units units: List(#(spawn_id.SpawnId, Created)),
  monotonic_ms monotonic_ms: Int,
) -> #(unit_state.State, List(Frame)) {
  let #(after, outs) =
    viewers.map_sent(
      entered:,
      unit_settings: settings,
      now: step.Now(monotonic_ms:, filetime: 0),
      notice: map_message.ObjectsSeen(units:),
    )
  #(after, out.frames(outs:))
}

/// What the unit writes at its client's first 0xF2.
fn terrain_ready(
  entered entered: unit_state.State,
  settings settings: UnitSettings,
  monotonic_ms monotonic_ms: Int,
) -> List(Frame) {
  let #(_, outs) =
    unit_take_support.take_under(
      state: entered,
      input: unit_input.Intended(
        intent_unit.Moving(
          movement: intent_unit.TerrainReady(loaded: TerrainLoaded(
            world_zone_id: 2127,
          )),
        ),
      ),
      monotonic_ms:,
      unit_settings: settings,
    )
  out.frames(outs:)
}

/// The 0x638s among the frames.
fn movements(written: List(Frame)) -> List(UnitMovement) {
  bot_frames.decoded(written, unit_movement.message_id, unit_movement.decode)
}

/// The command time and the path of a 0x638 that carries one.
fn walk_of(message: UnitMovement) -> #(Int, MovementKind5) {
  let assert [time] =
    list.filter_map(message.commands, fn(command) {
      case command {
        relayed_movement.Time(MovementTime(time:)) -> Ok(time)
        _ -> Error(Nil)
      }
    })
    as "one time"
  let assert [walk] =
    list.filter_map(message.commands, fn(command) {
      case command {
        relayed_movement.SplineWalk(walk) -> Ok(walk)
        _ -> Error(Nil)
      }
    })
    as "one path"
  #(time, walk)
}

/// Where a client that took the message puts the lift when its clock reads `at_ms`: it counts the path's time from
/// the command's time.
fn drawn(
  route: Route,
  message: UnitMovement,
  at_ms: Int,
) -> #(Float, Float, Float) {
  let #(time, walk) = walk_of(message)
  creature_route.drawn_at(route:, elapsed_ms: walk.time_offset + at_ms - time)
}

pub fn a_lift_is_told_its_path_after_its_create_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, _) = scene()
  let #(_, written) =
    seeing(
      entered: player(),
      settings:,
      units: [platform(spawn: lift_spawn, unit: lift_unit)],
      monotonic_ms: 5000,
    )
  let assert [created, moved] = written as "the create, then the path"
  assert created
    == frames.object_created_frame(
      unit: platform(spawn: lift_spawn, unit: lift_unit).1,
    )
  assert moved.message_id == unit_movement.message_id
  let assert [message] = movements([moved]) as "one 0x638"
  assert #(message.unit_id, message.reset_movement, message.kept)
    == #(lift_unit, 0, 0)
    as "the lift, with both bits 0"
  let assert [
    relayed_movement.Time(MovementTime(time: 5000)),
    relayed_movement.StateFlags(MovementStateFlags(flags: 0)),
    relayed_movement.Rotation(MovementRotation(yaw:, pitch:, roll:, blends: 0)),
    relayed_movement.SplineWalk(walk),
  ] = message.commands
    as {
      "the time, state 0, the facing and the path: " <> string.inspect(message)
    }
  let is = fn(bits, radians) {
    float.loosely_equals(
      game_client.finite(bits),
      with: radians,
      tolerating: 0.001,
    )
  }
  assert is(yaw, -1.086485) && is(pitch, 0.0) && is(roll, 0.0)
    as "the path's facing"
  assert walk
    == movement_kind_5.MovementKind5(
      spline_id: path,
      speed: float32.to_bits(-1.0),
      start_position: 0,
      offset_x: 0,
      offset_y: 0,
      offset_z: 0,
      mode: 6,
      time_offset: 5000,
      blends: 0,
      unread_11: 0,
      unread_12: 0,
    )
}

/// Each row is the time of a turn there and back at which both players look, and the height the path's nodes give.
pub fn two_players_who_meet_a_lift_40_seconds_apart_see_it_at_one_height_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, route) = scene()
  let told = fn(monotonic_ms) {
    let #(_, written) =
      seeing(
        entered: player(),
        settings:,
        units: [platform(spawn: lift_spawn, unit: lift_unit)],
        monotonic_ms:,
      )
    let assert [message] = movements(written) as "the lift's path"
    message
  }
  let first = told(1000)
  let second = told(41_000)
  list.each(
    [
      #("at the foot", 1000, -936.76),
      #("on the way up, at the second node", 6124, -890.025),
      #("at the top", 10_000, -884.397),
      #("on the way down, at the second node", turn_ms - 6124, -890.025),
    ],
    fn(row) {
      let #(where, in_turn_ms, height) = row
      // The third turn there and back since the clock's origin: after both players met the lift.
      let at_ms = 3 * turn_ms + in_turn_ms
      let early = drawn(route, first, at_ms)
      let late = drawn(route, second, at_ms)
      assert float.loosely_equals(early.1, with: height, tolerating: 0.05)
        as {
          where <> ", for the player who came first: " <> string.inspect(early)
        }
      assert float.loosely_equals(late.1, with: early.1, tolerating: 0.05)
        as {
          where <> ", for the one who came 40 s later: " <> string.inspect(late)
        }
    },
  )
}

/// The map's clock began below zero, as the runtime's monotonic clock does, and the spawn stands at the path's last
/// travelled node: the lift is at that node at the clock's origin.
pub fn a_lift_of_a_later_node_is_drawn_from_a_clock_that_began_below_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, route) = scene_at(spawn: ledge)
  let origin = -576_460_751_000
  let #(_, written) =
    seeing(
      entered: unit_state.State(..player(), clock_origin_ms: origin),
      settings:,
      units: [platform(spawn: lift_spawn, unit: lift_unit)],
      monotonic_ms: origin + 41_000,
    )
  let assert [message] = movements(written) as "the lift's path"
  assert walk_of(message).0 == 41_000 as "the map's time, from its origin"
  list.each(
    [
      #("at the spawn's node", 1000, -884.397),
      #("at the foot", 11_000, -936.76),
    ],
    fn(row) {
      let #(where, in_turn_ms, height) = row
      let lift = drawn(route, message, 3 * turn_ms + in_turn_ms)
      assert float.loosely_equals(lift.1, with: height, tolerating: 0.05)
        as { where <> ": " <> string.inspect(lift) }
    },
  )
}

pub fn a_lift_is_told_again_at_the_first_terrain_ready_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, _) = scene()
  let #(entered, _) =
    seeing(
      entered: player(),
      settings:,
      units: [platform(spawn: lift_spawn, unit: lift_unit)],
      monotonic_ms: 1000,
    )
  let assert [message] =
    movements(terrain_ready(entered:, settings:, monotonic_ms: 7000))
    as "the lift's path again"
  let #(time, walk) = walk_of(message)
  assert #(message.unit_id, time, walk.spline_id, walk.time_offset)
    == #(lift_unit, 7000, path, 7000)
    as "from where the lift is then"
}

pub fn an_object_with_no_path_is_told_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, _) = scene()
  let #(entered, written) =
    seeing(
      entered: player(),
      settings:,
      units: [platform(spawn: still_spawn, unit: still_unit)],
      monotonic_ms: 1000,
    )
  assert movements(written) == []
  assert movements(terrain_ready(entered:, settings:, monotonic_ms: 2000)) == []
}

pub fn a_lift_the_player_no_longer_sees_is_not_told_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(settings, _) = scene()
  let #(entered, _) =
    seeing(
      entered: player(),
      settings:,
      units: [platform(spawn: lift_spawn, unit: lift_unit)],
      monotonic_ms: 1000,
    )
  let #(entered, _) =
    viewers.map_sent(
      entered:,
      unit_settings: settings,
      now: step.Now(monotonic_ms: 2000, filetime: 0),
      notice: map_message.ObjectsUnseen(unit_ids: [lift_unit]),
    )
  assert movements(terrain_ready(entered:, settings:, monotonic_ms: 3000)) == []
}
