//// What a connection takes from its script (genesis_prime/platform/socket/script):
//// the seed, the time of each input and the timers, and, under a replay, the
//// byte count of the next recorded read. Expected values come from these
//// places.
//// - The shell's contract in the doc comments of `genesis_prime/platform/socket/shell`
////   and `genesis_prime/platform/socket/script`: the seed of `Accepted` and the
////   time of each input are the script's, a timer starts through the script's
////   scheduler, and a script whose `next_read` gives a byte count has the shell
////   hold what the socket delivers, taking no other input, until it holds that
////   many bytes.
//// - The script the test hands the listener: its seed and times are the values
////   the rule (`script_rule`) writes back, so the bytes the client reads are a
////   record of what the shell took from the script.
//// - The operating system's own script: 32 bytes from the strong random
////   source, the node's monotonic clock and `process.send_after`.
//// - The bound of a held read: a timer the shell starts once, at the first part,
////   through the script's scheduler, for 5 s. The tests give a scheduler that
////   reports it and fire it themselves.
//// Every wait is for bytes the server writes, with a deadline a passing test
//// never reaches.

import bots/socket_read
import genesis_prime/platform/recording/wire_recording.{
  Accepted, PeerClosed, Read, Recording, Server, Took, Wrote,
}
import genesis_prime/platform/seed
import genesis_prime/platform/socket/registry
import genesis_prime/platform/socket/script.{
  type Elapsed, type Scripts, Elapsed, Issued, Script,
}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Address, type Now, type TimerId, ConnectionId, Now, Sessions, TimerId,
}
import genesis_prime/platform/step/watch
import gleam/bit_array
import gleam/erlang/atom
import gleam/erlang/process.{type Pid, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import map/map_support
import mug
import root/ask_support
import root/signalling_rule
import support/already_there
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/recording_support
import support/script_rule
import tools/open_wait
import tools/owned_test

// ---- the server's own script ----

pub fn the_servers_script_draws_each_seed_from_the_system_and_numbers_the_connections_in_order_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(first) = script.operating_system() as "the server's script"
  let assert Ok(second) = script.operating_system() as "and another"
  assert bit_array.byte_size(seed.bytes(first.script.seed)) == 32
    && bit_array.byte_size(seed.bytes(second.script.seed)) == 32
    as "32 bytes, as the STS cipher's key is drawn"
  assert first.script.seed != second.script.seed
    as "a seed is drawn for each connection"
  assert second.ordinal > first.ordinal
    as "the ordinal grows with each connection, so the order of accepts is recorded and never inferred from times"
  let before = runtime.monotonic_ms()
  let Now(monotonic_ms:, ..) = first.script.clock(Accepted)
  let after = runtime.monotonic_ms()
  assert monotonic_ms >= before && monotonic_ms <= after
    as "the clock is the node's own monotonic clock"
  assert first.script.next_read() == None
    as "the server fixes no size for a read: what arrived is the input"
}

pub fn the_servers_node_time_for_an_input_is_the_monotonic_reading_of_its_own_now_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(issued) = script.operating_system() as "the server's script"
  // A time no read of the node's clock gives: a second read would not return it.
  let now = Now(monotonic_ms: 4242, filetime: 7)
  assert issued.script.node_monotonic_ms(now) == 4242
    as "the one read of the clock is the node's time too, so an ask's deadline the rule writes is the one the shell counts"
}

