//// A wait in a test has no verdict of its own: a read that looks at its socket
//// and finds nothing goes on looking, however long the server takes, and only
//// the test's deadline warns (`open_wait`, `owned_test`). Each case is a read
//// whose server answers after three empty looks (`socket_read.look_ms`), by
//// a gate the test opens when it has seen the third empty look; the test passes.

import bots/login_client
import bots/socket_read
import genesis_prime/platform/recording/wire_recording.{Woken}
import genesis_prime/platform/service/shell.{type ServiceTime}
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import root/ask_support
import support/driven_time
import support/frame_peer
import tools/open_wait
import tools/owned_test

const waiting_for = "a frame the server never writes yet"

/// The empty looks of the read that the gate waits for.
const looks_before_the_gate = 3

/// Opens `gate` after `looks` empty looks have been told on the returned
/// subject, however long they take.
fn open_after_looks(gate: Subject(Nil), looks: Int) -> Subject(Nil) {
  let started = process.new_subject()
  let _counter =
    process.spawn_unlinked(fn() {
      let told = process.new_subject()
      process.send(started, told)
      list.each(list.repeat(Nil, looks), fn(_) { process.receive_forever(told) })
      process.send(gate, Nil)
    })
  open_wait.received(from: started, what: "the look counter")
}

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

/// A server process of the driven clock: each message makes it read the clock,
/// as a connection does for an input, and hand `then` the reply subject.
fn start_participant(
  service_time: ServiceTime,
  then: fn(Subject(Subject(Nil))) -> Nil,
) -> Subject(Subject(Subject(Nil))) {
  let assert Ok(started) =
    actor.new(Nil)
    |> actor.on_message(fn(state, reply: Subject(Subject(Nil))) {
      let _read = service_time.clock(Woken)
      then(reply)
      actor.continue(state)
    })
    |> actor.start
    as "the participant started"
  started.data
}

/// Takes one input at `participant` and returns the gate its work waits on.
fn input_at(participant: Subject(Subject(Subject(Nil)))) -> Subject(Nil) {
  let reply = process.new_subject()
  process.send(participant, reply)
  open_wait.received(from: reply, what: "the participant's gate")
}

/// Runs a test body that reads the client's socket with no limit while the
/// server's work, made by `prepare`, answers only when the gate it returns
/// opens, three looks later. `None` when the test passed.
fn read_answered_after_looks(
  prepare: fn(ServiceTime, frame_peer.Connection) -> Subject(Nil),
) -> Option(String) {
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let peer = frame_peer.accept(listener)
  failure_of(fn() {
    let time = driven_time.new()
    let gate = prepare(driven_time.service_time(time), peer)
    let told = open_after_looks(gate, looks_before_the_gate)
    let assert Ok(_) =
      open_wait.named(waiting_for, fn() {
        socket_read.looking_told(client, on_empty: fn() {
          process.send(told, Nil)
        })
      })
      as "the server wrote after the gate opened"
    Nil
  })
}

pub fn a_wait_goes_on_when_no_input_was_taken_since_the_last_empty_look_test() -> Nil {
  use <- owned_test.run(30_000)
  // One input, then empty looks with none between, then another input and the answer.
  assert read_answered_after_looks(fn(service_time, peer) {
      let participant =
        start_participant(service_time, fn(reply) {
          process.send(reply, process.new_subject())
        })
      let _first = input_at(participant)
      let replies = process.new_subject()
      let _server =
        process.spawn_unlinked(fn() {
          let gate = process.new_subject()
          process.send(replies, gate)
          process.receive_forever(gate)
          let _second = input_at(participant)
          frame_peer.write(peer, <<1>>)
        })
      open_wait.received(from: replies, what: "the server's gate")
    })
    == None
}

pub fn a_participant_busy_in_one_input_for_more_than_two_looks_does_not_fail_the_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  // The participant's handler is blocked on a gate, so it takes no input.
  assert read_answered_after_looks(fn(service_time, peer) {
      let participant =
        start_participant(service_time, fn(reply) {
          let gate = process.new_subject()
          process.send(reply, gate)
          process.receive_forever(gate)
          frame_peer.write(peer, <<1>>)
        })
      input_at(participant)
    })
    == None
}

pub fn a_work_in_a_process_that_is_no_participant_does_not_fail_the_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  // The participant hands the work to an unlinked worker and is idle again.
  assert read_answered_after_looks(fn(service_time, peer) {
      let participant =
        start_participant(service_time, fn(reply) {
          let _worker =
            process.spawn_unlinked(fn() {
              let gate = process.new_subject()
              process.send(reply, gate)
              process.receive_forever(gate)
              frame_peer.write(peer, <<1>>)
            })
          Nil
        })
      input_at(participant)
    })
    == None
}
