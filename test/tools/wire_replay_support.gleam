//// What the tests of the wire replay share: a session written by hand into a
//// folder (a fixture and one recording for each connection), and a replay of
//// it against a listener whose connections run a test rule, which stands in for
//// the server's own so a session can be small and every byte of it known.

import data/world/terrain_support
import envoy
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/client_message
import genesis_prime/data/message/ping
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/data/table/loader/store.{type Key} as table_store
import genesis_prime/platform/client_archive
import genesis_prime/platform/game_settings
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/recorded_realm
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/recording/fixture
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{
  type Input, type Recording, type Side, Closing, Header, Took, TookBy, Wrote,
}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/socket/script.{type Scripts}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/root/server
import genesis_prime/shared/player/zone_welcome
import gleam/bit_array
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import pog
import root/ask_support
import shared/player/zone_welcome_support
import simplifile
import support/client_tables
import support/driven_time
import support/login_support
import support/world_content_support
import tools/named_fields
import tools/recorded_message.{type Received, type Unread, Bare, FramesRead}
import tools/wire_replay.{type Action, type Failure, type Session}

/// One connection of a session written by hand: the rule it ran, its seed and
/// its place in the order the server accepted connections.
pub type Planted {
  Planted(rule: String, seed: Seed, ordinal: Int)
}

/// One line of a session written by hand, in the order the node saw them: the
/// connection it belongs to is the number of its place in the list of
/// `Planted`.
pub type Step {
  In(connection: Int, at: Now, input: Input)
  /// An input a shell of the player other than the connection's own took, named by `shell`.
  InBy(connection: Int, shell: String, at: Now, input: Input)
  Out(connection: Int, bytes: BitArray)
  Closed(connection: Int, by: Side)
}

/// The one connection of a session of the replay rule: seeded 1, with the accept ordinal 1.
pub fn one_connection() -> List(Planted) {
  [Planted(rule: "replay_rule", seed: seed(1), ordinal: 1)]
}

/// The clock reading `n` milliseconds in, as a recording writes it: the file
/// time is ten times the monotonic time.
pub fn now_at(n: Int) -> Now {
  step.Now(monotonic_ms: n, filetime: n * 10)
}

/// The file the test rule's recording of its first connection is written to.
pub fn rule_recording_file() -> String {
  "replay_rule-0.jsonl"
}

/// The seed of 32 bytes all `byte`.
pub fn seed(byte: Int) -> Seed {
  let assert Ok(seed) =
    seed.from_bytes(bit_array.concat(list.repeat(<<byte>>, seed.byte_count)))
    as "32 bytes are a seed"
  seed
}

/// Writes the session into `folder`: an empty fixture and a recording for each
/// connection. The steps are numbered in the order they are given, one number
/// for each, so they are the order the node saw the lines in. A connection with
/// no `Closed` step is a cut recording.
pub fn write(
  folder folder: String,
  connections connections: List(Planted),
  steps steps: List(Step),
) -> Nil {
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
    as "the session's folder was made"
  empty_fixture(folder:)
  list.index_map(connections, fn(planted, index) {
    let header =
      wire_recording.encode_header(Header(
        format: wire_recording.format,
        rule: planted.rule,
        client_build: 16_042,
        tables_digest: None,
        seed: planted.seed,
        accept_ordinal: planted.ordinal,
        realm: None,
        character_slots: game_settings.client_base_character_slots,
        camp_countdown_ms: None,
        dev_commands: None,
        content: None,
      ))
    let lines =
      list.index_map(steps, fn(step, sequence) {
        let sequence = sequence + 1
        case step {
          In(connection:, at:, input:) if connection == index -> [
            wire_recording.encode_line(Took(sequence:, at:, input:)),
          ]
          InBy(connection:, shell:, at:, input:) if connection == index -> [
            wire_recording.encode_line(TookBy(sequence:, at:, input:, shell:)),
          ]
          Out(connection:, bytes:) if connection == index -> [
            wire_recording.encode_line(Wrote(sequence:, bytes:)),
          ]
          Closed(connection:, by:) if connection == index -> [
            wire_recording.encode_closing(Closing(sequence:, by:)),
          ]
          In(..) | InBy(..) | Out(..) | Closed(..) -> []
        }
      })
      |> list.flatten
    let path =
      folder
      <> "/"
      <> recorder.file_name(rule_name: planted.rule, connection: index)
    let assert Ok(Nil) = simplifile.write(path, header <> string.concat(lines))
      as "a recording was written"
    Nil
  })
  Nil
}