pub fn the_servers_players_script_takes_the_nodes_clock_and_its_hooks_do_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(player) = script.operating_system_player(7)
    as "the server hands any ordinal a script for a second shell"
  assert player.next_read() == None as "the server fixes no size for a read"
  // Stamps no read of the node's clock gives: the clock ignores them.
  let stamp = Now(monotonic_ms: 4242, filetime: 7)
  let other = Now(monotonic_ms: 9, filetime: 3)
  let before = runtime.monotonic_ms()
  let first = player.caused(stamp)
  let second = player.caused(other)
  let after = runtime.monotonic_ms()
  assert first.monotonic_ms >= before && second.monotonic_ms <= after
    as "a message a peer shell caused is taken at the node's own time"
  assert first != stamp && second != other
    as "the stamp a peer sent is not the time"
  assert player.dispatched() == Nil && player.finished() == Nil
    as "the hooks that count work in flight do nothing"
  let assert Ok(issued) = script.operating_system() as "the server's script"
  assert issued.script.dispatched() == Nil && issued.script.finished() == Nil
    as "the connection's own script has the same hooks"
  assert issued.script.caused(stamp) != stamp
    as "and the same clock for a stamped input"
}

pub fn the_servers_scheduler_sends_the_timer_to_the_subject_after_its_time_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(issued) = script.operating_system() as "the server's script"
  let fired = process.new_subject()
  let reference = reference.new()
  let _cancel = issued.script.schedule(fired, TimerId(4), reference, 1)
  assert open_wait.received(
      from: fired,
      what: "the timer's message to the connection",
    )
    == script.Elapsed(timer: TimerId(4), reference:)
    as "the timer's message names the timer and the reference of its start"
}

// Whole server: the server's own script feeds the recorder of a real connection, each input with the node's monotonic reading taken at its cause
/// The server's own script (`script.operating_system`) feeds the recorder: each
/// input is recorded with the node's monotonic reading taken at its cause.
pub fn the_servers_script_gives_the_recorder_readings_between_the_tests_own_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let server =
    ask_support.start_driven(
      rule: script_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: Some(recording_support.records(folder)),
      scripts: script.operating_system,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  // Each input is bounded by the test's own readings around the action that
  // caused it, so a reading reused from an earlier input falls outside.
  let before_accept = ask_support.monotonic_ms()
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  let after_accept = ask_support.monotonic_ms()
  let before_read = ask_support.monotonic_ms()
  assert mug.send(client, <<1>>) == Ok(Nil) as "bytes"
  let _read = ask_support.read_bytes(client, 17)
  let after_read = ask_support.monotonic_ms()
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let watched = process.monitor(connection)
  let before_close = ask_support.monotonic_ms()
  assert mug.shutdown(client) == Ok(Nil) as "the client closed"
  let _reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after the client closed",
    )
  let after_close = ask_support.monotonic_ms()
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
  ask_support.stop(server)
}

// ---- a given script ----

