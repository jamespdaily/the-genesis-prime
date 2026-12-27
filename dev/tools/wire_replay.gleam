//// Replays a recorded session (genesis_prime/platform/recording/wire_recording) against the real
//// server tree and compares what the server writes with what was recorded: the
//// fields the client's reader requires of each server message, and the bytes of
//// the bare network frames.
////
//// ```
//// a test database ── every migration, then the session's fixture (`prepare`)
//// the server tree ── started on that database; each listener's `Served` has
////                    `scripts` from `serve_from`, which hands the connection
////                    accepted n-th the script of the recording with the n-th
////                    accept ordinal: its seed, its `Now`s in a queue, the
////                    byte count of each recorded read (`next_read`) and a
////                    scheduler whose timers wait for the replay client
//// the replay client ─ `play` walks the plan (`plan`) of every connection's
////                    lines, sorted by sequence number:
////                      connect: at its place in the order (at the connection's
////                        accepted line), so a listener's connection limit
////                        holds as it did in the session; connects stay in
////                        accept order, and each waits only until the server
////                        has handed out the script of its ordinal
////                      an input line the client causes (a read, a timer, the
////                        client's close): first waits until that connection's
////                        shell has taken every earlier recorded input
////                        (`taken`, how many recorded input lines its script
////                        has given a `Now`),
////                        and until the work its player's other shells have in
////                        flight has ended (`quiet`; not for an early read,
////                        below),
////                        then sends the bytes, fires the timer at the
////                        scheduler or closes the socket
////                      an input line the server causes (an answer, a
////                        message, a watch's end): waits until the shell has
////                        taken it; before a message to the connection, the
////                        services' due timers fire (`services_due`), since a
////                        service may send it from one
////                      a write line: waits until the server has written the
////                        bytes recorded, then compares them (`compare`)
////                      the closing line: the client's close was sent at its
////                        input line; a server close is awaited; then every
////                        shell of the player is awaited to end, so a unit,
////                        which ends by the end of its connection, has ended
////                        before the caller takes the server down
//// ```
////
//// A session whose header holds a manifest of the content its server ran over
//// (genesis_prime/data/content/manifest) is replayed over that content: the replay loads
//// the world database and the ground the environment names (`GENESIS_WORLD_DATA`,
//// `GENESIS_TERRAIN_DIR`) with the server's own content load, and refuses the session
//// (`refuse_unset_content`, `refuse_other_content`) when a folder is not named or the
//// manifest of what it loaded differs. A session with none is replayed as it was recorded.
////
//// What is compared is the stream of frames the server writes, not how the socket
//// cut it into writes, so a replay gives the same result when the server cuts
//// its writes differently. A write line that holds whole frames is compared as
//// two sequences, each in order: the bare network frames (ping, pong, close
//// notice), byte for byte, and the other frames, each as a server message
//// decoded under the cipher key its line is written under (the base key up to
//// the line where the client's 0x058F is read, the session key after it) and
//// compared by the fields the client's reader requires (`named_fields.required`):
//// a field the client reads and discards may change. The recorded frames must
//// all be found, in their recorded order; a frame the server writes that the
//// recording lacks is tolerated when it decodes as a server message, and is
//// listed on a line of the replay's output, and fails, naming its id, when it
//// decodes as none. A required frame not written, a required field that
//// differs (named), and any change in the order of the recorded frames fail.
//// Bytes that are not whole frames are compared as streams.
////
//// The client's bytes are sent as the recording holds
//// them, one send for each read line, each only after the shell has taken the
//// input before it. A read the recording holds right after another, or right after an ask's
//// answer, of the same connection, with no other line of the session between them but the
//// connection's pong to a read of one ping and a service's message to it, came while the
//// first one's work was still on its way back to the connection, if it sent any: the
//// client sends it as soon as the first is taken, and what the player's other
//// shells send the connection waits until it is taken too
//// (`early_inputs`, tools/wire_replay/table), and so are the services' messages right after such
//// a read or right after the answer. A message that had reached the connection between
//// the two and wrote nothing left no line, so it is taken after the second.
//// An input another shell of the player takes of its own is not held: one taken before the
//// second read is an ordering failure. Each recorded read reaches the rule as one input: the
//// script gives the shell the byte count of the next recorded read, and the
//// shell reads on until it holds that many bytes, so a socket that delivers one
//// recorded read in two parts (a loopback split after a complete request, say)
//// lets no answer or message be taken between the parts. The script's clock is
//// told the input the shell took, as a second guard: a read gets the `Now` of
//// the recorded read line in which its last byte falls, any other input takes
//// the next recorded input of its kind, and one that is not the kind of the
//// next recorded input is an ordering failure (`TookOutOfOrder`), so an input
//// that arrives earlier or later than recorded is named and never shows up as a
//// difference in bytes.
////
//// Every wait of the replay client, and every call a shell or the client makes
//// to the table, is bounded by the replay's `wait_ms` of real time, which the
//// caller of `replay` gives: a replay that waits that long ends, and says what
//// it waited for. The wait for a write is one bound for all the pieces the
//// server writes it in, not one for each. A refusal, a difference, a silence or
//// a shell that never takes an input ends the replay with a `Failure` that names
//// the connection and the recorded line. A replay whose table process ends or
//// stops answering (tools/wire_replay/table) fails as `TableLost`.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/ascii
import genesis_prime/data/content/manifest.{type Manifest}
import genesis_prime/data/message/client_message
import genesis_prime/data/message/ping
import genesis_prime/data/message/pong
import genesis_prime/data/message/server_message
import genesis_prime/link/link as game_link
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/recording/fixture.{type FixtureError}
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{
  type Input, type ReadFailure, type Recording, type Side, NoAnswerInTime, Took,
  TookBy, Wrote,
}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame
import genesis_prime/platform/socket/network_message
import genesis_prime/platform/socket/script.{
  type Clock, type Elapsed, type Players, type Scheduler, type Script,
  type Scripts, Issued, Script,
}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/platform/step/timer as timer_book
import genesis_prime/root/server
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import gleam/set
import gleam/string
import mug
import pog
import simplifile
import tools/log_capture.{type Capture}
import tools/message_generator
import tools/named_fields.{type Names}
import tools/recorded_message
import tools/wire_replay/table.{type Recorded, Recorded} as replay_table

/// One recorded connection: the name of its file and what it holds.
pub type Connection {
  Connection(name: String, recording: Recording)
}

/// A recorded session: the connections of its folder in the order the server
/// accepted them (by the accept ordinal of each header), and the path of the
/// fixture beside them.
pub type Session {
  Session(folder: String, connections: List(Connection), fixture: String)
}

/// Why a session is not played at all.
pub type Refusal {
  /// A connection's file is not a recording that can be played; a cut
  /// recording is `Unreadable(_, Cut(_))`.
  Unreadable(connection: String, failure: ReadFailure)
  /// The recording was made on another client build than the one the replay is
  /// for, so the session must be recorded again.
  ClientBuildDiffers(connection: String, recorded: Int, current: Int)
  /// The recording was made on other client table files than the ones in the
  /// tables folder now, whichever of them the server reads, so the session must
  /// be recorded again.
  TablesDiffer(
    connection: String,
    recorded: Option(String),
    current: Option(String),
  )
  /// The folder holds no fixture.
  NoFixture(path: String)
  /// The recording holds a manifest of the content its server ran over, and the
  /// environment variable that names the folder the replay loads that content
  /// from is not set.
  ContentFolderNotSet(variable: String)
  /// The content the replay loaded is not the content the recording's server ran
  /// over, so the session must be recorded again.
  ContentDiffers(
    connection: String,
    part: ContentPart,
    recorded: String,
    current: String,
  )
  /// An ask of the recording ended with no answer in time. Whether the asked
  /// process would have answered is a matter of time, so a replay cannot
  /// bring the outcome about, and the session must be recorded again.
  AskTimedOut(connection: String, line: Int)
  /// A connection took the server's stop (`Stopping`), or an ask of it ended
  /// because the server stopped (`StoppedWaiting`), on `line`. A replay cannot
  /// make the tree send the exit that is a stop, at that place in the session, so
  /// the session must be recorded again without a shutdown in it.
  ShutdownRecorded(connection: String, line: Int)
  /// A connection was accepted more than the hand-off keys' lifetime after the
  /// connection before it was last read from, in recorded time, so a key the
  /// one put could not be taken by the other. A replay runs no slower than the
  /// recording and would take the key, so the session must be recorded again.
  /// This is the one expiry the wire shows: a key that expired within a
  /// connection, or between connections closer than the lifetime, is not seen
  /// here and shows as `Differs` where the server's bytes then differ.
  HandOffKeyExpired(
    earlier: String,
    later: String,
    gap_ms: Int,
    lifetime_ms: Int,
  )
  /// The schema file the messages' field names are read from did not read, so a
  /// frame cannot be compared by the fields the client requires.
  SchemaNotRead(failure: message_generator.ReadFailure)
}

/// What of the loaded content differs from the recording's manifest.
pub type ContentPart {
  SpawnFileDigest
  SpawnRowCount
  SpawnRowsDigest
  RouteRowsDigest
  GroundDigest
}

/// One message of a recorded or written stream, read with the current codec so
/// a person sees what differed.
pub type Decoded {
  /// A frame whose id the codec names, with its fields written out.
  Message(message_id: Int, name: String, text: String)
  /// A frame whose id has no decoder, or bytes that are not a whole frame.
  Undecoded(bytes: BitArray)
  /// A server message as the client's reader requires it: its id, its kind in the
  /// schema and the fields the client reads (`named_fields.required`), written out.
  Typed(message_id: Int, kind: String, text: String)
  /// A required field of a server message that differs: the message, the field
  /// and the value this side holds in it.
  Changed(message_id: Int, kind: String, field: String, value: String)
}

/// Where two byte streams first differ: the offset of the first different byte
/// and the message each stream holds there, decoded only where no cipher is on
/// (the replay client holds no session keys), else `Undecoded` with the bytes. A
/// stream that ends before the other has `Undecoded(<<>>)` where it stopped.
pub type Difference {
  Difference(offset: Int, recorded: Decoded, written: Decoded)
}

