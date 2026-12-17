//// The wire recorder (genesis_prime/platform/recording/recorder) and the shell's
//// use of it: a connection's file holds its header, a line for each input the
//// shell took with the time its script's clock gave it, a line for each write
//// the socket took and, when the connection ends, a closing line naming the
//// side that closed. Expected values come from these places.
//// - The layout in `genesis_prime/platform/recording/wire_recording`: a header (rule, client
////   build, tables digest, seed, accept ordinal), `Took` and `Wrote` lines in
////   the order they happened, a closing line, and a sequence number growing
////   from line to line.
//// - The script a test gives the listener: the seed and the times it hands the
////   connection are the values the file must hold, and the rule
////   (`script_rule`) writes the seed and the time of each input it takes, so
////   the bytes the client reads are a second record of them.
//// - The shell's own words (genesis_prime/platform/socket/shell): a client's close
////   is the input `PeerClosed` and ends the connection from the client's side,
////   the server's stop is `Stopping` and ends it from the server's; a
////   connection that is killed leaves no closing line; a recording that cannot
////   be written ends the connection before the step's effects.

import bots/socket_read
import genesis_prime/platform/recording/recorder.{WriteError}
import genesis_prime/platform/recording/wire_recording.{
  type Closing, Accepted, Client, Closing, Cut, Header, PeerClosed, Read,
  Recording, Server, Took, Wrote,
}
import genesis_prime/platform/recording/writer
import genesis_prime/platform/seed
import genesis_prime/platform/socket/script.{Issued, Script}
import genesis_prime/platform/socket/shell
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type Now, Effects, Now}
import gleam/bit_array
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import mug
import root/ask_support
import simplifile
import support/already_there
import support/asking_rule
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/recording_support
import support/script_rule
import support/supervisor_children
import tools/open_wait
import tools/owned_test

fn seed_value() -> seed.Seed {
  let assert Ok(value) =
    seed.from_bytes(recording_support.counting_seed_bytes())
    as "32 bytes are a seed"
  value
}

pub fn with_no_recorder_nothing_is_opened_or_written_test() -> Nil {
  use <- owned_test.run(30_000)
  assert recorder.open_if(
      recorder: None,
      rule_name: "script_rule",
      connection: 1,
      accept_ordinal: 1,
      seed: seed_value(),
    )
    == Ok(None)
    as "no recorder opens no recording"
  assert recorder.taken(
      writer: None,
      sequence: 1,
      shell: None,
      at: Now(monotonic_ms: 0, filetime: 0),
      input: Accepted,
    )
    == Ok(Nil)
  assert recorder.sent(writer: None, sequence: 2, bytes: <<1>>) == Ok(Nil)
  assert recorder.close_if(writer: None, sequence: 3, by: Server) == Ok(Nil)
}

pub fn a_connections_file_is_named_after_its_rule_with_dots_and_its_number_test() -> Nil {
  use <- owned_test.run(30_000)
  assert recorder.file_name(
      rule_name: "genesis_prime/login/sts_connection",
      connection: 3,
    )
    == "genesis_prime.login.sts_connection-3.jsonl"
    as "the rule's module with a dot for each slash, a dash, the connection's number and the JSON-lines suffix"
  assert recorder.file_name(rule_name: "script_rule", connection: 12)
    == "script_rule-12" <> recorder.file_suffix
}