/// A script with the seed `0..31`, the same time for every input and no timer.
fn fixed(now: Now) -> Scripts {
  fn() {
    Ok(Issued(
      ordinal: 1,
      script: Script(
        seed: counting_seed(),
        clock: fn(_input) { now },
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

fn counting_seed() -> seed.Seed {
  let assert Ok(counting) =
    seed.from_bytes(recording_support.counting_seed_bytes())
    as "32 bytes are a seed"
  counting
}

fn start_script_rule(scripts: Scripts) -> ask_support.Server {
  ask_support.start_driven(
    rule: script_rule.rule(),
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder: None,
    scripts:,
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

/// The bytes a client reads from a connection of the script rule whose script
/// is `scripts`: the accept's record and the record of one read.
fn one_session(server: ask_support.Server) -> BitArray {
  let client = ask_support.connect(server)
  let accepted = ask_support.read_bytes(client, 49)
  assert mug.send(client, <<1, 2, 3>>) == Ok(Nil) as "bytes"
  let read = ask_support.read_bytes(client, 17)
  let assert Ok(Nil) = mug.shutdown(client) as "the client closed"
  <<accepted:bits, read:bits>>
}

// Whole server: a given script gives the same bytes on two connections of a real listener
pub fn a_given_script_gives_the_same_bytes_twice_test() -> Nil {
  use <- owned_test.run(30_000)
  let now = Now(monotonic_ms: -9, filetime: 123_456_789_012_345_678)
  let server = start_script_rule(fixed(now))
  let first = one_session(server)
  let second = one_session(server)
  assert first == second
    as "the same seed and the same times give the same bytes, whichever connection takes them"
  assert first
    == <<
      script_rule.accepted,
      recording_support.counting_seed_bytes():bits,
      now.monotonic_ms:64,
      now.filetime:64,
      script_rule.read,
      now.monotonic_ms:64,
      now.filetime:64,
    >>
    as "the bytes are the seed and the time the script gave, in the rule's records"
  ask_support.stop(server)
}

// Whole server: each connection of one listener takes a script of its own, which shows in the time its records hold
pub fn two_connections_of_one_listener_each_take_a_script_of_their_own_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each call of `scripts` makes a script whose time is the number it drew,
  // so which script a connection took shows in the time its records hold.
  let server =
    start_script_rule(fn() {
      let drawn = recording_support.unique_number()
      fixed(Now(monotonic_ms: drawn, filetime: drawn * 10))()
    })
  let client_one = ask_support.connect(server)
  let one = accepted_script(ask_support.read_bytes(client_one, 49))
  let client_two = ask_support.connect(server)
  let two = accepted_script(ask_support.read_bytes(client_two, 49))
  assert one.0 == recording_support.counting_seed_bytes()
    && two.0 == recording_support.counting_seed_bytes()
    as "each script's seed is the one it was made with"
  assert one.1.filetime == one.1.monotonic_ms * 10
    && two.1.filetime == two.1.monotonic_ms * 10
    as "each connection's time is of one script: its two numbers go together"
  assert one.1.monotonic_ms < two.1.monotonic_ms
    as "the second connection took the script made second"
  ask_support.stop(server)
}

/// The seed and the time of an accept's record of the script rule.
fn accepted_script(record: BitArray) -> #(BitArray, Now) {
  let assert <<
    letter,
    seed:bytes-size(32),
    monotonic_ms:64-signed,
    filetime:64,
  >> = record
    as "an accept's record is a letter, 32 bytes and two 64-bit numbers"
  assert letter == script_rule.accepted
  #(seed, Now(monotonic_ms:, filetime:))
}

// Whole server: a listener that has no script to give closes the real connection with no accept's write
pub fn a_connection_with_no_script_to_take_is_closed_and_takes_no_input_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = start_script_rule(fn() { Error(Nil) })
  let client = ask_support.connect(server)
  assert socket_read.receive(
      limit: socket_read.Open,
      socket: client,
      what: "the connection to close",
    )
    == Error(mug.Closed)
    as "the connection closes with no accept's write"
  ask_support.stop(server)
}

// ---- timers through the script's scheduler ----

// Whole server: a real shell starts a timer through the script's scheduler, and it fires when the scheduler says
pub fn a_timer_starts_through_the_scripts_scheduler_and_fires_when_the_script_says_test() -> Nil {
  use <- owned_test.run(30_000)
  let started = process.new_subject()
  let time = driven_time.new()
  let scripts = fn() {
    let assert Ok(issued) = ask_support.driven_scripts(time)()
    Ok(
      Issued(
        ..issued,
        script: Script(
          ..issued.script,
          schedule: fn(subject, timer, reference, after_ms) {
            process.send(started, #(timer, after_ms))
            process.send(subject, script.Elapsed(timer:, reference:))
            fn() { Nil }
          },
        ),
      ),
    )
  }
  let server =
    ask_support.start_driven(
      rule: signalling_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: None,
      scripts:,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  let _accepted = read_record(client)
  // A timer of a minute: the test never waits it out, since the script's
  // scheduler is what the shell started it through.
  ask_support.command(
    client:,
    letter: signalling_rule.timer_command,
    n: 5,
    wait_ms: 60_000,
  )
  assert read_record(client) == Record(signalling_rule.timer_fired, 5)
    as "the timer fired when the script's scheduler sent its message"
  assert open_wait.received(
      from: started,
      what: "the shell's ask for the 60 s timer",
    )
    == #(TimerId(5), 60_000)
    as "the shell asked the script's scheduler for timer 5 and 60 s"
  ask_support.stop(server)
}

// ---- a read in parts, under a script that fixes its size ----

/// The script of the driven clock `time` with `next_read` fixed at `wanted`
/// bytes, which tells `looked` each time the shell asks.
fn reading(
  time time: driven_time.Time,
  wanted wanted: Int,
  looked looked: Subject(Nil),
) -> Scripts {
  fn() {
    let assert Ok(issued) = ask_support.driven_scripts(time)()
    Ok(
      Issued(
        ..issued,
        script: Script(..issued.script, next_read: fn() {
          process.send(looked, Nil)
          Some(wanted)
        }),
      ),
    )
  }
}

/// What the bound of a held read does through the scheduler of `reading_bounded`.
type BoundEvent {
  BoundStarted(
    subject: Subject(Elapsed),
    timer: TimerId,
    reference: Reference,
    after_ms: Int,
  )
  BoundCancelled(reference: Reference)
}

/// Like `reading`, with a scheduler that reports the held read's bound to
/// `bounds` and never fires it: the test fires it, so no clock decides when the
/// shell gives up. Any other timer is the driven clock's.
fn reading_bounded(
  time time: driven_time.Time,
  wanted wanted: Int,
  looked looked: Subject(Nil),
  bounds bounds: Subject(BoundEvent),
) -> Scripts {
  fn() {
    let assert Ok(Issued(ordinal:, script: held)) =
      reading(time:, wanted:, looked:)()
    Ok(Issued(
      ordinal:,
      script: Script(
        ..held,
        schedule: reporting(bounds, otherwise: held.schedule),
      ),
    ))
  }
}

/// The scheduler of `reading_bounded`.
fn reporting(
  bounds: Subject(BoundEvent),
  otherwise otherwise: script.Scheduler,
) -> script.Scheduler {
  fn(subject, timer, reference, after_ms) {
    case timer == script.held_read_timer {
      True -> {
        process.send(
          bounds,
          BoundStarted(subject:, timer:, reference:, after_ms:),
        )
        fn() { process.send(bounds, BoundCancelled(reference:)) }
      }
      False -> otherwise(subject, timer, reference, after_ms)
    }
  }
}

/// The bytes of one command of the signalling rule: its letter, its number
/// and its 16-bit wait (`ask_support.command`).
const command_bytes = 4

@external(erlang, "connection_actor_support_ffi", "bytes_received")
fn bytes_received(pid: Pid) -> Int

type Record {
  Record(letter: Int, number: Int)
}

fn read_record(client: mug.Socket) -> Record {
  let assert Ok(<<letter, number:64>>) =
    socket_read.receive_exactly(
      socket: client,
      byte_size: 9,
      what: "the next record the server wrote",
    )
    as "a record arrived"
  Record(letter:, number:)
}

fn start_signalling(
  scope: registry.Registry(Int),
  scripts: Scripts,
) -> ask_support.Server {
  ask_support.start_driven(
    rule: signalling_rule.rule(),
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder: None,
    scripts:,
    registry: Some(scope),
    locate: fn(address: Address) {
      case address {
        Sessions
        | step.HandOff
        | step.Store
        | step.Maps
        | step.Map(..)
        | step.Unit(..)
        | step.Creature(..)
        | step.CharacterNamed(..)
        | step.ZoneChannel(..)
        | step.RealmChannel(..)
        | step.GuildChannel(..)
        | step.HomeVisitors(..)
        | step.CustomChannel(..)
        | step.WhoIndex
        | step.WhoTable
        | step.Groups
        | step.Guilds
        | step.Channels
        | step.Trades
        | step.Connection(..) -> Error(Nil)
      }
    },
    with: fn(builder) { supervisor.add(builder, registry.supervised(scope)) },
  )
}

/// The id the connection's rule was accepted with.
fn accepted_id(client: mug.Socket) -> Int {
  let Record(letter:, number:) = read_record(client)
  assert letter == signalling_rule.accepted
    as "the first record is the accept's"
  number
}

// Whole server: a message delivered to a real shell between the parts of a recorded read waits in its mailbox until the whole read was taken
pub fn a_message_delivered_between_the_parts_of_a_recorded_read_is_taken_after_the_read_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let scope = registry.new()
  let looked = process.new_subject()
  let server = start_signalling(scope, reading(time:, wanted: 8, looked:))
  let client = ask_support.connect(server)
  let id = accepted_id(client)
  // The read is two commands of four bytes, delivered in two parts: the first
  // part is a whole command, so a shell that took it as an input would run it.
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 1,
    wait_ms: 0,
  )
  let Nil =
    open_wait.received(
      from: looked,
      what: "the shell's ask to the script for the bytes the read holds",
    )
  // The shell now holds the first part. The message goes to its mailbox before
  // the second part is sent, so it is there before the second part can be.
  assert registry.deliver(scope, ConnectionId(id), 9) == Ok(Nil)
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 2,
    wait_ms: 0,
  )
  assert read_record(client) == Record(signalling_rule.pong, 1)
    as "the read's first command runs first"
  assert read_record(client) == Record(signalling_rule.pong, 2)
    as "and its second, in the same input"
  assert read_record(client) == Record(signalling_rule.woken, 9)
    as "the message waited in the mailbox until the whole read was taken"
  ask_support.stop(server)
}

// Whole server: a read that a real socket delivers in parts reaches the rule as one input, and the shell took no input for the first part
pub fn a_recorded_read_the_socket_delivers_in_parts_reaches_the_rule_as_one_input_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  use folder <- recording_support.in_folder
  let looked = process.new_subject()
  let server =
    ask_support.start_driven(
      rule: script_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: Some(recording_support.records(folder)),
      scripts: reading(time:, wanted: 3, looked:),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  assert mug.send(client, <<1>>) == Ok(Nil) as "the first part"
  let Nil =
    open_wait.received(from: looked, what: "the shell to take the first part")
  assert mug.send(client, <<2, 3>>) == Ok(Nil) as "the rest"
  let _read = ask_support.read_bytes(client, 17)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let watched = process.monitor(connection)
  let assert Ok(Nil) = mug.shutdown(client) as "the client closed"
  let _reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after the client closed",
    )
  let assert Ok(Recording(lines:, ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole"
  let inputs =
    list.filter_map(lines, fn(line) {
      case line {
        Took(input:, ..) | wire_recording.TookBy(input:, ..) -> Ok(input)
        Wrote(..) -> Error(Nil)
      }
    })
  assert inputs == [Accepted, Read(<<1, 2, 3>>), PeerClosed]
    as "the three bytes are one input: the shell took no input for the first part"
  ask_support.stop(server)
}

// Whole server: a stop reaches a real shell while it holds part of a read, and it is the next input, the held part never being one
pub fn a_stop_while_the_shell_holds_part_of_a_read_reaches_the_rule_as_stopping_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  use folder <- recording_support.in_folder
  let looked = process.new_subject()
  let server =
    ask_support.start_driven(
      rule: script_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: Some(recording_support.records(folder)),
      scripts: reading(time:, wanted: 3, looked:),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  let _accepted = ask_support.read_bytes(client, 49)
  assert mug.send(client, <<1>>) == Ok(Nil) as "the first part"
  let Nil =
    open_wait.received(from: looked, what: "the shell to take the first part")
  ask_support.stop(server)
  let assert Ok(Recording(lines:, closing: Some(closing), ..)) =
    wire_recording.read(recording_support.wire_text_in(folder))
    as "the recording is whole: the rule stopped in time"
  let inputs =
    list.filter_map(lines, fn(line) {
      case line {
        Took(input:, ..) | wire_recording.TookBy(input:, ..) -> Ok(input)
        Wrote(..) -> Error(Nil)
      }
    })
  assert inputs == [Accepted, wire_recording.Stopping]
    as "the stop is the next input, and the held part never was one"
  assert closing.by == Server
}

// Whole server: a real shell's 5 s bound on a held read counts from its first part however many parts and exits of other processes come
pub fn a_shell_that_waits_for_the_rest_of_a_read_gives_up_when_the_bound_its_first_part_started_fires_however_many_parts_come_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let scope = registry.new()
  let looked = process.new_subject()
  let bounds = process.new_subject()
  let server =
    start_signalling(
      scope,
      reading_bounded(time:, wanted: 100, looked:, bounds:),
    )
  let client = ask_support.connect(server)
  let id = accepted_id(client)
  let assert [shell] = ask_support.connections(server) as "one connection"
  let received_before = bytes_received(shell)
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 1,
    wait_ms: 0,
  )
  let Nil =
    open_wait.received(from: looked, what: "the shell to take the first part")
  let assert BoundStarted(subject:, timer:, reference:, after_ms:) =
    open_wait.received(
      from: bounds,
      what: "the bound the first part started through the script's scheduler",
    )
  assert timer == script.held_read_timer
  assert after_ms == 5000
    as "the shell gives a held read 5 s from its first part"
  assert registry.deliver(scope, ConnectionId(id), 9) == Ok(Nil)
  // The rest of the read never comes whole: three more parts arrive, and
  // between them an exit of another process that the wait must pass over.
  list.each([2, 3, 4], fn(n) {
    process.send_abnormal_exit(shell, atom.create("irrelevant"))
    ask_support.command(
      client:,
      letter: signalling_rule.pong_command,
      n:,
      wait_ms: 0,
    )
  })
  // The wait is shown still going before the bound fires: the socket has
  // received all four parts, none waits in the mailbox and every exit has been
  // passed over, while the message queued before the exits still waits, which
  // holds only while the shell is in its selective receive. The mailbox read
  // is a signal that follows the test's own exits, so each exit is in the
  // mailbox or taken by then.
  event_wait.until(
    "the shell took every part and every exit and still waits",
    fn() {
      bytes_received(shell) == received_before + 4 * command_bytes
      && mailbox_support.tagged(shell, atom.create("tcp")) == 0
      && mailbox_support.tagged(shell, atom.create("EXIT")) == 0
      && mailbox_support.tagged(shell, atom.create("woken")) == 1
    },
  )
  process.send(subject, Elapsed(timer:, reference:))
  assert read_record(client) == Record(signalling_rule.woken, 9)
    as "after the bound the message is taken, and the held parts are not a read"
  assert already_there.look(
      bounds,
      because: "the wait above shows the shell took all four parts, and a bound is started in the handler that takes a part, before the probe's reply",
    )
    == Error(Nil)
    as "no part started another bound: the one the first part started is the only one"
  event_wait.until("the connection is still open", fn() {
    ask_support.connections(server) != []
  })
  ask_support.stop(server)
}

// Whole server: a read that a real shell gets whole in parts starts one bound and cancels it when the read is complete, and a stale firing is dropped
pub fn a_read_that_comes_whole_in_parts_starts_one_bound_and_cancels_it_when_the_read_is_complete_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let scope = registry.new()
  let looked = process.new_subject()
  let bounds = process.new_subject()
  let server =
    start_signalling(scope, reading_bounded(time:, wanted: 8, looked:, bounds:))
  let client = ask_support.connect(server)
  let _id = accepted_id(client)
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 1,
    wait_ms: 0,
  )
  let Nil =
    open_wait.received(from: looked, what: "the shell to take the first part")
  let assert BoundStarted(subject:, timer:, reference: first, ..) =
    open_wait.received(from: bounds, what: "the bound the first part started")
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 2,
    wait_ms: 0,
  )
  assert read_record(client) == Record(signalling_rule.pong, 1)
  assert read_record(client) == Record(signalling_rule.pong, 2)
  assert open_wait.received(
      from: bounds,
      what: "the bound the complete read cancelled",
    )
    == BoundCancelled(reference: first)
    as "the complete read cancelled its bound, and the second part started none"
  let assert [shell] = ask_support.connections(server)
    as "one connection process"
  let _settled = mailbox_support.settled(shell)
  assert already_there.look(
      bounds,
      because: "settled(shell) is answered after the handler that sent the cancel, so every send of that handler is already here",
    )
    == Error(Nil)
  // A firing of the cancelled bound that was already sent is dropped, also
  // while the shell holds the next read: it does not end that read's bound.
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 3,
    wait_ms: 0,
  )
  let assert BoundStarted(reference: second, ..) =
    open_wait.received(
      from: bounds,
      what: "the bound the next read's first part started",
    )
  assert second != first
  process.send(subject, Elapsed(timer:, reference: first))
  ask_support.command(
    client:,
    letter: signalling_rule.pong_command,
    n: 4,
    wait_ms: 0,
  )
  assert read_record(client) == Record(signalling_rule.pong, 3)
  assert read_record(client) == Record(signalling_rule.pong, 4)
  assert open_wait.received(
      from: bounds,
      what: "the bound the stale firing did not end",
    )
    == BoundCancelled(reference: second)
    as "the bound the stale firing did not end was still running, and the complete read cancelled it"
  ask_support.stop(server)
}