/// The session in `folder`, which must load.
pub fn load(folder: String) -> Session {
  let assert Ok(session) = wire_replay.load(folder)
    as "the session written by hand loads"
  session
}

/// How long the replays of the give-up tests wait, in real milliseconds, for
/// what a target that never answers does not give. Every other replay waits
/// `ask_support.beyond_the_test_ms`, so a slow machine fails none of them.
pub const give_up_wait_ms = 5000

/// Starts a replay's table under a supervisor of its own, which stops when the
/// calling process ends, and gives the replay of `session`, whose waits cannot
/// end within a test (`ask_support.beyond_the_test_ms`).
pub fn start_replay(session: Session) -> wire_replay.Replay {
  start_replay_waiting(session:, wait_ms: ask_support.beyond_the_test_ms)
}

/// As `start_replay`, for a replay whose every wait ends after `wait_ms`.
pub fn start_replay_waiting(
  session session: Session,
  wait_ms wait_ms: Int,
) -> wire_replay.Replay {
  let table = wire_replay.new_table()
  let assert Ok(tables) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(wire_replay.table_supervised(table))
    |> supervisor.start
    as "the replay's table started"
  process.unlink(tables.pid)
  ask_support.guard(tables.pid)
  wire_replay.replay(session:, table:, wait_ms:)
}

/// Writes the empty fixture a recording made by a listener of a test lacks: a
/// session whose rule reads no row needs none.
pub fn empty_fixture(folder folder: String) -> Nil {
  let assert Ok(Nil) = simplifile.write(folder <> "/" <> fixture.file_name, "")
    as "the fixture was written"
  Nil
}

/// Replays the session in `folder` as `run` does, and gives the log lines each
/// connection wrote while it ran with the result.
pub fn run_logged(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  run_planned(
    folder:,
    rule:,
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    with: fn(builder) { builder },
    actions: wire_replay.plan,
  )
}

/// The welcomes the live server read from its zone_welcome table, as the table's seed
/// states them, selected over the client's whole table set: the connection's own tables
/// hold no Tutorial table (it is a content table), and the committed fixture lacks the
/// WorldZone rows a recording lands in.
fn recorded_welcomes() -> zone_welcome.ZoneWelcomes {
  let assert Ok(welcomes) =
    zone_welcome.select(
      rows: zone_welcome_support.rows(),
      tables: client_tables.every_table(),
    )
    as "each seed row names a WorldZone and a Tutorial row of category 29 in the client's tables"
  welcomes
}

/// The game connection's settings reading the client's whole tables and the
/// zone welcomes a recording is made and replayed under: a session recorded on
/// a live server and one replayed meet the same tables, so the bytes that read
/// them agree.
pub fn on_the_clients_tables(
  settings settings: connection_state.Settings,
) -> connection_state.Settings {
  connection_state.Settings(
    ..settings,
    tables: client_tables.shared(),
    zone_welcomes: recorded_welcomes(),
  )
}

/// Replays the session in `folder` against a listener whose connections run
/// `rule`, with no ask to answer.
pub fn run(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
) -> Result(Nil, Failure) {
  run_actions(folder:, rule:, actions: wire_replay.plan).0
}

/// As `run`, with the steps of the replay client that `actions` makes of the
/// session.
pub fn run_actions(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  actions actions: fn(Session) -> List(Action),
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  run_planned(
    folder:,
    rule:,
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    with: fn(builder) { builder },
    actions:,
  )
}