pub fn a_recorder_opens_one_file_for_each_connection_and_never_overwrites_it_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let rule_name = "genesis_prime/login/sts_connection"
  let assert Ok(Some(writer)) =
    recorder.open_if(
      recorder: Some(recording_support.wire_recorder(folder)),
      rule_name:,
      connection: 3,
      accept_ordinal: 7,
      seed: seed_value(),
    )
    as "the recording opens"
  let path = folder <> "/genesis_prime.login.sts_connection-3.jsonl"
  assert simplifile.read(path)
    == Ok(
      wire_recording.encode_header(Header(
        format: wire_recording.format,
        rule: rule_name,
        client_build: 16_042,
        tables_digest: None,
        seed: seed_value(),
        accept_ordinal: 7,
        realm: None,
        character_slots: 2,
        camp_countdown_ms: None,
        dev_commands: None,
        content: None,
      )),
    )
    as "the file is named after the rule, with / as a dot, and the connection, and holds the header alone"
  let at = Now(monotonic_ms: -4, filetime: 9)
  assert recorder.taken(
      writer: Some(writer),
      sequence: 10,
      shell: None,
      at:,
      input: Accepted,
    )
    == Ok(Nil)
  assert recorder.sent(writer: Some(writer), sequence: 11, bytes: <<1, 2>>)
    == Ok(Nil)
  assert recorder.close_if(writer: Some(writer), sequence: 12, by: Client)
    == Ok(Nil)
  assert wire_recording.read(recording_support.wire_text_in(folder))
    == Ok(Recording(
      header: Header(
        format: wire_recording.format,
        rule: rule_name,
        client_build: 16_042,
        tables_digest: None,
        seed: seed_value(),
        accept_ordinal: 7,
        realm: None,
        character_slots: 2,
        camp_countdown_ms: None,
        dev_commands: None,
        content: None,
      ),
      lines: [Took(10, at, Accepted), Wrote(11, <<1, 2>>)],
      closing: Some(Closing(12, Client)),
    ))
    as "each call appended its line, and the closing line ended the file"
  let assert Error(WriteError(path: failed, ..)) =
    recorder.open_if(
      recorder: Some(recording_support.wire_recorder(folder)),
      rule_name:,
      connection: 3,
      accept_ordinal: 8,
      seed: seed_value(),
    )
    as "a file that is there is never overwritten"
  assert failed == path as "the error names the file"
}

pub fn a_recorder_records_the_digest_of_the_tables_in_the_header_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let assert Ok(Some(_)) =
    recorder.open_if(
      recorder: Some(recorder.new(
        folder:,
        client_build: 16_042,
        tables_digest: Some("C3D4"),
        realm: None,
        character_slots: 2,
        camp_countdown_ms: None,
        dev_commands: None,
        content: None,
      )),
      rule_name: "script_rule",
      connection: 1,
      accept_ordinal: 1,
      seed: seed_value(),
    )
    as "the recording opens"
  assert string.contains(
    recording_support.wire_text_in(folder),
    "\"tables_digest\":\"C3D4\"",
  )
    as "the header holds the digest of the tables the server loaded"
}