/// Why the replay of a session failed. Every variant but `Refused`,
/// `FixtureFailed` and `TableLost` names the connection and the line of its
/// recording (from 0, the header being 0) the replay was at.
pub type Failure {
  /// The session is not played.
  Refused(refusal: Refusal)
  /// The fixture could not be applied.
  FixtureFailed(error: FixtureError)
  /// The replay client could not connect to the listener, or the server
  /// did not hand out the connection's script within `wait_ms`.
  NotConnected(connection: String, reason: String)
  /// The server wrote other bytes than the recording holds.
  Differs(connection: String, line: Int, difference: Difference)
  /// The server wrote nothing for `wait_ms` where the recording holds bytes;
  /// `expected` is the message it waited for.
  Silent(connection: String, line: Int, expected: Decoded)
  /// The server wrote bytes after the recording's last line, or while the
  /// recording expects the client to send.
  Unexpected(connection: String, line: Int, written: Decoded)
  /// The shell took fewer inputs than the recording's line needs within
  /// `wait_ms`: `taken` is how many it had taken and `input` the kind of input
  /// the line records.
  NeverTaken(connection: String, line: Int, input: Input, taken: Int)
  /// The timer the line records was not started within `wait_ms`.
  TimerNeverStarted(connection: String, line: Int, timer: Int)
  /// The shell took an input the recording does not hold, so its script's
  /// clock had no `Now` to give.
  TookUnrecordedInput(connection: String, line: Int)
  /// The shell took an input of another kind than the recording's next: its
  /// clock was told `taken` where the line records `expected`, which is a
  /// message, an answer or a timer that came earlier or later than recorded.
  /// `line` is the recorded line the replay was at.
  TookOutOfOrder(connection: String, line: Int, expected: Input, taken: Input)
  /// A second shell of the player took an input of a kind whose recorded line
  /// holds no value (a delivered message, the end of a watch) after another
  /// shell took one: the recording does not say which shell `line` belongs to.
  TookAmbiguousInput(connection: String, line: Int, taken: Input)
  /// Two shells of the player have each started timer `timer`, and the line
  /// that fires it does not say which.
  TimerIdShared(connection: String, timer: Int)
  /// The connection's own shell took an input of the kind of `line`, which is recorded for
  /// another shell of the player (the unit's).
  TookAnotherShellsLine(connection: String, line: Int, taken: Input)
  /// The shells of the player still had work in flight at `line` after
  /// `wait_ms`: a message sent between them not taken, or a step not finished,
  /// or, at the closing line, a unit's shell that had not ended.
  WorkNeverEnded(connection: String, line: Int)
  /// The server ended the connection where the recording goes on: `reason` is what the
  /// socket said, and `logged` the log lines the connection wrote (its refusal of a
  /// client byte among them).
  EndedEarly(
    connection: String,
    line: Int,
    reason: String,
    logged: List(String),
  )
  /// The recording's last line says the server closed the connection, and it
  /// had not within `wait_ms`.
  StillOpen(connection: String, line: Int)
  /// The replay's table process ended or answered no call within its bound, and
  /// with it what the replay knew of its connections, so the replay cannot go
  /// on.
  TableLost
}

/// One step of the replay client, in the order it takes them.
pub type Action {
  /// Connects to the listener of the connection's rule and waits until the
  /// server has handed out the script of the connection's ordinal. It comes at
  /// the connection's accepted line, or earlier when a connection of a later
  /// ordinal would otherwise be connected first.
  Connect(connection: String)
  /// Waits until the connection's shell has taken `inputs` inputs. `input` is
  /// the kind of input of `line`, named when the wait ends in `NeverTaken`.
  AwaitTaken(connection: String, line: Int, inputs: Int, input: Input)
  /// Sends the bytes of a read line, whole, in one send.
  Send(connection: String, line: Int, bytes: BitArray)
  /// Fires the timer a timer line records, waiting for the shell to have
  /// started it.
  Fire(connection: String, line: Int, timer: Int)
  /// Closes the replay client's socket, as the recorded client did.
  CloseClientSocket(connection: String, line: Int)
  /// Waits for the server to write the bytes of a write line and compares them:
  /// as a stream, or, when the bytes are whole frames, as the bare frames in
  /// order and the other frames as the client's reader requires them, in order
  /// (`compare_frames`).
  Expect(connection: String, line: Int, bytes: BitArray)
  /// Waits for the end of the connection, which the closing line says `by`
  /// ended: a client's close has been sent, so only the end of the player's
  /// shells is awaited; a server's close is awaited on the socket first.
  AwaitEnd(connection: String, line: Int, by: Side)
}

/// How many recorded input lines one connection's shell has taken: the lines
/// its script's clock has given a `Now`, a read line counting once its last
/// byte has been taken. The replay client reads it to know how far the shell is,
/// and the shell never writes it any other way.
pub opaque type Progress {
  Progress(
    table: Subject(replay_table.Command),
    connection: String,
    wait_ms: Int,
  )
}

/// The replay's table, kept by one process (tools/wire_replay/table):
/// the recorded inputs each connection's script has still to give a `Now` to,
/// how many it has taken, the timers the replay's shells have started, and the
/// process of each shell. The shells that ask it for a `Now` or start a timer,
/// and the client that waits for a shell, fires a timer or reads a shell's log
/// lines, share nothing else.
pub type Table {
  Table(name: Name(replay_table.Command))
}

