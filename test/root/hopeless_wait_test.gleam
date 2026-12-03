//// A wait that can no longer end fails its test at once with the warning's text
//// (`open_wait`, `owned_test`). Expected values are the rule of the detector: a read
//// that looked at its socket and found nothing is judged by the driven clock of its
//// test, which counts the clock reads of the server's participants; a read in
//// a test whose server took no input since the previous empty look, after one
//// has taken at least one, cannot end, and the test's owner fails the test with
//// the `check WARNING` text naming the test and the wait.

import bots/login_client
import bots/socket_read
import genesis_prime/platform/recording/wire_recording.{Woken}
import genesis_prime/platform/service/shell.{type ServiceTime}
import gleam/bit_array
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/result
import gleam/string
import mug
import root/ask_support
import support/driven_time
import support/frame_peer
import tools/open_wait
import tools/owned_test

/// What a participant is sent: an input that is taken at once, or one whose handler
/// blocks after its first read until its gate opens, as a save to the database does,
/// and reads the clock again when it ends, as a connection does when an answer returns.
type Work {
  Quick(reply: Subject(Nil))
  Slow(reply: Subject(Subject(Nil)))
  /// Reads the clock, waits for its gate, then writes two bursts to the peer in
  /// two synchronous sends, as a connection writes its frames: a send returns
  /// once the system has queued it, so the second blocks until the test reads.
  Burst(reply: Subject(Subject(Nil)), peer: frame_peer.Connection)
  Stop
}

/// A server process of the driven clock: each message makes it read the clock,
/// as a connection does for an input, and answer on the subject it came with.
fn start_participant(service_time: ServiceTime) -> Subject(Work) {
  let assert Ok(started) =
    actor.new(Nil)
    |> actor.on_message(fn(state, work: Work) {
      case work {
        Quick(reply:) -> {
          let _read = service_time.clock(Woken)
          process.send(reply, Nil)
          actor.continue(state)
        }
        Slow(reply:) -> {
          let _read = service_time.clock(Woken)
          let gate = process.new_subject()
          process.send(reply, gate)
          process.receive_forever(gate)
          let _read = service_time.clock(Woken)
          actor.continue(state)
        }
        Burst(reply:, peer:) -> {
          let _read = service_time.clock(Woken)
          let gate = process.new_subject()
          process.send(reply, gate)
          process.receive_forever(gate)
          frame_peer.write(peer, <<0:size(burst_bytes)-unit(8)>>)
          frame_peer.write(peer, <<0:size(burst_bytes)-unit(8)>>)
          actor.continue(state)
        }
        Stop -> actor.stop()
      }
    })
    |> actor.start
    as "the participant started"
  started.data
}

fn read_by(participant: Subject(Work)) -> Nil {
  let reply = process.new_subject()
  process.send(participant, Quick(reply))
  open_wait.received(from: reply, what: "the participant's read of the clock")
}

/// The participant takes an input and stays busy in its handler. The gate opens when
/// the judgement of the second empty look starts to wait for quiet, so the look has
/// work in progress to wait for and no real time passes.
fn busy_until_the_judgement_waits(
  participant: Subject(Work),
  time: driven_time.Time,
) -> Nil {
  let reply = process.new_subject()
  process.send(participant, Slow(reply:))
  let gate =
    open_wait.received(from: reply, what: "the participant's first read")
  open_wait.judging(
    taken_inputs: fn() { driven_time.taken_inputs(time) },
    until_quiet: fn() {
      process.send(gate, Nil)
      driven_time.wait_until_quiet(time)
    },
  )
}

/// The participant ends, and the test waits for its end.
fn ended(participant: Subject(Work)) -> Nil {
  let monitor =
    process.monitor(
      process.subject_owner(participant) |> result.unwrap(process.self()),
    )
  process.send(participant, Stop)
  let _down =
    process.selector_receive_forever(
      process.new_selector()
      |> process.select_specific_monitor(monitor, fn(down) { down }),
    )
  Nil
}

type Step {
  /// The server takes an input: a participant reads the clock.
  Input
  /// The read looks at its socket and finds nothing.
  EmptyLook
  /// The server takes an input whose handler stays busy for a while.
  Busy
  /// The participant ends.
  End
}