/// Replays the session in `folder` against a listener whose connections run
/// `rule`, with the asks it makes going through `directory`, beside what `with`
/// adds to the listener's supervisor.
pub fn run_with(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Result(Nil, Failure) {
  run_planned(folder:, rule:, directory:, with:, actions: wire_replay.plan).0
}

/// Replays the session in `folder` as `run` does, with every wait of the replay
/// ending after `give_up_wait_ms` of real time: for a test that proves the
/// replay gives up on a target that never answers, and fails by it.
pub fn run_giving_up(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
) -> Result(Nil, Failure) {
  run_giving_up_with(
    folder:,
    rule:,
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

/// As `run_with`, with every wait of the replay ending after `give_up_wait_ms`
/// of real time (`run_giving_up`).
pub fn run_giving_up_with(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Result(Nil, Failure) {
  run_waiting(
    folder:,
    rule:,
    directory:,
    with:,
    actions: wire_replay.plan,
    scripts: fn(replay) { replay.scripts },
    after_start: fn(_server, _replay) { Nil },
    wait_ms: give_up_wait_ms,
  ).0
}

fn run_planned(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
  actions actions: fn(Session) -> List(Action),
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  run_scripted(
    folder:,
    rule:,
    directory:,
    with:,
    actions:,
    scripts: fn(replay) { replay.scripts },
    after_start: fn(_server, _replay) { Nil },
  )
}

/// As `run_planned`, for a test that stands between the replay and the
/// listener: `scripts` makes what the listener hands each connection from the
/// replay (the replay's own, or those wrapped), and `after_start` is called
/// with the running listener and the replay before the client plays.
pub fn run_scripted(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
  actions actions: fn(Session) -> List(Action),
  scripts scripts: fn(wire_replay.Replay) -> Scripts,
  after_start after_start: fn(ask_support.Server, wire_replay.Replay) -> Nil,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  run_waiting(
    folder:,
    rule:,
    directory:,
    with:,
    actions:,
    scripts:,
    after_start:,
    wait_ms: ask_support.beyond_the_test_ms,
  )
}

/// As `run_scripted`, with every wait of the replay ending after
/// `give_up_wait_ms` of real time (`run_giving_up`).
pub fn run_scripted_giving_up(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  scripts scripts: fn(wire_replay.Replay) -> Scripts,
  after_start after_start: fn(ask_support.Server, wire_replay.Replay) -> Nil,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  run_waiting(
    folder:,
    rule:,
    directory:,
    with: fn(builder) { builder },
    actions: wire_replay.plan,
    scripts:,
    after_start:,
    wait_ms: give_up_wait_ms,
  )
}

/// As `run_scripted`, for a replay whose every wait ends after `wait_ms`.
fn run_waiting(
  folder folder: String,
  rule rule: step.ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
  actions actions: fn(Session) -> List(Action),
  scripts scripts: fn(wire_replay.Replay) -> Scripts,
  after_start after_start: fn(ask_support.Server, wire_replay.Replay) -> Nil,
  wait_ms wait_ms: Int,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  let session = load(folder)
  let replay = start_replay_waiting(session:, wait_ms:)
  let server =
    ask_support.start_driven(
      rule:,
      directory:,
      wire_recorder: None,
      scripts: scripts(replay),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with:,
    )
  after_start(server, replay)
  let result =
    wire_replay.play_actions(
      session:,
      replay:,
      ports: dict.from_list([#(rule.name, server.port)]),
      actions: actions(session),
    )
  ask_support.stop(server)
  #(result, wire_replay.finish(replay))
}

/// The folder of the session recorded live: the real client's
/// login through the STS, auth and game servers, played into the world with a
/// level-6 Medic character (`session.sh` of the playing-live skill), with the
/// server taking the client's movement messages and saving the player's place.
pub const committed_session =
  "test/wire_recording/2026-12-03-select-gear-session"

/// The recording of the connection of the rule `rule` in the committed session,
/// with its file's name.
fn committed(rule: String) -> #(String, Recording) {
  let assert Ok(connection) =
    list.find(load(committed_session).connections, fn(connection) {
      connection.recording.header.rule == rule
    })
    as { "the committed session holds a connection of " <> rule }
  #(connection.name, connection.recording)
}

/// What the client sent on the connection of the rule `rule` in the committed
/// session, read by the server's decoders.
pub fn read_committed(rule: String) -> recorded_message.Sent {
  let #(name, recording) = committed(rule)
  let assert Ok(Some(sent)) = recorded_message.read(name, recording)
    as { name <> " holds client bytes and they read" }
  sent
}

/// Every message of the connection of `rule` in the committed session, both ways, in the order
/// of the recording, read by the server's decoders.
pub fn committed_exchange(rule: String) -> recorded_message.Exchange {
  let #(name, recording) = committed(rule)
  recorded_message.exchange(name:, recording:, decode_server: fn(_) { True })
}

/// The messages the client sent on the connection of `rule` in the committed
/// session, and those it sent that no decoder reads.
pub fn committed_frames(rule: String) -> #(List(Received), List(Unread)) {
  let assert FramesRead(messages:, without_decoder:) = read_committed(rule)
    as { rule <> " is a connection of frames" }
  #(messages, without_decoder)
}

/// `messages` from the first that is no bare ping. The client's pings run on a timer of their
/// own, so one may cross before its first message, as the real client's did in a recorded session.
pub fn after_first_pings(messages: List(Received)) -> List(Received) {
  list.drop_while(messages, fn(received) {
    received.carried == Bare
    && client_message.message_id(received.message) == ping.message_id
  })
}

/// The folder every recorded session is kept in.
const recordings_folder = "test/wire_recording"

/// The folder of each recorded session in the repository, sorted: every folder
/// under `test/wire_recording`.
pub fn recorded_sessions() -> List(String) {
  let assert Ok(names) = simplifile.read_directory(recordings_folder)
    as "the folder of recorded sessions reads"
  list.sort(names, string.compare)
  |> list.map(fn(name) { recordings_folder <> "/" <> name })
  |> list.filter(fn(path) { simplifile.is_directory(path) == Ok(True) })
}

/// The header of the session's connection of the rule `rule`.
fn recorded_header(session: Session, rule: String) -> wire_recording.Header {
  let assert Ok(connection) =
    list.find(session.connections, fn(connection) {
      connection.recording.header.rule == rule
    })
    as { "the session holds a connection of " <> rule }
  connection.recording.header
}

/// The realm the session's auth connection recorded in its header: the server
/// settings that show in the bytes the auth server wrote are the recording's, so
/// no machine's address lives in this repository.
fn recorded_auth_realm(session: Session) -> auth_connection.Realm {
  let assert Some(realm) =
    recorded_header(session, auth_connection.rule_name).realm
    as "the auth connection's header records the realm it hands the client to"
  recorded_realm.from_header(realm)
}

/// The game settings a replay of the session runs with: `servers`, with the
/// character slots, camp countdown and dev-commands setting the session's game
/// connection recorded in its header (a header without the last two means the
/// servers' own value). The server settings that show in the bytes the game server
/// wrote are the recording's, so a replay of a session recorded with 14 slots writes
/// the entitlement count the live server did, and one recorded with dev commands on
/// handles a `!` line as the live server did.
pub fn recorded_game_settings(
  session session: Session,
  servers servers: game_settings.GameSettings,
) -> game_settings.GameSettings {
  let header = recorded_header(session, game_connection.rule_name)
  game_settings.GameSettings(
    character_slots: header.character_slots,
    camp_countdown_ms: option.unwrap(
      header.camp_countdown_ms,
      servers.camp_countdown_ms,
    ),
    dev_commands: option.unwrap(header.dev_commands, servers.dev_commands),
  )
}

/// What the committed session was recorded under, which the replay's tree is
/// made with: the auth server's realm is the one the auth header records, the
/// game server's settings are the ones the game header records, and every other
/// setting is the server's own. A session whose header holds a manifest of its
/// content (`content` is the key its load put) runs over that key: the maps' spawns
/// and every content-derived setting of the game server, the zone welcomes
/// included, come from it. A session without one has the welcomes the live
/// server read from its zone_welcome table (`recorded_welcomes`) and no spawns.
pub fn session_settings(
  settings settings: server.Settings,
  servers servers: server.Settings,
  replay replay: wire_replay.Replay,
  realm realm: auth_connection.Realm,
  game game: game_settings.GameSettings,
  content content: Option(Key),
) -> server.Settings {
  let game_settings = case content {
    Some(_) ->
      connection_state.Settings(
        ..servers.game.settings(),
        tables: client_tables.shared(),
        game:,
      )
    None ->
      connection_state.Settings(
        ..on_the_clients_tables(servers.game.settings()),
        game:,
      )
  }
  server.Settings(
    ..settings,
    world: case content {
      Some(spawns) -> server.World(..settings.world, spawns:)
      None -> settings.world
    },
    login: server.Login(
      sts: wire_replay.serve_from(
        server.Served(
          ..settings.login.sts,
          settings: servers.login.sts.settings,
        ),
        replay,
      ),
      auth: wire_replay.serve_from(
        server.Served(
          ..settings.login.auth,
          settings: auth_connection.Settings(
            ..servers.login.auth.settings,
            realm:,
          ),
        ),
        replay,
      ),
    ),
    game: wire_replay.serve_from(
      server.Served(..settings.game, settings: fn() { game_settings }),
      replay,
    ),
  )
}

/// Replays the session in `folder` against the real server tree on a database
/// of its own, with the fixture applied: the result, and the log lines each
/// connection wrote. A session whose header holds a manifest is replayed over the
/// content its sitting ran over, loaded once for the run (`world_content_support`) from
/// the world database and the ground the environment names, and refused when that
/// content differs from the manifest or a folder is not named.
pub fn replay_tree(
  folder folder: String,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  replay_tree_waiting(folder:, wait_ms: ask_support.beyond_the_test_ms)
}

/// As `replay_tree`, with every wait of the replay ending after `give_up_wait_ms`
/// of real time (`run_giving_up`): for a test whose copy of a recorded session
/// holds a frame the server never writes, which the replay fails by waiting for.
pub fn replay_tree_giving_up(
  folder folder: String,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  replay_tree_waiting(folder:, wait_ms: give_up_wait_ms)
}

fn replay_tree_waiting(
  folder folder: String,
  wait_ms wait_ms: Int,
) -> #(Result(Nil, Failure), List(wire_replay.Logged)) {
  let session = load(folder)
  let digest = Some(table_store.digest(client_tables.shared()))
  let refused = case
    wire_replay.refuse_stale(session, client_archive.target_build, digest)
  {
    Ok(Nil) -> wire_replay.refuse_unreproducible(session, 60_000)
    Error(refusal) -> Error(refusal)
  }
  let refused = case refused {
    Error(refusal) -> Error(refusal)
    Ok(Nil) ->
      wire_replay.refuse_unset_content(
        session,
        world_data: option.from_result(envoy.get("GENESIS_WORLD_DATA")),
        terrain: Some(terrain_support.real_folder()),
      )
  }
  case refused {
    Error(refusal) -> #(Error(wire_replay.Refused(refusal)), [])
    Ok(Nil) ->
      case wire_replay.recorded_content(session) {
        None -> replay_over(session:, content: None, wait_ms:)
        Some(_) -> {
          let content = world_content_support.world_content()
          case
            wire_replay.refuse_other_content(session, loaded: content.manifest)
          {
            Error(refusal) -> #(Error(wire_replay.Refused(refusal)), [])
            Ok(Nil) -> replay_over(session:, content: Some(content), wait_ms:)
          }
        }
      }
  }
}

/// Replays the session against the real server tree on a database of its own, over
/// the content given (none: no spawns and the recorded welcomes), with no check of the
/// session against it, with every wait of the replay ending after `wait_ms`.
pub fn replay_over(
  session session: Session,
  content content: Option(world_content_support.WorldContent),
  wait_ms wait_ms: Int,
) -> #(Result(Nil, wire_replay.Failure), List(wire_replay.Logged)) {
  let #(result, logged, Nil) =
    replay_looking(
      session:,
      content:,
      wait_ms:,
      change: fn(it) { it },
      look: fn() { Nil },
    )
  #(result, logged)
}

/// As `replay_over`, with the replay given to the server changed by `change`,
/// and what `look` finds once the replay has ended and before the server tree is
/// taken down.
pub fn replay_looking(
  session session: Session,
  content content: Option(world_content_support.WorldContent),
  wait_ms wait_ms: Int,
  change change: fn(wire_replay.Replay) -> wire_replay.Replay,
  look look: fn() -> found,
) -> #(Result(Nil, wire_replay.Failure), List(wire_replay.Logged), found) {
  let time = driven_time.new()
  let replay =
    change(
      wire_replay.Replay(
        ..start_replay_waiting(session:, wait_ms:),
        services_due: fn(shell) {
          driven_time.settled(shell)
          driven_time.advance(time:, ms: 0)
        },
      ),
    )
  let servers = case content {
    Some(content) ->
      login_support.servers_settings_on_over(time:, spawns: content.key)
    None -> login_support.servers_settings_on(time:)
  }
  let started =
    login_support.start_with(time:, change: session_settings(
      _,
      servers,
      replay,
      recorded_auth_realm(session),
      recorded_game_settings(session:, servers: servers.game.settings().game),
      option.map(content, fn(content) { content.key }),
    ))
  let ports = login_support.ports(started)
  let result = case
    wire_replay.prepare(
      session,
      pog.named_connection(started.settings.pool.pool_name),
    )
  {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      wire_replay.play(
        session:,
        replay:,
        ports: dict.from_list([
          #(sts_connection.rule_name, ports.sts_port),
          #(auth_connection.rule_name, ports.auth_port),
          #(game_connection.rule_name, ports.game_port),
        ]),
      )
  }
  let found = look()
  login_support.stop(started)
  #(result, wire_replay.finish(replay), found)
}

/// A message the client sends in its wrapper, under the base key.
pub fn sent(id id: Int, body body: BitArray) -> BitArray {
  wrapped(encrypted_frame.ClientWrapper, id:, body:, cipher: cipher.base())
}

/// A message `id` with the body `body` in the wrapper of the sender, under `cipher`.
pub fn wrapped(
  wrapper: encrypted_frame.Wrapper,
  id id: Int,
  body body: BitArray,
  cipher cipher: cipher.Cipher,
) -> BitArray {
  let assert Ok(bytes) =
    encrypted_frame.wrap(wrapper, Frame(message_id: id, body:), cipher)
    as "the frame is within the size limit"
  bytes
}

/// A message the client sends inside a 0x038C, as it sends world messages.
pub fn carried(id id: Int, body body: BitArray) -> BitArray {
  let assert Ok(inner) = frame.encode(message_id: id, body:)
    as "the frame is within the size limit"
  let assert Ok(carrier) =
    world_message.encode(WorldMessage(send_kind: 3, inner_frame: inner))
    as "the carrier encodes"
  sent(id: 0x038C, body: carrier)
}

/// The frames the server wrote on the committed session's connection of `rule`,
/// each whole as it crossed the wire, with the number of the recording's line
/// that held its last byte (from 1, the header being 0, as the replay counts).
pub fn committed_written(rule: String) -> List(#(Int, BitArray)) {
  let #(_, recording) = committed(rule)
  let #(found, rest, _) =
    list.fold(recording.lines, #([], <<>>, 1), fn(state, line) {
      let #(found, held, number) = state
      case line {
        Wrote(bytes:, ..) -> {
          let #(more, rest) =
            whole_frames(held: bit_array.append(held, bytes), line: number)
          #(list.append(found, more), rest, number + 1)
        }
        Took(..) | TookBy(..) -> #(found, held, number + 1)
      }
    })
  assert rest == <<>> as "the recording's writes end on a whole frame"
  found
}

