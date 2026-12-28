//// An Exile beside the tutorial's Hoverboard Projector on a running game connection, and what
//// the tests of a ride do with it: use the projector, answer a 0x636, move, ask to get off
//// and read the frames. Creature2 73419 is the projector; its activate spell 86744 casts for
//// 1,500 ms and its Proxy casts 85562, whose row 224965 is the SummonMount of Creature2 58424.

import bots/game_client
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/unit_create_mount.{type UnitCreateMount}
import genesis_prime/data/message/unit_movement.{type UnitMovement}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep, OwnEvent}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import shared/player/departures_support
import support/client_tables
import support/game_connection_support as connection_support
import support/quest_support

/// `Creature2.73419`, the Hoverboard Hologram Projector.
pub const projector = 73_419

/// `Creature2.58424`, the hoverboard.
pub const hoverboard = 58_424

/// The unit id of the tests' player.
pub const rider = connection_support.own_unit_id

/// The place the rider rides to: a point beside WorldLocation2 51734, the tutorial course.
pub const course_x = 30.0

pub const course_y = -853.5

pub const course_z = -560.0

/// The Exile's Combat Simulation (Quest2 10527) with the objectives before the hoverboard
/// done: 21321 and 21322.
/// The plan of a mount's spell, alone, on the client's tables.
pub fn planned(spell4_id spell4_id: Int) -> spell_plan.Spell {
  let tables = client_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as "the mount spell is planned"
  spell
}

pub fn quest() -> store.QuestRow {
  quest_support.active(
    quest_id: 10_527,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 3,
    progress: [1, 1, 0, 0, 0],
  )
}

pub fn at_the_projector() -> game_connection.State {
  departures_support.seeing(
    state: connection_support.in_world_as_exile_holding(quests: [quest()]),
    creature_id: projector,
  )
}

pub fn frames_of(steps steps: List(ConnectionStep(Request))) -> List(Frame) {
  list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
}

/// The projector used at the connection's clock 0 and its casts run: the rider and every
/// frame written.
pub fn boarded() -> #(game_connection.State, List(Frame)) {
  let #(state, started) =
    departures_support.press_at(state: at_the_projector(), ms: 0)
  let #(state, _, steps) =
    connection_support.casts_left(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: 0),
      until_ms: 5000,
      steps: [started],
    )
  #(state, frames_of(steps:))
}

/// The mounts the frames create.
pub fn mounts(frames frames: List(Frame)) -> List(UnitCreateMount) {
  connection_support.decoded(
    frames,
    unit_create_mount.message_id,
    unit_create_mount.decode,
  )
}

/// The 0x638s of the frames that are of the unit.
pub fn movements_of(
  frames frames: List(Frame),
  unit_id unit_id: Int,
) -> List(UnitMovement) {
  connection_support.decoded(
    frames,
    unit_movement.message_id,
    unit_movement.decode,
  )
  |> list.filter(fn(movement) { movement.unit_id == unit_id })
}

/// The echo value and unit of each 0x636 of the frames, in order.
pub fn controls(frames frames: List(Frame)) -> List(#(Int, Int)) {
  connection_support.decoded(
    frames,
    client_control_granted.message_id,
    client_control_granted.decode,
  )
  |> list.map(fn(granted) { #(granted.unit_id, granted.echo_value) })
}

fn read(
  state state: game_connection.State,
  bytes bytes: BitArray,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.at(state:, ms: 6000, event: OwnEvent(step.Read(bytes)))
}

/// The client's 0x635 with the value of a 0x636.
pub fn echo_back(
  state state: game_connection.State,
  value echo_value: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) =
    client_control_echoed.encode(ClientControlEchoed(echo_value:))
    as "an echo of 32 bits fits"
  read(
    state:,
    bytes: connection_support.world_message(
      message_id: client_control_echoed.message_id,
      body:,
    ),
  )
}

/// The client's 0x01AF, the Dismount key.
pub fn leave(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  read(
    state:,
    bytes: connection_support.world_message(
      message_id: leave_ride_request.message_id,
      body: <<>>,
    ),
  )
}

/// The client's 0x637 at the point on the course.
pub fn ride_to_the_course(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  read(
    state:,
    bytes: connection_support.moves_message([
      game_client.position_command(x: course_x, y: course_y, z: course_z),
    ]),
  )
}
