//// What the tests of the sitting bot's checks of a creature's walk (checks 1, 3, 4, 10 and 12b) share: the kind 5 a
//// server writes for a routed creature, the 0x0638 frame that carries it, and the two spline tables' fixture rows
//// (Spline2 7149, the route of Creature2 25828 whose eight nodes check 1 rebuilds, the four routes of Creature2 24054
//// that checks 3 and 4 scan, the four routes of the hounds beside their masters that check 10 reads and the loop of
//// the Bruiser and the crash survivor that check 12b reads).

import bots/sitting_bot/creature_watch
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_float_vector.{MovementFloatVector}
import genesis_prime/data/message/movement_kind_5.{
  type MovementKind5, MovementKind5,
}
import genesis_prime/data/message/movement_path.{MovementPath}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, Path, Position, SplineWalk, Time,
}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/result
import support/fixture_tables
import support/message_support
import support/planted_table

/// The spline the Explosives Expert (Creature2 25828) walks.
pub const spline = 7149

/// The speed of the walks of Creature2 24054's spawns in the play database, 2.5 units a second.
pub const striker_speed = 2.5

/// The speed of the walks of Creature2 25676's and 25677's spawns (the issue names the play database's spawns 58746 to
/// 58753), 3.0 units a second.
pub const pair_speed = 3.0

/// The speed of the walks of Creature2 11945's and 51912's spawns 18138 and 18685 in the play database, 10.0 units a
/// second.
pub const loop_speed = 10.0

/// No offset from the spline, in the kind 5's half-float bits.
pub const no_offset = #(0, 0, 0)

/// The offset of a hound's walk (Creature2 25676; the issue names the play database's spawns 58746 to 58753 as the
/// evidence of its walks and its master's): (2, 0, 4), as the half floats' bits 0x4000, 0 and 0x4400.
pub const hound_offset = #(0x4000, 0, 0x4400)

/// The speed of the walks of check 1's tests, 10.0 units a second.
const speed = 10.0

/// A kind 5 of `spline_id` at the walk mode and time offset, at 10.0 units a second, from the start of the spline
/// (start position 0), with no offset from the spline.
pub fn kind_5(
  spline_id spline_id: Int,
  mode mode: Int,
  time_offset time_offset: Int,
) -> MovementKind5 {
  kind_5_at(spline_id:, mode:, time_offset:, speed:)
}

/// A kind 5 as `kind_5` makes it, at `speed` units a second.
pub fn kind_5_at(
  spline_id spline_id: Int,
  mode mode: Int,
  time_offset time_offset: Int,
  speed speed: Float,
) -> MovementKind5 {
  MovementKind5(
    spline_id:,
    speed: float32.to_bits(speed),
    start_position: 0,
    offset_x: 0,
    offset_y: 0,
    offset_z: 0,
    mode:,
    time_offset:,
    blends: 0,
    unread_11: 0,
    unread_12: 0,
  )
}

/// A kind 5 as `kind_5_at` makes it, drawn beside the spline by an offset of these three half floats' bits.
pub fn kind_5_beside(
  spline_id spline_id: Int,
  mode mode: Int,
  time_offset time_offset: Int,
  speed speed: Float,
  offset offset: #(Int, Int, Int),
) -> MovementKind5 {
  MovementKind5(
    ..kind_5_at(spline_id:, mode:, time_offset:, speed:),
    offset_x: offset.0,
    offset_y: offset.1,
    offset_z: offset.2,
  )
}

/// The commands of a walk as the server writes them: the Time of the walk, then the kind 5.
pub fn walk(
  time time: Int,
  kind_5 kind_5: MovementKind5,
) -> List(RelayedMovement) {
  [Time(MovementTime(time:)), SplineWalk(kind_5)]
}

/// The commands of a 0x0638 that puts the unit at a place (a kind 2) at `time`: a move of the unit that holds no kind 5.
pub fn placed(time time: Int) -> List(RelayedMovement) {
  [
    Time(MovementTime(time:)),
    Position(UnitPositionCommand(x: 0, y: 0, z: 0, blends: 0)),
  ]
}

/// The commands of a 0x0638 that runs the unit along a path of two points (a kind 4, at 5.0 units a second as a half
/// float) from `time`: a move of the unit that holds no kind 5.
pub fn ran(time time: Int) -> List(RelayedMovement) {
  [
    Time(MovementTime(time:)),
    Path(MovementPath(
      points: [
        MovementFloatVector(x: 0, y: 0, z: 0),
        MovementFloatVector(x: float32.to_bits(5.0), y: 0, z: 0),
      ],
      speed: 0x4500,
      path_type: 0,
      mode: 0,
    )),
  ]
}

/// The 0x0638 of the unit with the commands, written by the generated encoder. Its server time is the Time the
/// commands carry, or 0 when they carry none.
pub fn walk_frame(
  unit_id unit_id: Int,
  commands commands: List(RelayedMovement),
) -> Frame {
  let server_time =
    list.find_map(commands, fn(command) {
      case command {
        Time(MovementTime(time:)) -> Ok(time)
        _ -> Error(Nil)
      }
    })
    |> result.unwrap(0)
  message_support.encoded_frame(
    0x0638,
    unit_movement.encode(UnitMovement(
      unit_id:,
      server_time:,
      reset_movement: 0,
      kept: 1,
      commands:,
    )),
  )
}

/// The committed fixture rows of the two spline tables: the Spline2 rows and the Spline2Node rows, read as the bot
/// reads the client's folder.
pub fn fixture_rows() -> #(List(Spline2), List(Spline2Node)) {
  let entries = [spline2.entry(), spline2_node.entry()]
  use folder <- planted_table.in_folder(
    list.map(entries, fn(entry) { fixture_tables.file(store.schema(entry)) }),
  )
  let assert Ok(tables) =
    store.read(from: folder, entries:, requirements: [], derivations: [])
    as "the two spline tables of the fixture load"
  #(spline2.all(tables), spline2_node.all(tables))
}

/// The routes the bot holds from the fixture rows, the splines the bot names (`creature_watch.named_splines`).
pub fn fixture_routes() -> creature_watch.Routes {
  let #(splines, nodes) = fixture_rows()
  creature_watch.routes_from(
    splines:,
    nodes:,
    named: creature_watch.named_splines,
  )
}