/// An empty look, and the verdict of the wait for quiet it started: no socket is read
/// meanwhile, so the rows need no look after it.
fn looked_and_judged() -> Nil {
  open_wait.looked_and_found_nothing()
  open_wait.await_judgement()
}

const waiting_for = "a frame the server never writes"

/// How a test body ended: `None` when it passed, else the text it failed with. The body
/// runs under its own owner in a process of its own, so its failure does not fail the
/// test that asks.
fn failure_of(body: fn() -> Nil) -> Option(String) {
  failure_with(warn: fn(_text) { Nil }, timeout_ms: 30_000, body:)
}

/// `failure_of` with the warning given: a body that stalls passes its deadline, and
/// a `warn` that panics fails it then, in place of the run waiting on with no limit.
fn failure_with(
  warn warn: fn(String) -> Nil,
  timeout_ms timeout_ms: Int,
  body body: fn() -> Nil,
) -> Option(String) {
  let reason =
    ask_support.ended_running(fn() {
      owned_test.run_warning_to(warn:, progress_file: None, timeout_ms:, body:)
    })
  case reason {
    process.Normal -> None
    process.Killed | process.Abnormal(..) ->
      Some(ask_support.panic_message(ask_support.raised(reason)))
  }
}

/// How a test body that did the steps in a wait named `waiting_for`, on a driven clock
/// with one participant, ended.
fn failure_after(steps: List(Step)) -> Option(String) {
  failure_of(fn() {
    let time = driven_time.new()
    let participant = start_participant(driven_time.service_time(time))
    open_wait.named(waiting_for, fn() {
      list.each(steps, fn(step) {
        case step {
          Input -> read_by(participant)
          Busy -> busy_until_the_judgement_waits(participant, time)
          End -> ended(participant)
          EmptyLook -> looked_and_judged()
        }
      })
    })
  })
}

pub fn a_wait_cannot_end_when_no_input_was_taken_since_the_last_empty_look_after_one_was_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each row: the steps, whether the test fails, and why.
  let cases = [
    #([Input, EmptyLook], False, "the first empty look has no look to compare"),
    #(
      [Input, EmptyLook, EmptyLook],
      True,
      "no input between two empty looks: nothing can write",
    ),
    #(
      [Input, EmptyLook, EmptyLook, EmptyLook, EmptyLook],
      True,
      "the test fails at the second look, whatever looks follow",
    ),
    #(
      [Input, EmptyLook, Input, EmptyLook],
      False,
      "an input between the looks: the server is still at work",
    ),
    #(
      [Input, EmptyLook, Input, EmptyLook, EmptyLook],
      True,
      "the second look after the last input finds the server quiet",
    ),
    #(
      [Busy, EmptyLook, EmptyLook],
      False,
      "an input still being worked on is not an idle server",
    ),
    #(
      [Input, EmptyLook, End, EmptyLook],
      False,
      "a participant that ended is a change",
    ),
    #(
      [EmptyLook, EmptyLook, EmptyLook],
      False,
      "no participant has taken an input yet: the server may not have begun",
    ),
  ]
  list.each(cases, fn(case_) {
    let #(steps, fails, reason) = case_
    let failure = failure_after(steps)
    assert option.is_some(failure) == fails as reason
    case failure {
      Some(text) -> {
        assert string.contains(text, waiting_for)
          as "the failure names the wait"
        Nil
      }
      None -> Nil
    }
  })
}

pub fn a_participant_busy_in_one_input_for_more_than_two_looks_does_not_make_the_wait_hopeless_test() -> Nil {
  use <- owned_test.run(30_000)
  assert failure_after([Busy, EmptyLook, EmptyLook]) == None
}

pub fn a_participant_that_ended_during_the_looks_counts_as_a_change_test() -> Nil {
  use <- owned_test.run(30_000)
  assert failure_after([Input, EmptyLook, End, EmptyLook]) == None
}

