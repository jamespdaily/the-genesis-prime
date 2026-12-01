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
import gleam/string
import mug
import root/ask_support
import support/driven_time
import support/frame_peer
import tools/open_wait
import tools/owned_test

/// A server process of the driven clock: each message makes it read the clock,
/// as a connection does for an input, and answer on the subject it came with.
fn start_participant(service_time: ServiceTime) -> Subject(Subject(Nil)) {
  let assert Ok(started) =
    actor.new(Nil)
    |> actor.on_message(fn(state, reply: Subject(Nil)) {
      let _read = service_time.clock(Woken)
      process.send(reply, Nil)
      actor.continue(state)
    })
    |> actor.start
    as "the participant started"
  started.data
}

fn read_by(participant: Subject(Subject(Nil))) -> Nil {
  let reply = process.new_subject()
  process.send(participant, reply)
  open_wait.received(from: reply, what: "the participant's read of the clock")
}

type Step {
  /// The server takes an input: a participant reads the clock.
  Input
  /// The read looks at its socket and finds nothing.
  EmptyLook
}

const waiting_for = "a frame the server never writes"

/// How a test body ended: `None` when it passed, else the text it failed with. The body
/// runs under its own owner in a process of its own, so its failure does not fail the
/// test that asks.
fn failure_of(body: fn() -> Nil) -> Option(String) {
  let reason =
    ask_support.ended_running(fn() {
      owned_test.run_warning_to(
        warn: fn(_text) { Nil },
        progress_file: None,
        timeout_ms: 30_000,
        body:,
      )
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
          EmptyLook -> open_wait.looked_and_found_nothing()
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