/// What a replay gives the server and keeps for the replay client.
pub type Replay {
  Replay(
    /// Hands out the script of each connection in the order of the accept
    /// ordinals, each once, and `Error(Nil)` after the last, whatever listener
    /// asks and however often a listener restarts.
    scripts: Scripts,
    /// Hands out the script of another shell of a connection's player, by the
    /// connection's accept ordinal.
    players: Players,
    /// How far each connection's shell is, by the name of its file.
    progress: Dict(String, Progress),
    table: Table,
    /// How long, in real milliseconds, each wait of the replay client and each
    /// call to the table lasts before the replay fails.
    wait_ms: Int,
    /// The log lines of every process of the node since the replay was made,
    /// which `logged` and `finish` sort by connection.
    logs: Subject(#(String, String, List(#(String, String)))),
    capture: Capture,
    /// Ends the step the connection's shell is in, then fires the timers of the
    /// server's services that are due. The replay client calls it before it waits for a
    /// recorded message to the connection, so a service that answers from a timer (the
    /// guilds service settles its entries from one of 0 ms) sends it there and no
    /// earlier. It does nothing unless the caller, who gives the services their clock,
    /// sets it.
    services_due: fn(Pid) -> Nil,
  )
}

/// One log line a connection's shell wrote: its level in lower case and its
/// text.
pub type Logged {
  Logged(connection: String, level: String, text: String)
}

/// A table of a name of its own, made now.
pub fn new_table() -> Table {
  Table(name: process.new_name("wire_replay_table"))
}

/// The table as a child of the replay's own supervisor, started before the
/// server tree and stopped after it.
pub fn table_supervised(of of: Table) -> ChildSpecification(Nil) {
  replay_table.supervised(of.name)
}

/// Reads every recording of the folder, and the fixture beside them, and
/// orders the connections by the accept ordinal of their headers.
pub fn load(folder folder: String) -> Result(Session, Refusal) {
  let fixture_path = folder <> "/" <> fixture.file_name
  use names <- result.try(
    simplifile.read_directory(folder)
    |> result.replace_error(NoFixture(path: fixture_path)),
  )
  use <- bool.guard(
    when: !list.contains(names, fixture.file_name),
    return: Error(NoFixture(path: fixture_path)),
  )
  let recordings =
    list.filter(names, string.ends_with(_, recorder.file_suffix))
    |> list.sort(string.compare)
  use connections <- result.map(
    list.try_map(recordings, fn(name) { read_connection(folder:, name:) }),
  )
  Session(
    folder:,
    connections: list.sort(connections, fn(first, second) {
      int.compare(
        first.recording.header.accept_ordinal,
        second.recording.header.accept_ordinal,
      )
    }),
    fixture: fixture_path,
  )
}

fn read_connection(
  folder folder: String,
  name name: String,
) -> Result(Connection, Refusal) {
  use text <- result.try(
    simplifile.read(folder <> "/" <> name)
    |> result.replace_error(Unreadable(
      connection: name,
      failure: wire_recording.Cut(lines: 0),
    )),
  )
  wire_recording.read(text)
  |> result.map(fn(recording) { Connection(name:, recording:) })
  |> result.map_error(fn(failure) { Unreadable(connection: name, failure:) })
}

/// Refuses a session whose recordings were made on another client build than
/// `client_build`, or whose header holds a digest of the client's table files
/// other than `tables_digest`. A header with no digest is of a rule that reads
/// no table, and is not checked against the tables.
pub fn refuse_stale(
  session session: Session,
  client_build client_build: Int,
  tables_digest tables_digest: Option(String),
) -> Result(Nil, Refusal) {
  list.try_each(session.connections, fn(connection) {
    let header = connection.recording.header
    case header.client_build == client_build, header.tables_digest {
      False, _ ->
        Error(ClientBuildDiffers(
          connection: connection.name,
          recorded: header.client_build,
          current: client_build,
        ))
      True, Some(recorded) if Some(recorded) != tables_digest ->
        Error(TablesDiffer(
          connection: connection.name,
          recorded: Some(recorded),
          current: tables_digest,
        ))
      True, Some(_) | True, None -> Ok(Nil)
    }
  })
}

/// The manifest of the content the session's server ran over, from the header of
/// the connection that holds one, and the name of that connection's file.
fn content_of(session: Session) -> Option(#(String, Manifest)) {
  list.find_map(session.connections, fn(connection) {
    case connection.recording.header.content {
      Some(manifest) -> Ok(#(connection.name, manifest))
      None -> Error(Nil)
    }
  })
  |> option.from_result
}

/// The manifest of the content the session's server ran over, from the header of
/// the connection that holds one: `None` for a session recorded before the load was
/// recorded, which is replayed over no spawns.
pub fn recorded_content(session session: Session) -> Option(Manifest) {
  option.map(content_of(session), fn(held) { held.1 })
}

/// Refuses a session whose header holds a manifest when the folder of the world
/// data or the folder of the ground (`GENESIS_WORLD_DATA`, `GENESIS_TERRAIN_DIR`)
/// is not set: the replay loads that content from them. A session with no manifest
/// needs neither.
pub fn refuse_unset_content(
  session session: Session,
  world_data world_data: Option(String),
  terrain terrain: Option(String),
) -> Result(Nil, Refusal) {
  case content_of(session), world_data, terrain {
    None, _, _ -> Ok(Nil)
    Some(_), None, _ -> Error(ContentFolderNotSet("GENESIS_WORLD_DATA"))
    Some(_), Some(_), None -> Error(ContentFolderNotSet("GENESIS_TERRAIN_DIR"))
    Some(_), Some(_), Some(_) -> Ok(Nil)
  }
}

/// Refuses a session whose header holds a manifest other than the one of the
/// content the replay loaded, naming the first part that differs and both values:
/// the spawn file's digest, its row count, the digest of the spawn rows, the digest of the route rows, then the
/// ground's digest. A session with no manifest is not compared.
pub fn refuse_other_content(
  session session: Session,
  loaded loaded: Manifest,
) -> Result(Nil, Refusal) {
  case content_of(session) {
    None -> Ok(Nil)
    Some(#(connection, recorded)) -> {
      let parts = [
        #(SpawnFileDigest, recorded.spawn_sha256, loaded.spawn_sha256),
        #(
          SpawnRowCount,
          int.to_string(recorded.spawn_rows),
          int.to_string(loaded.spawn_rows),
        ),
        #(SpawnRowsDigest, recorded.rows_sha256, loaded.rows_sha256),
        #(RouteRowsDigest, recorded.routes_sha256, loaded.routes_sha256),
        #(GroundDigest, recorded.ground_sha256, loaded.ground_sha256),
      ]
      case list.find(parts, fn(part) { part.1 != part.2 }) {
        Ok(#(part, recorded, current)) ->
          Error(ContentDiffers(connection:, part:, recorded:, current:))
        Error(Nil) -> Ok(Nil)
      }
    }
  }
}

/// Refuses a session a replay cannot bring about: an ask that timed out, a
/// shutdown (the server's stop reaching a connection, or an ask), or a hand-off
/// key that outlived `hand_off_lifetime_ms` between two connections.
pub fn refuse_unreproducible(
  session session: Session,
  hand_off_lifetime_ms hand_off_lifetime_ms: Int,
) -> Result(Nil, Refusal) {
  use Nil <- result.try(
    list.try_each(session.connections, fn(connection) {
      case
        list.index_map(connection.recording.lines, fn(line, index) {
          #(index + 1, line)
        })
        |> list.find_map(fn(numbered) {
          case numbered.1 {
            Took(input: wire_recording.Answered(outcome: NoAnswerInTime), ..) ->
              Ok(AskTimedOut(connection: connection.name, line: numbered.0))
            Took(input: wire_recording.Stopping, ..)
            | Took(
                input: wire_recording.Answered(
                  outcome: wire_recording.StoppedWaiting,
                ),
                ..,
              ) ->
              Ok(ShutdownRecorded(connection: connection.name, line: numbered.0))
            Took(..) | TookBy(..) | Wrote(..) -> Error(Nil)
          }
        })
      {
        Ok(refusal) -> Error(refusal)
        Error(Nil) -> Ok(Nil)
      }
    }),
  )
  list.zip(session.connections, list.drop(session.connections, 1))
  |> list.try_each(fn(pair) {
    let #(earlier, later) = pair
    let gap_ms = accepted_at(later) - last_read_at(earlier)
    case gap_ms > hand_off_lifetime_ms {
      True ->
        Error(HandOffKeyExpired(
          earlier: earlier.name,
          later: later.name,
          gap_ms:,
          lifetime_ms: hand_off_lifetime_ms,
        ))
      False -> Ok(Nil)
    }
  })
}

/// The monotonic time of the first input of a connection, which is its accept.
fn accepted_at(connection: Connection) -> Int {
  case inputs_of(connection) {
    [Recorded(at:, ..), ..] -> at.monotonic_ms
    [] -> 0
  }
}

/// The monotonic time of the last read of a connection, or of its first input
/// when it read nothing.
fn last_read_at(connection: Connection) -> Int {
  let reads =
    list.filter(inputs_of(connection), fn(recorded) {
      case recorded.input {
        wire_recording.Read(..) -> True
        _ -> False
      }
    })
  case list.last(reads), inputs_of(connection) {
    Ok(Recorded(at:, ..)), _ -> at.monotonic_ms
    Error(Nil), [Recorded(at:, ..), ..] -> at.monotonic_ms
    Error(Nil), [] -> 0
  }
}

/// The inputs a connection's recording holds, each with its line.
fn inputs_of(connection: Connection) -> List(Recorded) {
  list.index_map(connection.recording.lines, fn(line, index) {
    case line {
      Took(at:, input:, ..) -> [
        Recorded(line: index + 1, input:, at:, shell: None),
      ]
      TookBy(at:, input:, shell:, ..) -> [
        Recorded(line: index + 1, input:, at:, shell: Some(shell)),
      ]
      Wrote(..) -> []
    }
  })
  |> list.flatten
}

/// Applies the session's fixture to a database that holds the schema and no
/// rows.
pub fn prepare(
  session session: Session,
  database database: pog.Connection,
) -> Result(Nil, Failure) {
  fixture.apply(database, session.fixture)
  |> result.map_error(fn(error) { FixtureFailed(error:) })
}

/// What the session's connections are given: one script for each, with the
/// recording's seed, the byte count of each recorded read (`next_read`), a clock
/// that matches each input the shell takes with a recorded line by the input it
/// is told (a read by its byte count against the recorded read lines' sizes,
/// any other input by kind against the next recorded input) and gives that
/// line's `Now`, and a scheduler that starts its timers in the table and fires
/// them when the replay client asks. The capture of log lines starts here, owned
/// by the calling process, which is the one that plays. Each wait of the replay
/// and each call to the table lasts at most `wait_ms` real milliseconds.
pub fn replay(
  session session: Session,
  table table: Table,
  wait_ms wait_ms: Int,
) -> Replay {
  let subject = process.named_subject(table.name)
  let early_inputs = early_inputs(session)
  replay_table.load(
    table: subject,
    connections: list.map(session.connections, fn(connection) {
      replay_table.Prepared(
        name: connection.name,
        ordinal: connection.recording.header.accept_ordinal,
        seed: connection.recording.header.seed,
        inputs: inputs_of(connection),
        early_inputs: early_inputs
          |> list.key_filter(connection.name)
          |> set.from_list,
        closing_line: list.length(connection.recording.lines) + 1,
      )
    }),
    within_ms: wait_ms,
  )
  let logs = process.new_subject()
  Replay(
    scripts: scripts(subject, wait_ms),
    players: players(subject, wait_ms),
    progress: dict.from_list(
      list.map(session.connections, fn(connection) {
        #(
          connection.name,
          Progress(table: subject, connection: connection.name, wait_ms:),
        )
      }),
    ),
    table:,
    wait_ms:,
    logs:,
    capture: log_capture.start_all(into: logs),
    services_due: fn(_shell) { Nil },
  )
}

/// Hands out the script of the connection accepted next, which is the next of
/// the recording's connections by accept ordinal.
fn scripts(table: Subject(replay_table.Command), wait_ms: Int) -> Scripts {
  fn() {
    use handed <- result.map(replay_table.handout(table, within_ms: wait_ms))
    Issued(
      ordinal: handed.ordinal,
      script: script_of(
        table:,
        wait_ms:,
        connection: handed.name,
        shell: 0,
        seed: handed.seed,
        next_read: fn() {
          replay_table.next_read(
            table:,
            connection: handed.name,
            within_ms: wait_ms,
          )
        },
      ),
    )
  }
}

/// Hands out the script of another shell of the player of the connection with
/// the accept ordinal, once that connection's script has been handed out: the
/// player's seed, no read size of its own, and the same table for its clock,
/// timers and work counts, under a shell number of its own.
fn players(table: Subject(replay_table.Command), wait_ms: Int) -> Players {
  fn(ordinal) {
    use player <- result.map(replay_table.player(
      table,
      ordinal:,
      within_ms: wait_ms,
    ))
    script_of(
      table:,
      wait_ms:,
      connection: player.name,
      shell: player.shell,
      seed: player.seed,
      next_read: fn() { None },
    )
  }
}

/// The script of one shell of a recorded player: its clock takes the recorded
/// time of the input it is told, and the stamp of one a peer caused; its timers
/// wait in the table for the client; and its hooks count the work in flight.
fn script_of(
  table table: Subject(replay_table.Command),
  wait_ms wait_ms: Int,
  connection connection: String,
  shell shell: Int,
  seed seed: Seed,
  next_read next_read: script.NextRead,
) -> Script {
  Script(
    seed:,
    clock: clock(table:, connection:, shell:, wait_ms:),
    node_monotonic_ms: fn(_recorded) { runtime.monotonic_ms() },
    schedule: scheduler(table, connection, shell),
    next_read:,
    caused: fn(stamp) {
      replay_table.caused(table:, connection:, shell:)
      stamp
    },
    dispatched: fn() {
      replay_table.dispatched(table:, connection:, shell:, within_ms: wait_ms)
    },
    finished: fn() { replay_table.finished(table:, connection:, shell:) },
  )
}

/// A shell's clock: the recorded `Now` of the input it took. An input that
/// matches no recorded one has no `Now`: the mismatch is kept in the table for
/// the replay client, and the shell ends, so the connection takes no more inputs.
fn clock(
  table table: Subject(replay_table.Command),
  connection connection: String,
  shell shell: Int,
  wait_ms wait_ms: Int,
) -> Clock {
  fn(taking) {
    case
      replay_table.take(
        table:,
        connection:,
        shell:,
        taking:,
        within_ms: wait_ms,
      )
    {
      Ok(now) -> now
      Error(mismatch) ->
        panic as {
          "the replay has no recorded time for the input the shell took: "
          <> replay_table.describe(mismatch)
        }
    }
  }
}

/// A connection's scheduler: a timer it starts is kept in the table until the
/// replay client reaches its line and fires it; the bound of a held read has no
/// line, so it runs on the operating system's timer.
fn scheduler(
  table: Subject(replay_table.Command),
  connection: String,
  shell: Int,
) -> Scheduler {
  fn(subject, timer, reference, after_ms) {
    case timer == script.held_read_timer {
      True ->
        script.operating_system_timer(subject:, timer:, reference:, after_ms:)
      False ->
        recorded_timer(
          table:,
          connection:,
          shell:,
          subject:,
          timer:,
          reference:,
        )
    }
  }
}

/// A timer the replay client fires at its line.
fn recorded_timer(
  table table: Subject(replay_table.Command),
  connection connection: String,
  shell shell: Int,
  subject subject: Subject(Elapsed),
  timer timer: TimerId,
  reference reference: Reference,
) -> timer_book.Cancel {
  let TimerId(number) = timer
  replay_table.timer_started_by(
    table:,
    connection:,
    shell:,
    timer: number,
    started: replay_table.Started(subject:, reference:),
  )
  fn() {
    replay_table.timer_cancelled_by(
      table:,
      connection:,
      shell:,
      timer: number,
      reference:,
    )
  }
}

/// The log lines the replay's shells wrote, each with the connection it came
/// from, since the last call; the capture goes on.
fn logged(replay replay: Replay) -> List(Logged) {
  let subject = process.named_subject(replay.table.name)
  let shells =
    list.flat_map(dict.keys(replay.progress), fn(connection) {
      case
        replay_table.shells_of(
          table: subject,
          connection:,
          within_ms: replay.wait_ms,
        )
      {
        Ok(pids) -> list.map(pids, fn(pid) { #(pid_text(pid), connection) })
        Error(replay_table.NotInTime) | Error(replay_table.TableEnded) -> []
      }
    })
  drain(replay.logs)
  |> list.filter_map(fn(line) {
    let #(level, text, metadata) = line
    use pid <- result.try(list.key_find(metadata, "pid"))
    use connection <- result.map(list.key_find(shells, pid))
    Logged(connection:, level:, text:)
  })
}

fn drain(
  logs: Subject(#(String, String, List(#(String, String)))),
) -> List(#(String, String, List(#(String, String)))) {
  case process.receive(logs, within: 0) {
    Ok(line) -> [line, ..drain(logs)]
    Error(Nil) -> []
  }
}

/// A process id as the logger writes it into a line's metadata: as Erlang prints
/// a term on one line, which is how the log capture prints each value.
@external(erlang, "genesis_prime_step_runtime_ffi", "term_text")
fn pid_text(pid: Pid) -> String

/// Ends the capture of log lines, and gives those not yet given by `logged`.
pub fn finish(replay replay: Replay) -> List(Logged) {
  let lines = logged(replay:)
  log_capture.stop(replay.capture)
  lines
}

/// The listener's settings with the replay's scripts; its recorders stay off.
pub fn serve_from(
  served served: server.Served(settings),
  replay replay: Replay,
) -> server.Served(settings) {
  server.Served(
    ..served,
    wire_recorder: None,
    scripts: replay.scripts,
    players: replay.players,
  )
}

/// How many inputs the shell of a connection has taken. It ends the calling test
/// when the replay's table has ended, which no count can then be read from.
pub fn taken(progress progress: Progress) -> Int {
  let assert Ok(taken) =
    replay_table.taken(
      table: progress.table,
      connection: progress.connection,
      within_ms: progress.wait_ms,
    )
    as "the replay's table answered"
  taken
}

/// The replay client's steps for the session: the lines of every connection
/// sorted by sequence number, with a `Connect` for each connection placed before
/// its accepted line, moved earlier only as far as keeps the connects in accept
/// order (a connect comes before the accepted line of any connection of its
/// ordinal or a later one).
/// - the accepted line: `AwaitTaken` of the one input;
/// - a read line: `AwaitTaken` of the inputs before it, then `Send`;
/// - a timer line: `AwaitTaken` of the inputs before it, then `Fire`;
/// - a client's close line: `AwaitTaken` of the inputs before it, then
///   `CloseClientSocket`;
/// - any other input line (answered, woken, watch ended, a failure,
///   stopping): `AwaitTaken` of the inputs up to and including it;
/// - a write line: `Expect`;
/// - the closing line: `AwaitEnd`.
pub fn plan(session session: Session) -> List(Action) {
  let items = items_in_order(session)
  let first_lines =
    list.index_map(items, fn(item, position) { #(item, position) })
  // The place of each connection's accepted line (the first input it has, when
  // it has no accept) among the items, by the connection's place in accept
  // order.
  let accepted_positions =
    list.map(session.connections, fn(connection) {
      let own =
        list.filter(first_lines, fn(entry) {
          { entry.0 }.connection == connection.name
        })
      let accepted =
        list.find(own, fn(entry) {
          case { entry.0 }.what {
            InputLine(input: wire_recording.Accepted, ..) -> True
            InputLine(..) | WriteLine(..) | ClosingLine(..) -> False
          }
        })
      case accepted, own {
        Ok(#(_, position)), _ -> position
        Error(Nil), [#(_, position), ..] -> position
        Error(Nil), [] -> 0
      }
    })
  // A connect comes before the accepted line of its connection and of any
  // connection accepted after it, so it is at the first of those places.
  let connect_positions =
    list.index_map(session.connections, fn(connection, index) {
      let from_here = list.drop(accepted_positions, index)
      let assert Ok(position) = list.reduce(from_here, int.min)
        as "a connection has an accepted line position"
      #(connection.name, position)
    })
  list.index_map(items, fn(item, position) {
    let connects =
      list.filter_map(connect_positions, fn(connect) {
        case connect.1 == position {
          True -> Ok(Connect(connection: connect.0))
          False -> Error(Nil)
        }
      })
    list.append(connects, actions_of(item))
  })
  |> list.flatten
}

/// The lines of every connection of the session, in the order they were recorded.
fn items_in_order(session: Session) -> List(Item) {
  list.flat_map(session.connections, items_of)
  |> list.sort(fn(a, b) { int.compare(a.sequence, b.sequence) })
}

/// The connection and the line of each input that the connection took before what its player's
/// other shells had under way reached it: a read right after another read or an ask's answer of the
/// same connection, but for lines that need no other shell of the player, which are the
/// connection's pong to a read of one ping and a message of a service to it; and such a message
/// before or right after such a read, or right after an ask's answer, since the unit had shown
/// nothing by then either. A pong to a
/// read that holds more waits for what came before the ping in it, which may need the unit. A
/// message line names no sender, but it is never the unit's: a unit's
/// message to its connection carries a stamp (`stamped_by_the_unit`, genesis_prime/root/server),
/// and the shell records no line for a stamped message.
fn early_inputs(session: Session) -> List(#(String, Int)) {
  list.fold(
    items_in_order(session),
    Early(None, False, False, [], []),
    fn(so_far, item) {
      let follows = so_far.after == Some(item.connection)
      let line = #(item.connection, item.line)
      case item.what {
        InputLine(input: wire_recording.Read(bytes:), ..) ->
          Early(
            after: Some(item.connection),
            a_ping: is_one(bytes, ping.message_id),
            early: follows,
            messages: [],
            found: case follows {
              True -> [line, ..list.append(so_far.messages, so_far.found)]
              False -> so_far.found
            },
          )
        InputLine(input: wire_recording.Answered(..), ..) ->
          Early(
            ..so_far,
            after: Some(item.connection),
            a_ping: False,
            early: True,
            messages: [],
          )
        InputLine(input: wire_recording.Woken, own: True, ..) if follows ->
          case so_far.early {
            True -> Early(..so_far, found: [line, ..so_far.found])
            False -> Early(..so_far, messages: [line, ..so_far.messages])
          }
        WriteLine(bytes:) if follows ->
          case so_far.a_ping && is_one(bytes, pong.message_id) {
            True -> so_far
            False -> Early(..so_far, after: None, messages: [])
          }
        InputLine(..) | WriteLine(..) | ClosingLine(..) ->
          Early(..so_far, after: None, messages: [])
      }
    },
  ).found
}

/// What `early_inputs` holds as it goes through the lines: the connection whose read or answer the
/// next read would follow, whether that was a read of one ping, whether it was an answer or a read
/// found early, so that a service's message right after it is early too, the services' messages
/// since that wait for a read to tell, and the lines found.
type Early {
  Early(
    after: Option(String),
    a_ping: Bool,
    early: Bool,
    messages: List(#(String, Int)),
    found: List(#(String, Int)),
  )
}

/// Whether the bytes are one whole frame of the message id.
fn is_one(bytes: BitArray, message_id: Int) -> Bool {
  frame.parse(whole: bytes)
  |> result.map(fn(parsed) { parsed.message_id == message_id })
  |> result.unwrap(False)
}

/// One line of the session as `plan` sorts and acts on it.
type Item {
  Item(sequence: Int, connection: String, line: Int, what: What)
}

type What {
  /// An input, with how many inputs came before it on its connection, and whether the
  /// connection's own shell took it.
  InputLine(input: Input, before: Int, own: Bool)
  WriteLine(bytes: BitArray)
  /// The closing line, with how many inputs the connection took in all.
  ClosingLine(by: Side, inputs: Int)
}

fn items_of(connection: Connection) -> List(Item) {
  let #(items, inputs) =
    list.index_fold(
      connection.recording.lines,
      #([], 0),
      fn(so_far, line, index) {
        let #(items, inputs) = so_far
        case line {
          Took(sequence:, input:, ..) | TookBy(sequence:, input:, ..) -> #(
            [
              Item(
                sequence:,
                connection: connection.name,
                line: index + 1,
                what: InputLine(input:, before: inputs, own: case line {
                  TookBy(..) -> False
                  Took(..) | Wrote(..) -> True
                }),
              ),
              ..items
            ],
            inputs + 1,
          )
          Wrote(sequence:, bytes:) -> #(
            [
              Item(
                sequence:,
                connection: connection.name,
                line: index + 1,
                what: WriteLine(bytes:),
              ),
              ..items
            ],
            inputs,
          )
        }
      },
    )
  let assert Some(closing) = connection.recording.closing
    as "a connection is read by `wire_recording.read`, which refuses a recording with no closing line"
  list.reverse([
    Item(
      sequence: closing.sequence,
      connection: connection.name,
      line: list.length(connection.recording.lines) + 1,
      what: ClosingLine(by: closing.by, inputs:),
    ),
    ..items
  ])
}

fn actions_of(item: Item) -> List(Action) {
  let Item(connection:, line:, what:, ..) = item
  case what {
    InputLine(input:, before:, ..) ->
      case input {
        wire_recording.Accepted -> [
          AwaitTaken(connection:, line:, inputs: before + 1, input:),
        ]
        wire_recording.Read(bytes:) -> [
          AwaitTaken(connection:, line:, inputs: before, input:),
          Send(connection:, line:, bytes:),
        ]
        wire_recording.TimerFired(timer:) -> [
          AwaitTaken(connection:, line:, inputs: before, input:),
          Fire(connection:, line:, timer:),
        ]
        wire_recording.PeerClosed -> [
          AwaitTaken(connection:, line:, inputs: before, input:),
          CloseClientSocket(connection:, line:),
        ]
        wire_recording.Answered(..)
        | wire_recording.ReadFailed
        | wire_recording.WriteFailed
        | wire_recording.Woken
        | wire_recording.WatchEnded
        | wire_recording.Stopping -> [
          AwaitTaken(connection:, line:, inputs: before + 1, input:),
        ]
      }
    WriteLine(bytes:) -> [Expect(connection:, line:, bytes:)]
    ClosingLine(by:, ..) -> [AwaitEnd(connection:, line:, by:)]
  }
}

/// The replay client: carries out the plan of the session, connecting each
/// connection to the port of its rule's listener (`ports`, by the rule's name),
/// and ends at the first failure. It returns when the plan has been carried
/// out.
pub fn play(
  session session: Session,
  replay replay: Replay,
  ports ports: Dict(String, Int),
) -> Result(Nil, Failure) {
  play_actions(session:, replay:, ports:, actions: plan(session:))
}

/// What the replay client holds while it plays: a socket for each connection it
/// has made, the bytes the server wrote that no `Expect` has taken yet (which a
/// later `Expect` takes, wherever the socket cut them), how many bytes of
/// each stream the `Expect`s have taken or cut into frames, and the frames cut
/// that no `Expect` has matched yet.
type Client {
  Client(
    sockets: Dict(String, mug.Socket),
    buffers: Dict(String, BitArray),
    written: Dict(String, Int),
    unmatched: Dict(String, Unmatched),
    /// The schema's field names, when a connection of the session carries
    /// messages the codec reads; `None` compares every frame as bytes.
    names: Option(Names),
    /// For each game connection that has a 0x058F read, the line of it and the
    /// cipher of the session key it holds: the frames the server writes on a
    /// later line are read under it.
    session_keys: Dict(String, #(Int, Cipher)),
    /// The frames the server wrote that the recording lacks and that decode as
    /// server messages, each with its connection and the line it was waited
    /// for on: tolerated, and listed when the replay ends.
    extras: List(#(String, Int, Decoded)),
  )
}

/// A frame the server wrote, with the offset of its first byte in the stream.
pub type Written {
  Written(offset: Int, bytes: BitArray)
}

/// The frames of a connection that no `Expect` has matched, in the order they
/// were written: the bare network frames (ping, pong, close notice) and all
/// the others.
type Unmatched {
  Unmatched(bare: List(Written), other: List(Written))
}

const nothing_unmatched = Unmatched(bare: [], other: [])

/// The replay client as `play` runs it, given the steps to take: the plan, or
/// the plan a test has changed. Every socket it made is closed when it ends.
pub fn play_actions(
  session session: Session,
  replay replay: Replay,
  ports ports: Dict(String, Int),
  actions actions: List(Action),
) -> Result(Nil, Failure) {
  use names <- result.try(names_of(session:))
  let client =
    Client(
      sockets: dict.new(),
      buffers: dict.new(),
      written: dict.new(),
      unmatched: dict.new(),
      names:,
      session_keys: session_keys_of(session:),
      extras: [],
    )
  let #(result, client) =
    run_actions(session:, replay:, ports:, actions:, client:)
  dict.each(client.sockets, fn(_name, socket) {
    let _closed = mug.shutdown(socket)
    Nil
  })
  case result {
    Ok(Nil) -> {
      report_extras(client.extras)
      final_check(session:, replay:)
    }
    Error(failure) -> Error(failure)
  }
}

/// The schema's field names, read when a connection of the session is the auth
/// or the game connection, whose frames the codec reads.
fn names_of(session session: Session) -> Result(Option(Names), Failure) {
  let carries_messages =
    list.any(session.connections, fn(connection) {
      list.contains(
        [auth_connection.rule_name, game_connection.rule_name],
        connection.recording.header.rule,
      )
    })
  case carries_messages {
    False -> Ok(None)
    True ->
      named_fields.from_schema_file()
      |> result.map(Some)
      |> result.map_error(fn(failure) { Refused(SchemaNotRead(failure:)) })
  }
}

/// For each game connection whose client read holds a 0x058F, the line of that
/// read and the cipher of its session key (`recorded_message.rekey` makes the
/// same cipher, from the same message).
fn session_keys_of(session session: Session) -> Dict(String, #(Int, Cipher)) {
  list.filter_map(session.connections, fn(connection) {
    let sent =
      recorded_message.read(
        name: connection.name,
        recording: connection.recording,
      )
    case connection.recording.header.rule == game_connection.rule_name, sent {
      True, Ok(Some(recorded_message.FramesRead(messages:, ..))) ->
        list.find_map(messages, fn(received) {
          case received.message {
            client_message.GameHelloReply(message:) ->
              game_link.rekeyed(session_key: message.session_key)
              |> result.map(fn(session_cipher) {
                #(connection.name, #(received.line, session_cipher))
              })
              |> result.replace_error(Nil)
            _ -> Error(Nil)
          }
        })
      _, _ -> Error(Nil)
    }
  })
  |> dict.from_list
}

/// Says which frames the recording lacks the server wrote, so a review of a
/// passing replay sees what it tolerated. An extra frame is only printed, never
/// failed, even when its kind is one the client acts on (a second `item_added`
/// the client would add as a second item), unless it comes before a frame of its
/// kind that is wanted, which reads as that frame changed (`find_frame`).
fn report_extras(extras: List(#(String, Int, Decoded))) -> Nil {
  case extras {
    [] -> Nil
    _ ->
      io.println(
        "wire replay: "
        <> int.to_string(list.length(extras))
        <> " frames the server wrote and the recording lacks, each a server message the client reads, tolerated: "
        <> string.join(
          list.map(extras, fn(extra) {
            let #(connection, line, decoded) = extra
            connection
            <> " at line "
            <> int.to_string(line)
            <> " "
            <> shown(decoded)
          }),
          "; ",
        ),
      )
  }
}

/// A decoded frame on one line of text.
fn shown(decoded: Decoded) -> String {
  case decoded {
    Typed(message_id:, kind:, text:) ->
      kind <> " " <> frame.message_text(message_id:) <> " (" <> text <> ")"
    Changed(message_id:, kind:, field:, value:) ->
      kind
      <> " "
      <> frame.message_text(message_id:)
      <> " "
      <> field
      <> ": "
      <> value
    Message(name:, ..) -> name
    Undecoded(bytes:) -> int.to_string(bit_array.byte_size(bytes)) <> " bytes"
  }
}

/// After the last action: a mismatch the table kept against any connection, which
/// no wait of the client happened to meet.
fn final_check(
  session session: Session,
  replay replay: Replay,
) -> Result(Nil, Failure) {
  let table = process.named_subject(replay.table.name)
  list.try_each(session.connections, fn(connection) {
    case
      replay_table.failure_of(
        table:,
        connection: connection.name,
        within_ms: replay.wait_ms,
      )
    {
      Ok(Some(mismatch)) -> Error(mismatch_failure(connection.name, mismatch))
      Ok(None) -> Ok(Nil)
      Error(replay_table.NotInTime) | Error(replay_table.TableEnded) ->
        Error(TableLost)
    }
  })
}

fn run_actions(
  session session: Session,
  replay replay: Replay,
  ports ports: Dict(String, Int),
  actions actions: List(Action),
  client client: Client,
) -> #(Result(Nil, Failure), Client) {
  case actions {
    [] -> #(Ok(Nil), client)
    [action, ..rest] ->
      case act(session:, replay:, ports:, action:, client:) {
        Ok(client) ->
          run_actions(session:, replay:, ports:, actions: rest, client:)
        Error(failure) -> #(Error(failure), client)
      }
  }
}

fn act(
  session session: Session,
  replay replay: Replay,
  ports ports: Dict(String, Int),
  action action: Action,
  client client: Client,
) -> Result(Client, Failure) {
  let table = process.named_subject(replay.table.name)
  case action {
    Connect(connection:) ->
      connect(
        session:,
        table:,
        wait_ms: replay.wait_ms,
        ports:,
        connection:,
        client:,
      )
    AwaitTaken(connection:, line:, inputs:, input:) -> {
      use Nil <- result.try(
        case input, recorded_shell(session:, connection:, line:) {
          wire_recording.Woken, None ->
            services_run(replay:, table:, connection:)
          _, _ -> Ok(Nil)
        },
      )
      case
        replay_table.await_taken(
          table:,
          connection:,
          inputs:,
          within_ms: replay.wait_ms,
        )
      {
        Ok(Nil) -> Ok(client)
        Error(replay_table.Mismatched(mismatch:)) ->
          Error(mismatch_failure(connection, mismatch))
        Error(replay_table.TimedOut(taken:)) ->
          Error(ended_or(
            replay:,
            client:,
            connection:,
            line:,
            otherwise: NeverTaken(connection:, line:, input:, taken:),
          ))
        Error(replay_table.WaitedTableEnded) -> Error(TableLost)
      }
    }
    Send(connection:, line:, bytes:) -> {
      use Nil <- result.try(quiet(replay:, connection:, line:))
      case mug.send(socket_of(client, connection), bytes) {
        Ok(Nil) -> Ok(client)
        Error(error) ->
          Error(ended(
            replay:,
            connection:,
            line:,
            reason: mug.describe_error(error),
          ))
      }
    }
    Fire(connection:, line:, timer:) -> {
      use Nil <- result.try(quiet(replay:, connection:, line:))
      let await = case recorded_shell(session:, connection:, line:) {
        Some(_) -> replay_table.await_unit_timer
        None -> replay_table.await_timer
      }
      case await(table, connection, timer, replay.wait_ms) {
        Ok(replay_table.Started(subject:, reference:)) -> {
          process.send(
            subject,
            script.Elapsed(timer: TimerId(timer), reference:),
          )
          Ok(client)
        }
        Error(replay_table.NotInTime) ->
          Error(ended_or(
            replay:,
            client:,
            connection:,
            line:,
            otherwise: TimerNeverStarted(connection:, line:, timer:),
          ))
        Error(replay_table.TableEnded) -> Error(TableLost)
      }
    }
    CloseClientSocket(connection:, line:) -> {
      use Nil <- result.try(quiet(replay:, connection:, line:))
      let _closed = mug.shutdown(socket_of(client, connection))
      Ok(client)
    }
    Expect(connection:, line:, bytes:) ->
      case frames_of(bytes:, offset: 0) {
        Ok(frames) ->
          expect_frames(
            replay:,
            client:,
            connection:,
            line:,
            wanted: bytes_of(frames),
            deadline_ms: runtime.monotonic_ms() + replay.wait_ms,
          )
        Error(Nil) ->
          expect(
            replay:,
            client:,
            connection:,
            line:,
            expected: bytes,
            deadline_ms: runtime.monotonic_ms() + replay.wait_ms,
          )
      }
    AwaitEnd(connection:, line:, by:) ->
      await_end(session:, replay:, client:, connection:, line:, by:)
  }
}

/// The shell the recording names for the input line `line` of the connection, when it does:
/// the name of the unit's shell.
fn recorded_shell(
  session session: Session,
  connection connection: String,
  line line: Int,
) -> Option(String) {
  let lines =
    list.find(session.connections, fn(candidate) {
      candidate.name == connection
    })
    |> result.map(fn(candidate) { candidate.recording.lines })
    |> result.unwrap([])
  case list.first(list.drop(lines, line - 1)) {
    Ok(TookBy(shell:, ..)) -> Some(shell)
    Ok(Took(..)) | Ok(Wrote(..)) | Error(Nil) -> None
  }
}

/// Waits until the work the player's shells have in flight has ended, which
/// the client does before it causes an input: a connection with one shell has
/// none.
fn quiet(
  replay replay: Replay,
  connection connection: String,
  line line: Int,
) -> Result(Nil, Failure) {
  case
    replay_table.await_quiet(
      table: process.named_subject(replay.table.name),
      connection:,
      within_ms: replay.wait_ms,
    )
  {
    Ok(Ok(Nil)) -> Ok(Nil)
    Ok(Error(mismatch)) -> Error(mismatch_failure(connection, mismatch))
    Error(replay_table.NotInTime) -> Error(WorkNeverEnded(connection:, line:))
    Error(replay_table.TableEnded) -> Error(TableLost)
  }
}

/// Lets the server's services do what is due (`Replay.services_due`), for the connection's own
/// shell. A shell that is gone has no message to wait for, which the wait itself reports.
fn services_run(
  replay replay: Replay,
  table table: Subject(replay_table.Command),
  connection connection: String,
) -> Result(Nil, Failure) {
  case replay_table.shell_of(table:, connection:, within_ms: replay.wait_ms) {
    Ok(Some(shell)) -> Ok(replay.services_due(shell))
    Ok(None) -> Ok(Nil)
    Error(_) -> Error(TableLost)
  }
}

fn socket_of(client: Client, connection: String) -> mug.Socket {
  let assert Ok(socket) = dict.get(client.sockets, connection)
    as "the plan connects a connection before it acts on it"
  socket
}

/// Connects to the listener that runs the connection's rule and waits until the
/// server has handed out the connection's script.
fn connect(
  session session: Session,
  table table: Subject(replay_table.Command),
  wait_ms wait_ms: Int,
  ports ports: Dict(String, Int),
  connection connection: String,
  client client: Client,
) -> Result(Client, Failure) {
  let assert Ok(recorded) =
    list.find(session.connections, fn(candidate) {
      candidate.name == connection
    })
    as "the plan names a connection of the session"
  let rule = recorded.recording.header.rule
  case dict.get(ports, rule) {
    Error(Nil) ->
      Error(NotConnected(
        connection:,
        reason: "no listener runs the rule " <> rule,
      ))
    Ok(port) ->
      case
        mug.new("127.0.0.1", port:)
        |> mug.ip_version_preference(mug.Ipv4Only)
        |> mug.timeout(wait_ms)
        |> mug.connect
      {
        Error(_) ->
          Error(NotConnected(
            connection:,
            reason: "the listener of " <> rule <> " refused the connection",
          ))
        Ok(socket) ->
          case
            replay_table.await_handed_out(
              table:,
              connection:,
              within_ms: wait_ms,
            )
          {
            Ok(Nil) ->
              Ok(
                Client(
                  ..client,
                  sockets: dict.insert(client.sockets, connection, socket),
                  buffers: dict.insert(client.buffers, connection, <<>>),
                  written: dict.insert(client.written, connection, 0),
                  unmatched: dict.insert(
                    client.unmatched,
                    connection,
                    nothing_unmatched,
                  ),
                ),
              )
            Error(replay_table.NotInTime) ->
              Error(NotConnected(
                connection:,
                reason: "the server did not hand out the connection's script",
              ))
            Error(replay_table.TableEnded) -> Error(TableLost)
          }
      }
  }
}

/// Waits for the server to write the bytes of a write line and compares them with
/// the stream as it arrives: a byte that differs ends the wait at once, and bytes
/// of the next write line that arrive with these stay for it. The wait ends at
/// `deadline_ms`, an absolute time on the node's monotonic clock fixed when the
/// wait began, however many pieces the server writes the bytes in.
fn expect(
  replay replay: Replay,
  client client: Client,
  connection connection: String,
  line line: Int,
  expected expected: BitArray,
  deadline_ms deadline_ms: Int,
) -> Result(Client, Failure) {
  let buffer = result.unwrap(dict.get(client.buffers, connection), <<>>)
  let have = bit_array.byte_size(buffer)
  let want = bit_array.byte_size(expected)
  let common = int.min(have, want)
  let assert Ok(written) = bit_array.slice(buffer, 0, common)
    as "the common length is within the buffer"
  let assert Ok(recorded) = bit_array.slice(expected, 0, common)
    as "the common length is within the expected bytes"
  case written == recorded, have >= want {
    False, _ -> {
      let assert Error(difference) = compare(recorded: expected, written:)
        as "bytes that are not equal differ"
      let base = result.unwrap(dict.get(client.written, connection), 0)
      Error(Differs(
        connection:,
        line:,
        difference: Difference(..difference, offset: base + difference.offset),
      ))
    }
    True, True -> {
      let assert Ok(rest) = bit_array.slice(buffer, want, have - want)
        as "the buffer holds the expected bytes"
      let base = result.unwrap(dict.get(client.written, connection), 0)
      Ok(
        Client(
          ..client,
          buffers: dict.insert(client.buffers, connection, rest),
          written: dict.insert(client.written, connection, base + want),
        ),
      )
    }
    True, False ->
      case
        mug.receive(
          socket_of(client, connection),
          timeout_milliseconds: int.max(deadline_ms - runtime.monotonic_ms(), 0),
        )
      {
        Ok(more) ->
          expect(
            replay:,
            client: Client(
              ..client,
              buffers: dict.insert(client.buffers, connection, <<
                buffer:bits,
                more:bits,
              >>),
            ),
            connection:,
            line:,
            expected:,
            deadline_ms:,
          )
        Error(mug.Timeout) ->
          Error(ended_or(
            replay:,
            client:,
            connection:,
            line:,
            otherwise: Silent(
              connection:,
              line:,
              expected: decode(bytes: expected),
            ),
          ))
        Error(error) ->
          Error(ended(
            replay:,
            connection:,
            line:,
            reason: mug.describe_error(error),
          ))
      }
  }
}

/// The first whole frame of `bytes` and the bytes after it, `None` when its end
/// has not arrived, or the error of a header the client's reader refuses.
fn split_frame(
  bytes: BitArray,
) -> Result(Option(#(BitArray, BitArray)), frame.FrameError) {
  use taken <- result.try(frame.take(bytes))
  case taken, bytes {
    Some(_), <<length:32-little, _:bits>> ->
      case bytes {
        <<whole:bytes-size(length), rest:bytes>> -> Ok(Some(#(whole, rest)))
        _ -> Ok(None)
      }
    Some(_), _ | None, _ -> Ok(None)
  }
}

/// The frames of `bytes`, each with the offset of its first byte, or `Error(Nil)`
/// when the bytes are not whole frames and nothing else.
fn frames_of(
  bytes bytes: BitArray,
  offset offset: Int,
) -> Result(List(Written), Nil) {
  case split_frame(bytes) {
    Ok(Some(#(whole, rest))) ->
      result.map(
        frames_of(bytes: rest, offset: offset + bit_array.byte_size(whole)),
        fn(others) { [Written(offset:, bytes: whole), ..others] },
      )
    Ok(None) if bytes == <<>> -> Ok([])
    Ok(None) | Error(_) -> Error(Nil)
  }
}

/// Whether a frame is one of the network layer's own (ping, pong, close
/// notice), which travels bare.
fn is_bare(bytes: BitArray) -> Bool {
  case bytes {
    <<_:32, message_id:16-little, _:bits>> ->
      list.contains(network_message.taken_message_ids(), message_id)
    _ -> False
  }
}

/// Waits for the server to write the frames of a write line, and compares them
/// with what it wrote as two sequences: the bare network frames, which must be
/// the recorded ones in order, and all the others, which are compared as the
/// client's reader requires them (`match_frames`). A bare frame stands among the
/// other frames at no place the client reads (its network layer answers it
/// before it passes a message on, and the cipher advances only on the enveloped
/// frames), so a pong written before or after a game frame is the recorded
/// stream. A frame that differs from the next wanted of the bare sequence ends the
/// wait at once, and frames of the next write line that arrive with these stay
/// for it.
fn expect_frames(
  replay replay: Replay,
  client client: Client,
  connection connection: String,
  line line: Int,
  wanted wanted: List(BitArray),
  deadline_ms deadline_ms: Int,
) -> Result(Client, Failure) {
  let #(want_bare, want_other) = list.partition(wanted, is_bare)
  settle_frames(
    replay:,
    client:,
    connection:,
    line:,
    want_bare:,
    want_other:,
    deadline_ms:,
  )
}

fn settle_frames(
  replay replay: Replay,
  client client: Client,
  connection connection: String,
  line line: Int,
  want_bare want_bare: List(BitArray),
  want_other want_other: List(BitArray),
  deadline_ms deadline_ms: Int,
) -> Result(Client, Failure) {
  let first_wanted = list.first(list.append(want_other, want_bare))
  use client <- result.try(cut_frames(
    client:,
    connection:,
    line:,
    first_wanted:,
  ))
  let unmatched =
    result.unwrap(dict.get(client.unmatched, connection), nothing_unmatched)
  let reader = reader_for(client:, connection:, line:)
  use #(want_bare, bare) <- result.try(
    match_sequence(wanted: want_bare, written: unmatched.bare)
    |> result.map_error(Differs(connection:, line:, difference: _)),
  )
  use matched <- result.try(
    match_frames(wanted: want_other, written: unmatched.other, reader:)
    |> result.map_error(Differs(connection:, line:, difference: _)),
  )
  let client =
    Client(
      ..client,
      unmatched: dict.insert(
        client.unmatched,
        connection,
        Unmatched(bare:, other: matched.kept),
      ),
      extras: list.append(
        client.extras,
        list.map(matched.extras, fn(extra) { #(connection, line, extra.1) }),
      ),
    )
  case want_bare, matched.wanted {
    [], [] -> Ok(client)
    _, _ ->
      case
        mug.receive(
          socket_of(client, connection),
          timeout_milliseconds: int.max(deadline_ms - runtime.monotonic_ms(), 0),
        )
      {
        Ok(more) -> {
          let buffer = result.unwrap(dict.get(client.buffers, connection), <<>>)
          settle_frames(
            replay:,
            client: Client(
              ..client,
              buffers: dict.insert(client.buffers, connection, <<
                buffer:bits,
                more:bits,
              >>),
            ),
            connection:,
            line:,
            want_bare:,
            want_other: matched.wanted,
            deadline_ms:,
          )
        }
        Error(mug.Timeout) ->
          Error(ended_or(
            replay:,
            client:,
            connection:,
            line:,
            otherwise: silence(
              connection:,
              line:,
              wanted: matched.wanted,
              reader:,
              first_wanted:,
            ),
          ))
        Error(error) ->
          Error(ended(
            replay:,
            connection:,
            line:,
            reason: mug.describe_error(error),
          ))
      }
  }
}

/// What the server's silence at the end of the wait is: the recorded frame it
/// never wrote. (A frame it wrote of that kind with another required field has
/// ended the wait already, at the read that brought it.)
fn silence(
  connection connection: String,
  line line: Int,
  wanted wanted: List(BitArray),
  reader reader: Option(Reader),
  first_wanted first_wanted: Result(BitArray, Nil),
) -> Failure {
  Silent(connection:, line:, expected: case wanted {
    [first, ..] -> decoded_by(see(first, reader))
    [] -> decode(bytes: result.unwrap(first_wanted, <<>>))
  })
}

/// How the replay reads a frame: the cipher the server's wrapper is opened under
/// and the schema's field names.
pub type Reader {
  Reader(cipher: Cipher, names: Names)
}

/// How a connection's frames on a write line are read: under the session key
/// when the line comes after the client's 0x058F, else under the base key, and
/// not at all (so as bytes) when the session has no connection whose frames the
/// codec reads.
fn reader_for(
  client client: Client,
  connection connection: String,
  line line: Int,
) -> Option(Reader) {
  option.map(client.names, reader_in(
    _,
    keys: client.session_keys,
    connection:,
    line:,
  ))
}

fn reader_in(
  names: Names,
  keys keys: Dict(String, #(Int, Cipher)),
  connection connection: String,
  line line: Int,
) -> Reader {
  let cipher = case dict.get(keys, connection) {
    Ok(#(hello_line, session_cipher)) if line > hello_line -> session_cipher
    Ok(_) | Error(Nil) -> cipher.base()
  }
  Reader(cipher:, names:)
}

/// How the replay reads the frames the server writes on a line of a connection
/// of the session, given the connection's file and the line: under the base key
/// until the line of the client's 0x058F read, under its session key after it.
pub fn readers_of(
  session session: Session,
  names names: Names,
) -> fn(String, Int) -> Reader {
  let keys = session_keys_of(session:)
  fn(connection, line) { reader_in(names, keys:, connection:, line:) }
}

/// The message a whole frame is, read by `compare_frames`' rules: a server
/// message with the fields the client requires, or what `decode` makes of it.
pub fn frame_read(bytes bytes: BitArray, reader reader: Reader) -> Decoded {
  decoded_by(see(bytes, Some(reader)))
}

/// A frame as the client's reader requires it.
type Seen {
  /// A message of the schema the server sends, opened under the reader's
  /// cipher: its id, its kind and the fields the client reads, in order, each
  /// with its value as text.
  Seen(message_id: Int, kind: String, fields: List(#(String, String)))
  /// A frame that is bare or reads as no server message: it is compared as
  /// bytes. `shown` is the message it is, when it is that.
  Unread(shown: Decoded)
}

fn see(bytes: BitArray, reader: Option(Reader)) -> Seen {
  case reader, frame.parse(whole: bytes) {
    Some(Reader(cipher:, names:)), Ok(outer) ->
      case is_bare(bytes) {
        True -> Unread(shown: decode(bytes:))
        False ->
          encrypted_frame.unwrap(outer:, cipher:)
          |> result.map(seen_inner(outer: bytes, inner: _, names:))
          |> result.lazy_unwrap(fn() { Unread(shown: decode(bytes:)) })
      }
    _, _ -> Unread(shown: decode(bytes:))
  }
}

fn seen_inner(
  outer outer: BitArray,
  inner inner: frame.Frame,
  names names: Names,
) -> Seen {
  server_message.decode(inner.message_id, inner.body)
  |> result.map(fn(message) {
    case named_fields.required(text: inspected(message), names:) {
      Ok(#(_, fields)) ->
        Seen(
          message_id: inner.message_id,
          kind: server_message.name(message),
          fields:,
        )
      Error(Nil) -> Unread(shown: decode(bytes: outer))
    }
  })
  |> result.lazy_unwrap(fn() {
    Unread(shown: Message(
      message_id: inner.message_id,
      name: frame.message_text(message_id: inner.message_id),
      text: wire_recording.hex(inner.body),
    ))
  })
}

/// A value as the runtime prints it, which `named_fields` reads field by field
/// as the dump does (tools/recording_dump).
fn inspected(value: value) -> String {
  string.inspect(value)
}

fn decoded_by(seen: Seen) -> Decoded {
  case seen {
    Seen(message_id:, kind:, fields:) ->
      Typed(message_id:, kind:, text: fields_text(fields))
    Unread(shown:) -> shown
  }
}

fn fields_text(fields: List(#(String, String))) -> String {
  string.join(list.map(fields, fn(field) { field.0 <> ": " <> field.1 }), ", ")
}

/// What `match_frames` leaves: the frames still wanted, the frames written that
/// no wanted frame has taken (the ones after the last frame it matched), and the
/// frames it skipped on the way to a match, each with what it is.
pub type Matched {
  Matched(
    wanted: List(BitArray),
    kept: List(Written),
    extras: List(#(Written, Decoded)),
  )
}

/// Matches the frames wanted against the frames written, as the client's reader
/// requires them. Each wanted frame, in order, is found in the written frames:
/// - a written frame with the same required fields (or the same bytes) is the
///   frame, and the frames written before it are extras, tolerated when each
///   reads as a server message;
/// - a written frame that is no server message, before the frame wanted is found,
///   fails naming it, as does one that differs from a wanted frame that is no
///   server message (the first differing byte);
/// - a written frame of the wanted frame's kind with another required field
///   fails naming the field, the first such frame, whether the wanted frame was
///   written before it or comes after it or never comes: the frames written are
///   one stream, so the verdict does not depend on how the socket cut them into
///   reads;
/// - a wanted frame not found is still wanted, and so is every frame after it.
pub fn match_frames(
  wanted wanted: List(BitArray),
  written written: List(Written),
  reader reader: Option(Reader),
) -> Result(Matched, Difference) {
  match_next(wanted:, written:, reader:, extras: [])
}

fn match_next(
  wanted wanted: List(BitArray),
  written written: List(Written),
  reader reader: Option(Reader),
  extras extras: List(#(Written, Decoded)),
) -> Result(Matched, Difference) {
  case wanted {
    [] -> Ok(Matched(wanted: [], kept: written, extras:))
    [next, ..more] -> {
      use found <- result.try(
        find_frame(
          next:,
          seen_next: see(next, reader),
          written:,
          reader:,
          skipped: [],
        ),
      )
      case found {
        Some(#(skipped, rest)) ->
          match_next(
            wanted: more,
            written: rest,
            reader:,
            extras: list.append(extras, skipped),
          )
        None -> Ok(Matched(wanted:, kept: written, extras:))
      }
    }
  }
}

/// The first written frame that is `next`, with the frames before it, each as
/// what it is, and the frames after it; `None` when none of them is. A frame of
/// the kind of `next` with another required field before it is the change to
/// name, whatever frames come after.
fn find_frame(
  next next: BitArray,
  seen_next seen_next: Seen,
  written written: List(Written),
  reader reader: Option(Reader),
  skipped skipped: List(#(Written, Decoded)),
) -> Result(Option(#(List(#(Written, Decoded)), List(Written))), Difference) {
  case written {
    [] -> Ok(None)
    [have, ..rest] -> {
      let seen_have = see(have.bytes, reader)
      case same_frame(next, seen_next, have.bytes, seen_have) {
        True -> Ok(Some(#(list.reverse(skipped), rest)))
        False ->
          case seen_next, seen_have {
            Unread(..), Unread(..) ->
              case compare(recorded: next, written: have.bytes) {
                Error(difference) ->
                  Error(
                    Difference(
                      ..difference,
                      offset: have.offset + difference.offset,
                    ),
                  )
                Ok(Nil) -> Ok(None)
              }
            Seen(..), Unread(shown:) ->
              Error(Difference(
                offset: have.offset,
                recorded: Undecoded(<<>>),
                written: shown,
              ))
            Unread(..), Seen(..) | Seen(..), Seen(..) ->
              case changed(seen_next, seen_have, have) {
                Some(difference) -> Error(difference)
                None ->
                  find_frame(
                    next:,
                    seen_next:,
                    written: rest,
                    reader:,
                    skipped: [#(have, decoded_by(seen_have)), ..skipped],
                  )
              }
          }
      }
    }
  }
}

/// The difference between a wanted frame and a written frame of the same kind
/// with another required field, naming the first field that differs.
fn changed(wanted: Seen, written: Seen, have: Written) -> Option(Difference) {
  case wanted, written {
    Seen(message_id:, kind:, fields: wanted_fields),
      Seen(message_id: written_id, fields: written_fields, ..)
      if message_id == written_id
    ->
      case first_field_that_differs(wanted_fields, written_fields) {
        Some(#(field, recorded_value, written_value)) ->
          Some(Difference(
            offset: have.offset,
            recorded: Changed(message_id:, kind:, field:, value: recorded_value),
            written: Changed(message_id:, kind:, field:, value: written_value),
          ))
        None -> None
      }
    _, _ -> None
  }
}

fn first_field_that_differs(
  wanted: List(#(String, String)),
  written: List(#(String, String)),
) -> Option(#(String, String, String)) {
  case wanted, written {
    [a, ..more_wanted], [b, ..more_written] ->
      case a == b {
        True -> first_field_that_differs(more_wanted, more_written)
        False -> Some(#(deepest_name(a.0, a.1, b.1), a.1, b.1))
      }
    [a, ..], [] -> Some(#(a.0, a.1, ""))
    [], [b, ..] -> Some(#(b.0, "", b.1))
    [], [] -> None
  }
}

/// The name of a field whose two values differ, with the name of the field
/// inside it where they first differ when they are records: the last name
/// followed by a colon in the text the two values share before that place
/// (`held_item.durability`).
fn deepest_name(field: String, recorded: String, written: String) -> String {
  let shared =
    shared_start(
      string.to_graphemes(recorded),
      string.to_graphemes(written),
      [],
    )
  case list.drop_while(shared, fn(character) { character != ":" }) {
    [":", ..before] ->
      case list.take_while(before, ascii.is_identifier_character) {
        [] -> field
        reversed -> field <> "." <> string.concat(list.reverse(reversed))
      }
    _ -> field
  }
}

/// The graphemes two texts start with, last first.
fn shared_start(
  first: List(String),
  second: List(String),
  kept: List(String),
) -> List(String) {
  case first, second {
    [a, ..more_first], [b, ..more_second] if a == b ->
      shared_start(more_first, more_second, [a, ..kept])
    _, _ -> kept
  }
}

/// Whether a written frame is the frame wanted: the same bytes, or the same
/// message with the same required fields.
fn same_frame(
  wanted_bytes: BitArray,
  wanted: Seen,
  written_bytes: BitArray,
  written: Seen,
) -> Bool {
  wanted_bytes == written_bytes
  || case wanted, written {
    Seen(message_id: a, fields: fields_a, ..),
      Seen(message_id: b, fields: fields_b, ..)
    -> a == b && fields_a == fields_b
    _, _ -> False
  }
}

/// Compares the bytes recorded with the bytes written as `Expect` does when both
/// are whole frames: the bare network frames in order, as one sequence, and the
/// others as the client's reader requires them (`match_frames`), so where a bare
/// frame stands among the others is not compared. Frames the server wrote that
/// the recording lacks are tolerated when each reads as a server message, and
/// listed. It says where the streams first differ: a frame that is not the one
/// wanted, a frame the written bytes lack (the written side is `Undecoded(<<>>)`
/// at the offset where the written bytes end), a frame the recorded bytes lack
/// that reads as no server message, and a required field that differs, by name.
/// Bytes that are not whole frames are compared as streams (`compare`).
pub fn compare_frames(
  recorded recorded: BitArray,
  written written: BitArray,
  reader reader: Option(Reader),
) -> Result(List(Decoded), Difference) {
  case
    frames_of(bytes: recorded, offset: 0),
    frames_of(bytes: written, offset: 0)
  {
    Ok(recorded_frames), Ok(written_frames) -> {
      let #(recorded_bare, recorded_other) =
        list.partition(recorded_frames, fn(found) { is_bare(found.bytes) })
      let #(written_bare, written_other) =
        list.partition(written_frames, fn(found) { is_bare(found.bytes) })
      use matched <- result.try(match_frames(
        wanted: bytes_of(recorded_other),
        written: written_other,
        reader:,
      ))
      use #(wanted_bare, held_bare) <- result.try(match_sequence(
        wanted: bytes_of(recorded_bare),
        written: written_bare,
      ))
      case matched.wanted, wanted_bare, held_bare {
        [missing, ..], _, _ ->
          Error(Difference(
            offset: bit_array.byte_size(written),
            recorded: decoded_by(see(missing, reader)),
            written: Undecoded(<<>>),
          ))
        [], [missing, ..], _ ->
          Error(Difference(
            offset: bit_array.byte_size(written),
            recorded: decode(bytes: missing),
            written: Undecoded(<<>>),
          ))
        [], [], [extra, ..] ->
          Error(Difference(
            offset: extra.offset,
            recorded: Undecoded(<<>>),
            written: decode(bytes: extra.bytes),
          ))
        [], [], [] ->
          list.try_map(matched.kept, fn(extra) {
            case see(extra.bytes, reader) {
              Unread(shown:) ->
                Error(Difference(
                  offset: extra.offset,
                  recorded: Undecoded(<<>>),
                  written: shown,
                ))
              seen -> Ok(#(extra, decoded_by(seen)))
            }
          })
          |> result.map(fn(kept) {
            list.map(list.append(matched.extras, kept), fn(extra) { extra.1 })
          })
      }
    }
    Error(Nil), _ | _, Error(Nil) ->
      compare(recorded:, written:) |> result.replace([])
  }
}

fn bytes_of(frames: List(Written)) -> List(BitArray) {
  list.map(frames, fn(found) { found.bytes })
}

/// Matches the frames wanted of one sequence against the frames written of it,
/// in order, and returns what is still wanted and what is still unmatched; the
/// first frame that differs fails, with the offset in the written stream.
fn match_sequence(
  wanted wanted: List(BitArray),
  written written: List(Written),
) -> Result(#(List(BitArray), List(Written)), Difference) {
  case wanted, written {
    [next, ..wanted], [have, ..written] ->
      case compare(recorded: next, written: have.bytes) {
        Ok(Nil) -> match_sequence(wanted:, written:)
        Error(difference) ->
          Error(
            Difference(..difference, offset: have.offset + difference.offset),
          )
      }
    _, _ -> Ok(#(wanted, written))
  }
}

/// Moves the whole frames the connection's buffer holds into its unmatched
/// frames, each by its kind; a frame whose end has not arrived stays in the
/// buffer. Bytes the client's frame reader would refuse fail as a difference
/// from the next frame wanted.
fn cut_frames(
  client client: Client,
  connection connection: String,
  line line: Int,
  first_wanted first_wanted: Result(BitArray, Nil),
) -> Result(Client, Failure) {
  let buffer = result.unwrap(dict.get(client.buffers, connection), <<>>)
  case split_frame(buffer) {
    Ok(None) -> Ok(client)
    Ok(Some(#(bytes, rest))) -> {
      let size = bit_array.byte_size(bytes)
      let offset = result.unwrap(dict.get(client.written, connection), 0)
      let unmatched =
        result.unwrap(dict.get(client.unmatched, connection), nothing_unmatched)
      let cut = Written(offset:, bytes:)
      let unmatched = case is_bare(bytes) {
        True -> Unmatched(..unmatched, bare: list.append(unmatched.bare, [cut]))
        False ->
          Unmatched(..unmatched, other: list.append(unmatched.other, [cut]))
      }
      cut_frames(
        client: Client(
          ..client,
          buffers: dict.insert(client.buffers, connection, rest),
          written: dict.insert(client.written, connection, offset + size),
          unmatched: dict.insert(client.unmatched, connection, unmatched),
        ),
        connection:,
        line:,
        first_wanted:,
      )
    }
    Error(_) ->
      Error(Differs(
        connection:,
        line:,
        difference: Difference(
          offset: result.unwrap(dict.get(client.written, connection), 0),
          recorded: decode(bytes: result.unwrap(first_wanted, <<>>)),
          written: Undecoded(buffer),
        ),
      ))
  }
}

/// Waits for the end of the connection: a close of the client's is awaited in
/// the shell, which must have taken every input, the close among them, and then
/// ended; a close of the server's is awaited on the socket, and no byte may come
/// before it.
fn await_end(
  session session: Session,
  replay replay: Replay,
  client client: Client,
  connection connection: String,
  line line: Int,
  by by: Side,
) -> Result(Client, Failure) {
  let table = process.named_subject(replay.table.name)
  let assert Ok(recorded) =
    list.find(session.connections, fn(candidate) {
      candidate.name == connection
    })
    as "the plan names a connection of the session"
  let unmatched =
    result.unwrap(dict.get(client.unmatched, connection), nothing_unmatched)
  let reader = reader_for(client:, connection:, line:)
  // A frame that reads as a server message and that the recording lacks is
  // tolerated; any other frame, and any bare frame or part of a frame, is not.
  let leftover =
    list.sort(unmatched.bare, fn(a, b) { int.compare(a.offset, b.offset) })
    |> list.append(
      list.filter(unmatched.other, fn(found) {
        case see(found.bytes, reader) {
          Seen(..) -> False
          Unread(..) -> True
        }
      }),
    )
    |> list.first
    |> result.map(fn(first) { first.bytes })
    |> result.lazy_unwrap(fn() {
      result.unwrap(dict.get(client.buffers, connection), <<>>)
    })
  use Nil <- result.try(case leftover {
    <<>> -> Ok(Nil)
    _ -> Error(Unexpected(connection:, line:, written: decode(bytes: leftover)))
  })
  let client =
    Client(
      ..client,
      extras: list.append(
        client.extras,
        list.map(unmatched.other, fn(found) {
          #(connection, line, decoded_by(see(found.bytes, reader)))
        }),
      ),
    )
  case by {
    wire_recording.Client -> {
      let inputs = list.length(inputs_of(recorded))
      case
        replay_table.await_taken(
          table:,
          connection:,
          inputs:,
          within_ms: replay.wait_ms,
        )
      {
        Ok(Nil) ->
          await_shells_end(
            table:,
            wait_ms: replay.wait_ms,
            client:,
            connection:,
            line:,
          )
        Error(replay_table.Mismatched(mismatch:)) ->
          Error(mismatch_failure(connection, mismatch))
        Error(replay_table.TimedOut(taken:)) ->
          Error(NeverTaken(
            connection:,
            line:,
            input: wire_recording.PeerClosed,
            taken:,
          ))
        Error(replay_table.WaitedTableEnded) -> Error(TableLost)
      }
    }
    wire_recording.Server ->
      case
        mug.receive(
          socket_of(client, connection),
          timeout_milliseconds: replay.wait_ms,
        )
      {
        Ok(written) ->
          Error(Unexpected(connection:, line:, written: decode(bytes: written)))
        Error(mug.Timeout) -> Error(StillOpen(connection:, line:))
        Error(mug.Closed)
        | Error(mug.Econnreset)
        | Error(mug.Econnaborted)
        | Error(mug.Epipe) ->
          case
            replay_table.failure_of(
              table:,
              connection:,
              within_ms: replay.wait_ms,
            )
          {
            Ok(Some(mismatch)) -> Error(mismatch_failure(connection, mismatch))
            Ok(None) ->
              await_shells_end(
                table:,
                wait_ms: replay.wait_ms,
                client:,
                connection:,
                line:,
              )
            Error(replay_table.NotInTime) | Error(replay_table.TableEnded) ->
              Error(TableLost)
          }
        Error(error) ->
          Error(ended(
            replay:,
            connection:,
            line:,
            reason: mug.describe_error(error),
          ))
      }
  }
}

/// Waits until every shell of the connection's player has ended, by its monitor:
/// the connection's own, then each other that took an input, which is a unit's.
/// A unit ends by itself, after the connection, as it takes the end of its watch
/// on it; a server taken down before that would give it `Stopping`, which the
/// recording holds no time for.
fn await_shells_end(
  table table: Subject(replay_table.Command),
  wait_ms wait_ms: Int,
  client client: Client,
  connection connection: String,
  line line: Int,
) -> Result(Client, Failure) {
  case
    replay_table.shell_of(table:, connection:, within_ms: wait_ms),
    replay_table.shells_of(table:, connection:, within_ms: wait_ms)
  {
    Ok(own), Ok(shells) -> {
      use <- bool.guard(
        when: !list.all(option.values([own]), has_ended(_, wait_ms)),
        return: Error(StillOpen(connection:, line:)),
      )
      case list.all(shells, has_ended(_, wait_ms)) {
        True -> Ok(client)
        False -> Error(WorkNeverEnded(connection:, line:))
      }
    }
    _, _ -> Error(TableLost)
  }
}

/// Whether the process has ended, or ends within `wait_ms`.
fn has_ended(shell: Pid, wait_ms: Int) -> Bool {
  let monitor = process.monitor(shell)
  let down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(_down) { Nil })
    |> process.selector_receive(within: wait_ms)
  process.demonitor_process(monitor)
  down == Ok(Nil)
}

/// The failure of an input the shell took that matches no recorded one.
fn mismatch_failure(
  connection: String,
  mismatch: replay_table.Mismatch,
) -> Failure {
  case mismatch {
    replay_table.Unrecorded(line:) -> TookUnrecordedInput(connection:, line:)
    replay_table.OutOfOrder(line:, expected:, taken:) ->
      TookOutOfOrder(connection:, line:, expected:, taken:)
    replay_table.Ambiguous(line:, taken:) ->
      TookAmbiguousInput(connection:, line:, taken:)
    replay_table.TimerShared(timer:) -> TimerIdShared(connection:, timer:)
    replay_table.OtherShell(line:, taken:) ->
      TookAnotherShellsLine(connection:, line:, taken:)
  }
}

/// The failure of a connection that ended where the recording goes on: the
/// mismatch that ended it when its shell met one, else what it logged.
fn ended(
  replay replay: Replay,
  connection connection: String,
  line line: Int,
  reason reason: String,
) -> Failure {
  let table = process.named_subject(replay.table.name)
  case replay_table.failure_of(table:, connection:, within_ms: replay.wait_ms) {
    Ok(Some(mismatch)) -> mismatch_failure(connection, mismatch)
    Ok(None) ->
      EndedEarly(
        connection:,
        line:,
        reason:,
        logged: list.filter_map(logged(replay:), fn(entry) {
          case entry.connection == connection, entry.level {
            True, "warning" | True, "error" -> Ok(entry.text)
            _, _ -> Error(Nil)
          }
        }),
      )
    Error(replay_table.NotInTime) | Error(replay_table.TableEnded) -> TableLost
  }
}

/// `otherwise` when the connection is still open; the failure of one that has
/// ended otherwise.
fn ended_or(
  replay replay: Replay,
  client client: Client,
  connection connection: String,
  line line: Int,
  otherwise otherwise: Failure,
) -> Failure {
  let table = process.named_subject(replay.table.name)
  case replay_table.failure_of(table:, connection:, within_ms: replay.wait_ms) {
    Ok(Some(mismatch)) -> mismatch_failure(connection, mismatch)
    Ok(None) ->
      case mug.receive(socket_of(client, connection), timeout_milliseconds: 0) {
        Ok(_) | Error(mug.Timeout) -> otherwise
        Error(error) ->
          ended(replay:, connection:, line:, reason: mug.describe_error(error))
      }
    Error(replay_table.NotInTime) | Error(replay_table.TableEnded) -> TableLost
  }
}

/// Compares the bytes recorded with the bytes written, as streams, and says
/// where they first differ, with the message each holds there decoded.
pub fn compare(
  recorded recorded: BitArray,
  written written: BitArray,
) -> Result(Nil, Difference) {
  case first_difference(recorded:, written:, offset: 0) {
    Some(offset) ->
      Error(Difference(
        offset:,
        recorded: decode_at(stream: recorded, offset:),
        written: decode_at(stream: written, offset:),
      ))
    None -> Ok(Nil)
  }
}

/// The offset of the first byte at which the streams differ, or at which the
/// shorter ends before the longer.
fn first_difference(
  recorded recorded: BitArray,
  written written: BitArray,
  offset offset: Int,
) -> Option(Int) {
  case recorded, written {
    <<>>, <<>> -> None
    <<byte_recorded, rest_recorded:bytes>>, <<byte_written, rest_written:bytes>>
      if byte_recorded == byte_written
    ->
      first_difference(
        recorded: rest_recorded,
        written: rest_written,
        offset: offset + 1,
      )
    _, _ -> Some(offset)
  }
}

/// What a stream holds at `offset`: nothing when it ended there, else the
/// message whose bytes hold the offset, found by cutting the stream into frames
/// from its start; bytes that are no whole frame before or at the offset are
/// left as they are, from where the frame began.
fn decode_at(stream stream: BitArray, offset offset: Int) -> Decoded {
  use <- bool.guard(
    when: bit_array.byte_size(stream) <= offset,
    return: Undecoded(<<>>),
  )
  message_holding(stream:, offset:)
}

/// The message of the first frame of `stream` that holds the byte at `offset`.
fn message_holding(stream stream: BitArray, offset offset: Int) -> Decoded {
  case frame.take(stream) {
    Ok(Some(#(found, rest))) -> {
      let size = bit_array.byte_size(stream) - bit_array.byte_size(rest)
      case offset < size {
        True -> message_of(found)
        False -> message_holding(stream: rest, offset: offset - size)
      }
    }
    Ok(None)
    | Error(frame.LengthOverLimit(..))
    | Error(frame.LengthBelowHeader(..))
    | Error(frame.ShorterThanHeader(..))
    | Error(frame.LengthDisagrees(..))
    | Error(frame.MessageIdOutOfRange(..)) -> Undecoded(stream)
  }
}

/// Reads the first message of `bytes` with the current codec: a whole frame
/// gives its id, named as the client names it (four hex digits) and its body in
/// hexadecimal; bytes that are no whole frame are left as they are. It reads
/// no cipher, which the replay client does not hold, so a ciphered stream is
/// bytes.
pub fn decode(bytes bytes: BitArray) -> Decoded {
  message_holding(stream: bytes, offset: 0)
}

fn message_of(found: frame.Frame) -> Decoded {
  Message(
    message_id: found.message_id,
    name: frame.message_text(message_id: found.message_id),
    text: wire_recording.hex(found.body),
  )
}