pub fn the_hopeless_judgement_never_stops_the_server_test() -> Nil {
  use <- owned_test.run(30_000)
  // The second look enters the judgement's wait for quiet (the busy participant's
  // gate opens inside it), which ends with no hopeless verdict: a participant
  // still takes an input, so the wait did not leave it suspended.
  assert failure_after([Busy, EmptyLook, EmptyLook, Input]) == None
}

pub fn the_hopeless_warning_names_the_test_and_the_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  assert owned_test.hopeless_warning(
      test_name: "module:function",
      what: "a frame",
    )
    == "check WARNING: test module:function is in a wait that can no longer end, since the server took no input since the last look and the clock does not move: a frame"
}

pub fn a_wait_in_a_test_with_no_driven_clock_is_never_judged_test() -> Nil {
  use <- owned_test.run(30_000)
  assert failure_of(fn() {
      open_wait.named(waiting_for, fn() {
        list.repeat(Nil, 4)
        |> list.each(fn(_) { open_wait.looked_and_found_nothing() })
      })
    })
    == None
}

pub fn a_wait_that_can_no_longer_end_fails_the_test_at_once_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let _peer = frame_peer.accept(listener)
  // The peer never writes: a read that waited on would never end, so the run ends
  // only because the owner fails the test at the second empty look.
  let failure =
    failure_of(fn() {
      let time = driven_time.new()
      let participant = start_participant(driven_time.service_time(time))
      read_by(participant)
      let assert Ok(_) =
        socket_read.receive(
          socket: client,
          limit: socket_read.Open,
          what: waiting_for,
        )
        as "the peer never writes, so the read does not end with bytes"
      Nil
    })
  assert failure
    == Some(
      "the test body crashed: "
      <> owned_test.hopeless_warning(
        test_name: "root@hopeless_wait_test:a_wait_that_can_no_longer_end_fails_the_test_at_once_test",
        what: waiting_for,
      ),
    )
}

/// More bytes than the loopback socket's buffers hold, so the peer's send
/// blocks until the test reads.
const burst_bytes = 4_000_000

fn read_all(client: mug.Socket, left: Int) -> Nil {
  case left {
    0 -> Nil
    _ -> {
      let assert Ok(bytes) = socket_read.looking(client)
        as "the burst's bytes came"
      read_all(client, left - bit_array.byte_size(bytes))
    }
  }
}

pub fn a_wait_whose_server_sends_a_large_burst_after_an_empty_look_still_passes_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let peer = frame_peer.accept(listener)
  assert failure_of(fn() {
      let time = driven_time.new()
      let participant = start_participant(driven_time.service_time(time))
      read_by(participant)
      open_wait.named(waiting_for, fn() {
        // The look found nothing; the server then starts a burst whose send
        // cannot finish until the test reads. The judge only reads a count, so
        // it holds back neither the test's read nor the server's send.
        open_wait.looked_and_found_nothing()
        let _writer =
          process.spawn(fn() {
            frame_peer.write(peer, <<0:size(burst_bytes)-unit(8)>>)
          })
        read_all(client, burst_bytes)
      })
    })
    == None
    as "the read took the whole burst and the test passed"
}

pub fn a_wait_whose_participant_is_inside_a_large_send_when_the_judgement_waits_still_passes_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let peer = frame_peer.accept(listener)
  // A stalled body passes its deadline, which fails it here: a body that ends
  // takes about two looks.
  assert failure_with(
      warn: fn(text) { panic as text },
      timeout_ms: 20_000,
      body: fn() {
        let time = driven_time.new()
        let participant = start_participant(driven_time.service_time(time))
        let reply = process.new_subject()
        process.send(participant, Burst(reply:, peer:))
        let gate =
          open_wait.received(from: reply, what: "the participant's first read")
        // The second empty look waits for quiet; the gate opens inside that wait,
        // so the participant is in its second send, which ends only when the test reads,
        // while the wait for quiet waits for the participant's answer.
        open_wait.judging(
          taken_inputs: fn() { driven_time.taken_inputs(time) },
          until_quiet: fn() {
            process.send(gate, Nil)
            driven_time.wait_until_quiet(time)
          },
        )
        open_wait.named(waiting_for, fn() { read_all(client, 2 * burst_bytes) })
      },
    )
    == None
    as "the read took the whole burst while the judgement waited for quiet"
}