// ---- the hooks of the player's shells ----

/// What a link's script and its server were called with, in the order of the calls.
type Hook {
  Dispatched
  Finished
  Delivered(to: Address)
  /// The ordinal the script was issued with.
  Ordinal(Int)
  /// The ordinal the connection's first input, `Accepted`, carried.
  AcceptedWith(Int)
}

/// The scripts of the driven clock, whose `dispatched` and `finished` also tell `hooks`.
fn hooked(time time: driven_time.Time, hooks hooks: Subject(Hook)) -> Scripts {
  fn() {
    use issued <- result.map(ask_support.driven_scripts(time)())
    process.send(hooks, Ordinal(issued.ordinal))
    Issued(
      ..issued,
      script: Script(
        ..issued.script,
        dispatched: fn() {
          process.send(hooks, Dispatched)
          issued.script.dispatched()
        },
        finished: fn() {
          process.send(hooks, Finished)
          issued.script.finished()
        },
      ),
    )
  }
}

/// A connection that watches the units of numbers 3 and 5 (its own player's, in turn), as the
/// host does from the map's answer, whose `hooks` has been read up to the end of its watch steps.
/// Every address is found at the test's own process, which stays up while the test runs, so a
/// watch the rule opens finds a process and does not end; the unit of number 5 died right after
/// it started, so no process takes a tell to it.
fn watching_two_units() -> #(ask_support.Server, mug.Socket, Subject(Hook)) {
  let hooks = process.new_subject()
  let found = process.self()
  let gone = map_support.address(number: 5)
  let server =
    ask_support.start_driven_telling(
      rule: step.Rule(
        ..signalling_rule.rule(),
        step: fn(state, input: step.ConnectionInput(Int, Nil)) {
          case input.event {
            step.OwnEvent(step.Accepted(ordinal:, ..)) ->
              process.send(hooks, AcceptedWith(ordinal))
            _ -> Nil
          }
          signalling_rule.step(state, input)
        },
      ),
      scripts: hooked(time: driven_time.new(), hooks:),
      registry: None,
      locate: fn(_address) { Ok(watch.Watched(pid: found)) },
      deliver: fn(to, _request) {
        process.send(hooks, Delivered(to:))
        case to == step.Unit(address: gone) {
          True -> Error(Nil)
          False -> Ok(Nil)
        }
      },
    )
  let client = ask_support.connect(server)
  let assert Ordinal(ordinal) =
    open_wait.received(from: hooks, what: "the script's ordinal")
    as "the script is issued first"
  assert open_wait.received(from: hooks, what: "the connection's first input")
    == AcceptedWith(ordinal)
    as "a connection takes Accepted first, carrying the ordinal its script was issued with"
  assert open_wait.received(from: hooks, what: "the accept step's end")
    == Finished
    as "the step that took Accepted ended"
  list.each([3, 5], fn(n) {
    ask_support.command(
      client:,
      letter: signalling_rule.watch_unit_command,
      n:,
      wait_ms: 0,
    )
    assert open_wait.received(from: hooks, what: "the watch step's end")
      == Finished
  })
  #(server, client, hooks)
}

