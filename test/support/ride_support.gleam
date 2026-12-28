//// An Exile beside the tutorial's Hoverboard Projector on a running game connection, and what
//// the tests of a ride do with it: use the projector, answer a 0x636, move, ask to get off
//// and read the frames. Creature2 73419 is the projector; its activate spell 86744 casts for
//// 1,500 ms and its Proxy casts 85562, whose row 224965 is the SummonMount of Creature2 58424.
//// For the tests of the rules alone: that row's mount, a mount spell's plan, its cast by the
//// tests' player and the persistence pass of an input.

import bots/bot_frames
import bots/game_client
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/unit_create_mount.{type UnitCreateMount}
import genesis_prime/data/message/unit_movement.{type UnitMovement}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep, OwnEvent}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type State}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import shared/player/departures_support
import support/client_tables
import support/game_connection_support as connection_support
import support/quest_support
import unit/cast/cast_support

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

/// The mount of Spell4Effects 224965: the training hoverboard and its board.
pub fn board() -> ride.Mount {
  ride.Mount(
    creature_id: Creature2Id(hoverboard),
    vehicle_id: 536,
    board_display_id: 8581,
  )
}

/// The mount of Spell4Effects 4742 (Creature2 8725), a ground mount, which has no board.
pub fn ground() -> ride.Mount {
  ride.Mount(creature_id: Creature2Id(8725), vehicle_id: 1, board_display_id: 0)
}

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

/// The state once the tests' player has cast the spell at `ms`: the go, and the goes of its
/// delayed rows, 85563's Proxy being 1 ms behind.
pub fn started(
  state state: State,
  spell spell: spell_plan.Spell,
  at ms: Int,
) -> State {
  let #(state, effects) =
    cast.level_up_started(
      cast: state,
      caster: cast_support.caster(),
      spell:,
      now: cast_support.at(ms:),
    )
  let #(state, effects) =
    cast_support.answered_with_no_targets(state:, effects:, at: ms)
  cast_support.started_timers(effects:)
  |> list.filter(fn(timer) { timer.1 <= 10 })
  |> list.fold(state, fn(state, timer) {
    cast_support.fired(state:, timer: timer.0, at: ms + timer.1).0
  })
}

/// The state after the persistence pass of an input at `ms`, which ends what no longer holds.
pub fn persisted(state state: State, at ms: Int) -> State {
  cast.persisted(
    cast: state,
    caster: cast_support.caster(),
    now: cast_support.at(ms:),
    place_of: fn(_) { Error(Nil) },
  ).0
}

/// The Exile's Combat Simulation (Quest2 10527) with the objectives before the hoverboard
/// done: 21321 and 21322.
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
/// step.
pub fn project(
  state state: game_connection.State,
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  let #(state, started) = departures_support.press_at(state:, ms: 0)
  let #(state, _, steps) =
    connection_support.casts_left(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: 0),
      until_ms: 5000,
      steps: [started],
    )
  #(state, steps)
}

/// `project` at the projector: the rider and every frame written.
pub fn boarded() -> #(game_connection.State, List(Frame)) {
  boarded_from(state: at_the_projector())
}

/// The same, with the players of these connections seeing the rider.
pub fn boarded_seen_by(
  viewers viewers: List(Int),
) -> #(game_connection.State, List(Frame)) {
  boarded_from(state: connection_support.watched_by(
    state: at_the_projector(),
    viewers:,
  ))
}

fn boarded_from(
  state state: game_connection.State,
) -> #(game_connection.State, List(Frame)) {
  let #(state, steps) = project(state:)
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
  bot_frames.decoded(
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

/// The client's 0x637 of these commands.
pub fn moved(
  state state: game_connection.State,
  commands commands: List(movement_command.MovementCommand),
) -> #(game_connection.State, ConnectionStep(Request)) {
  read(state:, bytes: connection_support.moves_message(commands))
}

/// The client's 0x637 at the point on the course.
pub fn ride_to_the_course(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  moved(state:, commands: [
    game_client.position_command(x: course_x, y: course_y, z: course_z),
  ])
}