fn whole_frames(
  held held: BitArray,
  line line: Int,
) -> #(List(#(Int, BitArray)), BitArray) {
  let assert Ok(taken) = frame.take(received: held)
    as "the recording's writes are frames"
  case taken {
    Some(#(Frame(message_id:, body:), rest)) -> {
      let assert Ok(bytes) = frame.encode(message_id:, body:)
        as "a frame read whole encodes again"
      let #(more, left) = whole_frames(held: rest, line:)
      #([#(line, bytes), ..more], left)
    }
    None -> #([], held)
  }
}

/// How the replay reads the frames the server writes on a line of the committed
/// session's connection of `rule` (`wire_replay.readers_of`), over the schema's
/// own names.
pub fn committed_readers(rule rule: String) -> fn(Int) -> wire_replay.Reader {
  let #(name, _) = committed(rule)
  let assert Ok(names) = named_fields.from_schema_file()
    as "the schema file reads"
  let readers = wire_replay.readers_of(session: load(committed_session), names:)
  fn(line) { readers(name, line) }
}

/// A server message of id `id` with the body `body`, in the game server's
/// wrapper under `cipher`, as the connection writes it.
pub fn server_frame(
  id id: Int,
  body body: BitArray,
  cipher cipher: cipher.Cipher,
) -> BitArray {
  wrapped(encrypted_frame.GameWrapper, id:, body:, cipher:)
}