/// A script that gives each input a time of its own, told to `given` as it is
/// given, and the seed of 0 to 31 and the ordinal `ordinal`; a timer it is
/// asked to start is never started.
fn scripted(
  ordinal: Int,
  given: Subject(#(wire_recording.Input, Now)),
) -> script.Scripts {
  fn() {
    Ok(Issued(
      ordinal:,
      script: Script(
        seed: seed_value(),
        clock: fn(input) {
          let number = recording_support.unique_number()
          let now = Now(monotonic_ms: number, filetime: number * 7)
          process.send(given, #(input, now))
          now
        },
        node_monotonic_ms: fn(_now) { runtime.monotonic_ms() },
        schedule: fn(_subject, _timer, _reference, _after_ms) { fn() { Nil } },
        next_read: fn() { None },
        caused: fn(stamp) { stamp },
        dispatched: fn() { Nil },
        finished: fn() { Nil },
      ),
    ))
  }
}

fn start(
  folder folder: String,
  scripts scripts: script.Scripts,
) -> ask_support.Server {
  start_ruled(rule: script_rule.rule(), folder:, scripts:)
}

/// As `start`, for connections that run `rule`.
fn start_ruled(
  rule rule: step.ConnectionRule(Nil, Nil, Nil, Nil, Nil),
  folder folder: String,
  scripts scripts: script.Scripts,
) -> ask_support.Server {
  start_recording(rule:, records: recording_support.records(folder), scripts:)
}

/// As `start_ruled`, for a connection recorded through `records`.
fn start_recording(
  rule rule: step.ConnectionRule(Nil, Nil, Nil, Nil, Nil),
  records records: writer.Records,
  scripts scripts: script.Scripts,
) -> ask_support.Server {
  ask_support.start_driven(
    rule:,
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder: Some(records),
    scripts:,
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
pub fn a_connection_is_recorded_input_by_input_with_the_time_its_script_gave_each_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let given = process.new_subject()
  let records = recording_support.records(folder)
  let server =
    start_recording(
      rule: script_rule.rule(),
      records:,
      scripts: scripted(5, given),
    )
  let client = ask_support.connect(server)
  let accepted_record = ask_support.read_bytes(client, 49)
  let assert Ok(writers) = process.named(records.writers)
    as "the writer supervisor runs"
  assert list.length(supervisor_children.in_start_order(writers)) == 1
    as "the recorded connection has one writer, a child of the writer supervisor"
  assert mug.send(client, <<1, 2, 3, 4>>) == Ok(Nil) as "bytes"
  let read_record = ask_support.read_bytes(client, 17)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let watched = process.monitor(connection)
  assert mug.shutdown(client) == Ok(Nil) as "the client closed"
  let _reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after the client closed",
    )
  let assert Ok(#(Accepted, first)) =
    already_there.look(
      given,
      because: "the connection's end follows every call of its clock, and the script that sends given runs in the connection",
    )
    as "the clock was called for the accept"
  let assert Ok(#(Read(<<1, 2, 3, 4>>), second)) =
    already_there.look(
      given,
      because: "the connection's end follows every call of its clock, and the script that sends given runs in the connection",
    )
    as "the clock was called for the read, told its bytes"
  let assert Ok(#(PeerClosed, third)) =
    already_there.look(
      given,
      because: "the connection's end follows every call of its clock, and the script that sends given runs in the connection",
    )
    as "the clock was called for the client's close"
  assert already_there.look(
      given,
      because: "the connection's end follows every call of its clock, and the script that sends given runs in the connection",
    )
    == Error(Nil)
    as "no other input was taken, so no other call was made"
  let assert Ok(Recording(header:, lines:, closing: Some(closing))) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole"
  assert header.seed == seed_value() && header.accept_ordinal == 5
    as "the header holds the script's seed and ordinal"
  assert header.rule == "script_rule"
  let accepted_bytes = accepted_bytes(first)
  let read_bytes = script_rule.read_record_bytes(second)
  assert without_sequences(lines)
    == [
      Took(0, first, Accepted),
      Wrote(0, accepted_bytes),
      Took(0, second, Read(<<1, 2, 3, 4>>)),
      Wrote(0, read_bytes),
      Took(0, third, PeerClosed),
    ]
    as "each input with the time the script gave it, each write after its input"
  assert accepted_record == accepted_bytes && read_record == read_bytes
    as "the client read what the file says the shell wrote"
  assert grows(lines, closing) as "sequence numbers grow from line to line"
  assert closing.by == Client as "the shell's last input was the client's close"
  event_wait.until("the connection's writer ends with it", fn() {
    supervisor_children.in_start_order(writers) == []
  })
}

/// What the script rule writes when accepted at `now`, with the tests' seed.
fn accepted_bytes(now: Now) -> BitArray {
  <<
    script_rule.accepted,
    recording_support.counting_seed_bytes():bits,
    now.monotonic_ms:64,
    now.filetime:64,
  >>
}

/// The lines with every sequence number set to 0, so a test compares what the
/// lines say and checks the numbers on their own.
fn without_sequences(
  lines: List(wire_recording.Line),
) -> List(wire_recording.Line) {
  list.map(lines, fn(line) {
    case line {
      Took(at:, input:, ..) -> Took(0, at, input)
      wire_recording.TookBy(at:, input:, shell:, ..) ->
        wire_recording.TookBy(0, at, input, shell)
      Wrote(bytes:, ..) -> Wrote(0, bytes)
    }
  })
}

/// Whether each line's sequence number is above the one before it, the closing
/// line's above the last line's.
fn grows(lines: List(wire_recording.Line), closing: Closing) -> Bool {
  let numbers =
    list.append(
      list.map(lines, fn(line) {
        case line {
          Took(sequence:, ..)
          | wire_recording.TookBy(sequence:, ..)
          | Wrote(sequence:, ..) -> sequence
        }
      }),
      [closing.sequence],
    )
  list.zip(numbers, list.drop(numbers, 1))
  |> list.all(fn(pair) { pair.0 < pair.1 })
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
pub fn a_server_stop_ends_the_recording_from_the_servers_side_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let given = process.new_subject()
  let server = start(folder:, scripts: scripted(1, given))
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  ask_support.stop(server)
  let assert Ok(Recording(lines:, closing: Some(closing), ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole: the rule stopped in time"
  let assert [Took(input: Accepted, ..), Wrote(..), Took(input: stopping, ..)] =
    lines
    as "the accept, its write and the stop"
  assert stopping == wire_recording.Stopping
  assert closing.by == Server as "the server's stop ended the connection"
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
/// A connection that is killed after it took `Stopping` leaves a recording cut
/// after the stop's line: the line is written before the rule's step, so the
/// kill, whenever it comes, finds it on disk, and no closing line follows. The
/// test sends the kill itself, whatever the rule does; that the listener's
/// connections are given `shutdown_ms` before they are killed is checked in
/// `listener_test`.
pub fn a_connection_killed_after_it_took_stopping_leaves_a_recording_cut_after_the_stops_line_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let given = process.new_subject()
  let took_stopping = process.new_subject()
  let ignoring =
    step.Rule(
      ..script_rule.rule(),
      step: fn(state, input: step.ConnectionInput(Nil, Nil)) {
        case input.event {
          step.Stopping(..) -> {
            process.send(took_stopping, Nil)
            #(state, Effects([]))
          }
          step.OwnEvent(..) | step.WatchEnded(..) ->
            script_rule.step(state, input)
        }
      },
    )
  let server = start_ruled(rule: ignoring, folder:, scripts: scripted(1, given))
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let ended = process.monitor(connection)
  let stopped = ask_support.begin_stop_tree(server.supervisor)
  let Nil =
    open_wait.received(
      from: took_stopping,
      what: "the connection to take Stopping and not stop",
    )
  process.kill(connection)
  assert ask_support.ended(
      watched: ended,
      what: "the connection to end by the kill",
    )
    == process.Killed
    as "the connection ended by the kill, not by its own stop"
  let _reason =
    ask_support.ended(
      watched: stopped,
      what: "the tree to end after its connection was killed",
    )
  assert wire_recording.read(recording_support.wire_text_in(folder))
    == Error(Cut(lines: 4))
    as "the header, the accept, its write and the stop, then nothing: killed before it closed"
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
pub fn a_recording_that_cannot_be_written_ends_the_connection_before_the_steps_effects_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // A file where the recording folder should be: the recording cannot open.
  let blocked = folder <> "/blocked"
  let assert Ok(Nil) = simplifile.write(blocked, "")
    as "a file stands where the folder should be"
  let given = process.new_subject()
  let server = start(folder: blocked, scripts: scripted(1, given))
  let client = ask_support.connect(server)
  assert socket_read.receive(
      limit: socket_read.Open,
      socket: client,
      what: "the connection to close",
    )
    == Error(mug.Closed)
    as "the connection closed without the accept's record, the accept's effect"
  ask_support.stop(server)
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
pub fn an_input_is_recorded_with_the_reading_its_scripts_clock_gave_at_its_cause_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let time = driven_time.new()
  let server =
    ask_support.start_driven(
      rule: script_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: Some(recording_support.records(folder)),
      scripts: ask_support.driven_scripts(time),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  // Each input is bounded by the test's own readings of the driven clock around
  // the action that caused it, and the test moves the clock between inputs, so a
  // reading reused from an earlier input falls outside.
  let before_accept = clock_ms(time)
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  let after_accept = clock_ms(time)
  driven_time.advance(time:, ms: 1)
  let before_read = clock_ms(time)
  assert mug.send(client, <<1>>) == Ok(Nil) as "bytes"
  let _read = ask_support.read_bytes(client, 17)
  let after_read = clock_ms(time)
  driven_time.advance(time:, ms: 1)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let watched = process.monitor(connection)
  let before_close = clock_ms(time)
  assert mug.shutdown(client) == Ok(Nil) as "the client closed"
  let _reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after the client closed",
    )
  let after_close = clock_ms(time)
  let assert Ok(Recording(header:, lines:, ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole"
  assert bit_array.byte_size(seed.bytes(header.seed)) == 32
    as "the server's script draws 32 bytes"
  let assert [
    Took(at: accepted, ..),
    Wrote(..),
    Took(at: read, ..),
    Wrote(..),
    Took(at: closed, ..),
  ] = lines
    as "an accept, a read and a close, each with its writes"
  assert accepted.monotonic_ms >= before_accept
    && accepted.monotonic_ms <= after_accept
    && read.monotonic_ms >= before_read
    && read.monotonic_ms <= after_read
    && closed.monotonic_ms >= before_close
    && closed.monotonic_ms <= after_close
    as "an input's reading lies between the test's readings around its cause"
  assert accepted.monotonic_ms < read.monotonic_ms
    && read.monotonic_ms < closed.monotonic_ms
    as "each input took a reading of its own: the clock moved between them"
  ask_support.stop(server)
}

/// The driven clock's reading, in milliseconds.
fn clock_ms(time: driven_time.Time) -> Int {
  driven_time.now(time:).monotonic_ms
}

/// The source files that hold `needle`, other than the recorder's own.
fn callers_of(needle: String) -> List(String) {
  let assert Ok(files) = simplifile.get_files("src")
    as "the source files are listed"
  list.filter(files, fn(path) {
    let assert Ok(text) = simplifile.read(path) as "a source file reads"
    string.ends_with(path, ".gleam")
    && path != "src/genesis_prime/platform/recording/recorder.gleam"
    && string.contains(text, needle)
  })
}

pub fn only_a_sitting_makes_a_wire_recorder_and_only_the_servers_start_asks_for_one_test() -> Nil {
  use <- owned_test.run(30_000)
  assert callers_of("recorder.new(") == ["src/genesis_prime/root/sitting.gleam"]
    as "only a sitting makes a wire recorder"
  assert callers_of("sitting.recorded(") == ["src/genesis_prime.gleam"]
    as "only the server's start turns a sitting on, for the folder GENESIS_RECORD_DIR names"
}

/// What the connection's shell does around an ask, in the order it does it: it gives its writer
/// to the request (`Handed`), then makes the ask through the directory (`AskMade`).
type AskStep {
  Handed(writer.Writer)
  AskMade
}

/// The settings of a connection that asks the asking rule's directory, which answers nothing, with a
/// hook that sends each writer the shell puts in a request to `events`, and a directory that sends
/// `AskMade` there: both run in the connection's shell, so `events` has one sender.
fn handing_settings(
  time time: driven_time.Time,
  events events: Subject(AskStep),
  recorded wire_recorder: Option(writer.Records),
) -> shell.Settings(
  Nil,
  asking_rule.State,
  Nil,
  asking_rule.Answer,
  asking_rule.Request,
) {
  shell.Settings(
    ..ask_support.driven_settings(
      rule: asking_rule.rule(),
      directory: fn(_request, _deadline, _reply) {
        process.send(events, AskMade)
        Error(Nil)
      },
      wire_recorder:,
      scripts: ask_support.driven_scripts(time:),
      send_deadline_ms: ask_support.beyond_the_test_ms,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      deliver: fn(_address, _request) { Error(Nil) },
    ),
    recorded: fn(request, writer) {
      process.send(events, Handed(writer))
      request
    },
  )
}

// Whole server: the shell's writer is held before the outcome of its ask is written, which only a listener's connection can show
pub fn the_writer_a_shell_gives_its_ask_is_held_before_the_ask_is_answered_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let time = driven_time.new()
  let events = process.new_subject()
  let records = recording_support.records(folder)
  let server =
    ask_support.start_with(
      connection: handing_settings(time:, events:, recorded: Some(records)),
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.echo_command,
    1,
    wait_ms: ask_support.patient,
  )
  let asked = ask_support.read_record(client)
  assert asked.letter == asking_rule.asked
    as "the first record is the ask's own"
  let outcome = ask_support.read_record(client)
  assert outcome.letter == asking_rule.outcome
    as "the second record is the answered ask's outcome"
  let assert Handed(_writer) =
    open_wait.received(from: events, what: "the shell's first step of the ask")
    as "the shell gave its writer to the request before it made the ask"
  assert open_wait.received(
      from: events,
      what: "the shell's second step of the ask",
    )
    == AskMade
    as "and only then made the ask, which the answer follows"
}

// Whole server: the connection shell gives its asks one writer and ends on a unit's failure notice, which only a listener's connection holds
pub fn a_shell_gives_each_ask_its_connections_one_writer_and_a_failure_a_unit_reports_ends_the_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  // The shell puts its writer in the request it asks (`Settings.recorded`), as the root does
  // for the join. Rows: recorded, where a second ask (a second stay of the connection) gets the
  // same writer and starts no other, and the failure a unit reports through it ends the
  // connection as its own failed write would, at once and not at its next write; not recorded,
  // where the hook is never called.
  list.each([True, False], fn(recorded) {
    use folder <- recording_support.in_folder
    let time = driven_time.new()
    let events = process.new_subject()
    let records = recording_support.records(folder)
    let settings =
      handing_settings(time:, events:, recorded: case recorded {
        True -> Some(records)
        False -> None
      })
    let server =
      ask_support.start_with(connection: settings, with: fn(builder) { builder })
    let client = ask_support.connect(server)
    list.each([1, 2], fn(number) {
      ask_support.command(
        client,
        asking_rule.echo_command,
        number,
        wait_ms: ask_support.patient,
      )
      // The rule writes two records for an ask: `asked` before the ask is made and `outcome`
      // after it is answered. The writer is handed over in between, so the outcome record is
      // the event that proves the hand-over of this ask.
      let _asked = ask_support.read_record(client)
      let _outcome = ask_support.read_record(client)
    })
    let assert [connection] = ask_support.connections(server)
      as "one connection process"
    let _settled = mailbox_support.settled(connection)
    let handed =
      list.filter_map(
        already_there.drained(
          events,
          because: "settled(connection) follows both asks the shell made, and the hook and the directory run in it",
        ),
        fn(step) {
          case step {
            Handed(writer) -> Ok(writer)
            AskMade -> Error(Nil)
          }
        },
      )
    case recorded {
      True -> {
        let assert [first, second] = handed
          as "the shell gave its writer to the request it asked and to the second request it asked"
        assert first == second
          as "the second ask gets the connection's same writer"
        let assert Ok(writers) = process.named(records.writers)
          as "the writer supervisor runs"
        assert list.length(supervisor_children.in_start_order(writers)) == 1
          as "the two asks started no writer beyond the connection's"
        let assert Ok(Nil) = simplifile.delete(folder)
          as "the folder is removed"
        let assert Error(writer.Failed(_error)) =
          writer.taken_by(
            first,
            shell: "unit",
            at: Now(monotonic_ms: 1, filetime: 1),
            input: wire_recording.Woken,
          )
          as "a line the file refuses fails the unit's call"
        let _settled = mailbox_support.settled(connection)
        assert !process.is_alive(connection)
          as "the connection was told of the failure and ended, though it took no input and wrote nothing"
        let assert Ok(Nil) = simplifile.create_directory_all(folder)
          as "the folder is there for the test's end"
        Nil
      }
      False -> {
        assert handed == []
          as "a connection with no recorder gives its asks no writer"
      }
    }
  })
}

/// On accept, stops, then writes 16 MiB and 1 KiB: the second write waits for a client that
/// never reads and, under a send deadline of 0, fails after the rule's `Stop`.
fn stop_then_write_rule() -> step.ConnectionRule(Nil, Nil, Nil, Nil, Nil) {
  step.Rule(
    ..script_rule.rule(),
    name: "stop_then_write_rule",
    step: fn(state, input: step.ConnectionInput(Nil, Nil)) {
      case input.event {
        step.OwnEvent(step.Accepted(..)) -> #(
          state,
          step.Effects([
            step.Stop,
            step.OwnEffect(step.Write(<<0:size(134_217_728)>>)),
            step.OwnEffect(step.Write(<<0:size(8192)>>)),
          ]),
        )
        step.OwnEvent(..) | step.Stopping(..) | step.WatchEnded(..) ->
          script_rule.step(state, input)
      }
    },
  )
}

// Whole server: the wire recorder writes the file of a real connection under a listener, in the writer's order, which no layer below holds
pub fn a_write_that_fails_after_the_rules_stop_is_marked_failed_in_the_recording_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let time = driven_time.new()
  let settings =
    ask_support.driven_settings(
      rule: stop_then_write_rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: Some(recording_support.records(folder)),
      scripts: ask_support.driven_scripts(time:),
      send_deadline_ms: 0,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      deliver: fn(_address, _request) { Error(Nil) },
    )
  let server =
    ask_support.start_with(connection: settings, with: fn(builder) { builder })
  let client = ask_support.connect(server)
  // Whichever of the two writes the socket refuses, the connection ends with the failed send
  // and closes its recording.
  event_wait.until("the connection to end and close its recording", fn() {
    case result.unwrap(simplifile.read_directory(folder), []) {
      [_file] ->
        wire_recording.read(recording_support.wire_text_in(folder))
        |> result.map(fn(recording) { recording.closing != None })
        |> result.unwrap(False)
      [] | [_, _, ..] -> False
    }
  })
  let _still_open = client
  let assert Ok(Recording(lines:, closing: Some(_closing), ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole"
  let assert Ok(last) = list.last(lines) as "the file holds lines"
  assert case last {
    Took(input: wire_recording.WriteFailed, ..) -> True
    Took(..) | wire_recording.TookBy(..) | Wrote(..) -> False
  }
    as "the bytes the socket refused are followed by the write_failed input, the recording's form for a send that failed"
}