// Whole server: a real connection shell counts a tell to its own unit as work in flight and balances it when the delivery finds no process
pub fn the_connection_shell_balances_a_dispatch_to_its_own_unit_when_the_delivery_finds_no_process_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(server, client, hooks) = watching_two_units()
  ask_support.command(
    client:,
    letter: signalling_rule.tell_unit_command,
    n: 3,
    wait_ms: 0,
  )
  assert [
      open_wait.received(from: hooks, what: "the count"),
      open_wait.received(from: hooks, what: "the send"),
      open_wait.received(from: hooks, what: "the step's end"),
    ]
    == [
      Dispatched,
      Delivered(to: step.Unit(address: map_support.address(number: 3))),
      Finished,
    ]
    as "a tell to the unit the connection watches is work in flight between its player's shells: counted before it is sent, and balanced by the unit's own finish"
  ask_support.command(
    client:,
    letter: signalling_rule.tell_unit_command,
    n: 4,
    wait_ms: 0,
  )
  assert [
      open_wait.received(from: hooks, what: "the send"),
      open_wait.received(from: hooks, what: "the step's end"),
    ]
    == [
      Delivered(to: step.Unit(address: map_support.address(number: 4))),
      Finished,
    ]
    as "a tell to a unit it does not watch is a viewer's, taken by another player's shells: it is no work of this player's"
  ask_support.command(
    client:,
    letter: signalling_rule.tell_connection_command,
    n: 4,
    wait_ms: 0,
  )
  assert [
      open_wait.received(from: hooks, what: "the send"),
      open_wait.received(from: hooks, what: "the step's end"),
    ]
    == [Delivered(to: step.Connection(connection: ConnectionId(4))), Finished]
    as "a message to another connection is not counted as work between a player's shells"
  // The unit of number 5 died right after it started and no process takes a tell to it: the
  // dispatch is balanced by the shell, so the replay's count returns to zero.
  ask_support.command(
    client:,
    letter: signalling_rule.tell_unit_command,
    n: 5,
    wait_ms: 0,
  )
  assert [
      open_wait.received(from: hooks, what: "the count"),
      open_wait.received(from: hooks, what: "the send"),
      open_wait.received(from: hooks, what: "the balance"),
      open_wait.received(from: hooks, what: "the step's end"),
    ]
    == [
      Dispatched,
      Delivered(to: step.Unit(address: map_support.address(number: 5))),
      Finished,
      Finished,
    ]
    as "a dispatch whose delivery found no process is balanced by the shell, so the replay's count returns to zero"
  ask_support.stop(server)
}

pub fn the_servers_hooks_do_nothing_on_the_link_test() -> Nil {
  use <- owned_test.run(30_000)
  // Every connection of the server runs on this script (`script.operating_system`), and the
  // link calls both hooks at each step: they return at once and change nothing, so the
  // connections of every whole-server test above are the proof that the link goes on.
  let assert Ok(issued) = script.operating_system() as "the server's script"
  assert issued.script.dispatched() == Nil
  assert issued.script.finished() == Nil
  let assert Ok(player) = script.operating_system_player(issued.ordinal)
    as "the server's script of another shell of the player"
  assert player.dispatched() == Nil
  assert player.finished() == Nil
}