/// The frame `written` (a message in the game server's wrapper under `cipher`)
/// with its body replaced by what `change` makes of it: the same message id, the
/// body re-encoded by the test.
pub fn re_encoded(
  written written: BitArray,
  cipher cipher: cipher.Cipher,
  change change: fn(BitArray) -> BitArray,
) -> BitArray {
  let assert Ok(outer) = frame.parse(whole: written)
    as "the written frame is whole"
  let assert Ok(inner) = encrypted_frame.unwrap(outer:, cipher:)
    as "the written frame opens under the cipher"
  server_frame(id: inner.message_id, body: change(inner.body), cipher:)
}

/// The kind of the message a frame holds as the replay reads it, or "" when it
/// reads as no server message.
pub fn kind_of(frame: BitArray, reader: wire_replay.Reader) -> String {
  case wire_replay.frame_read(frame, reader) {
    wire_replay.Typed(kind:, ..) -> kind
    wire_replay.Message(name:, ..) -> name
    wire_replay.Changed(..) | wire_replay.Undecoded(..) -> ""
  }
}

/// The line of the recording where the client's 0x058F is read on the committed
/// session's game connection: the frames the server writes after it are under
/// the session key.
pub fn committed_hello_line() -> Int {
  let #(messages, _) = committed_frames(game_connection.rule_name)
  let assert Ok(received) =
    list.find(messages, fn(received) {
      case received.message {
        client_message.GameHelloReply(..) -> True
        _ -> False
      }
    })
    as "the game connection's client sends a 0x058F"
  received.line
}

/// The recording at `path` with its lines changed by `change`.
pub fn changed(
  path: String,
  change: fn(List(wire_recording.Line)) -> List(wire_recording.Line),
) -> Nil {
  rewritten(path, fn(header) { header }, change)
}

/// The recording at `path` with its header changed by `change`.
pub fn with_header(
  path: String,
  change: fn(wire_recording.Header) -> wire_recording.Header,
) -> Nil {
  rewritten(path, change, fn(lines) { lines })
}

fn rewritten(
  path: String,
  change_header: fn(wire_recording.Header) -> wire_recording.Header,
  change_lines: fn(List(wire_recording.Line)) -> List(wire_recording.Line),
) -> Nil {
  let assert Ok(text) = simplifile.read(path) as "the recording reads"
  let assert Ok(wire_recording.Recording(
    header:,
    lines:,
    closing: Some(closing),
  )) = wire_recording.read(text)
    as "the recording is whole"
  let assert Ok(Nil) =
    simplifile.write(
      path,
      wire_recording.encode_header(change_header(header))
        <> string.concat(list.map(
        change_lines(lines),
        wire_recording.encode_line,
      ))
        <> wire_recording.encode_closing(closing),
    )
    as "the changed recording was written"
  Nil
}
