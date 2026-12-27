//// The replay's table (dev/tools/wire_replay/table): what the shells and
//// the client share, answered one command at a time. Expected values come from
//// these places.
//// - The table's contract in the doc comments of
////   `tools/wire_replay/table` and `tools/wire_replay`: a timer
////   start is delivered once, to the client wait that asks for it, whichever
////   of the two reaches the table first; a replay whose table ends fails as a
////   replay failure and never as the crash of a call.
//// - Erlang orders signals per sender, so a test that sends the table two
////   commands from one process knows the table takes them in that order.

import genesis_prime/platform/recording/wire_recording.{
  Accepted, Client, PeerClosed, Read, TimerFired, WatchEnded, Woken,
}
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type Now}
import gleam/dict
import gleam/erlang/atom
import gleam/erlang/process.{type Subject}
import gleam/erlang/reference
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import root/ask_support
import simplifile
import support/already_there
import support/event_wait
import support/recording_support
import support/replay_rule
import tools/open_wait
import tools/owned_test
import tools/wire_replay
import tools/wire_replay/table as replay_table
import tools/wire_replay_support as support

/// How long a wait that must end with nothing lasts, in milliseconds: the table
/// answers at once, so a start that was kept would have come long before.
const quiet_ms = 500

/// A session of one connection that is accepted and closes.
fn write_session(folder: String) -> Nil {
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), PeerClosed),
    support.Closed(0, Client),
  ])
}

pub fn a_timer_start_a_waiting_client_took_is_not_kept_for_the_next_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  write_session(folder)
  let replay = support.start_replay(support.load(folder))
  let table = process.named_subject(replay.table.name)
  // A wait with no time left still holds its place in the table, so the next
  // start of timer 1 is delivered to it, as a start is to a wait that is there
  // when it comes.
  assert replay_table.await_timer(
      table:,
      connection: support.rule_recording_file(),
      timer: 1,
      within_ms: 0,
    )
    == Error(replay_table.NotInTime)
    as "nothing has started timer 1"
  replay_table.timer_started(
    table:,
    connection: support.rule_recording_file(),
    timer: 1,
    started: replay_table.Started(
      subject: process.new_subject(),
      reference: reference.new(),
    ),
  )
  assert replay_table.await_timer(
      table:,
      connection: support.rule_recording_file(),
      timer: 1,
      within_ms: quiet_ms,
    )
    == Error(replay_table.NotInTime)
    as "the start went to the wait that was there, so the rule's next start of the timer is the next one a wait gets"
  let _lines = wire_replay.finish(replay)
  Nil
}

// Whole server: a replay whose table process ends fails as a replay failure, which only a replay through a real listener shows
pub fn a_replay_whose_table_process_ends_fails_as_a_replay_failure_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  write_session(folder)
  let #(result, _logged) =
    support.run_scripted(
      folder:,
      rule: replay_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { builder },
      actions: wire_replay.plan,
      scripts: fn(replay) { replay.scripts },
      after_start: fn(_server, replay) {
        // The table's supervisor starts another, which knows no connection.
        let assert Ok(pid) = process.named(replay.table.name)
          as "the table is running"
        process.kill(pid)
      },
    )
  assert result == Error(wire_replay.TableLost)
    as "the client's next call to the table found it gone, and the replay says so"
}

// ---- a player of several shells ----

/// A session of one connection holding `steps`, replayed against no listener:
/// the connection's own script handed out, and the replay.
fn handed_out(
  folder folder: String,
  steps steps: List(support.Step),
) -> #(wire_replay.Replay, script.Script) {
  support.write(folder:, connections: support.one_connection(), steps:)
  let replay = support.start_replay(support.load(folder))
  let assert Ok(issued) = replay.scripts() as "the connection's script"
  #(replay, issued.script)
}

fn table_of(replay: wire_replay.Replay) -> Subject(replay_table.Command) {
  process.named_subject(replay.table.name)
}

/// What the table answers a shell's take of an input.
fn took(
  replay replay: wire_replay.Replay,
  shell shell: Int,
  input input: wire_recording.Input,
) -> Result(Now, replay_table.Mismatch) {
  replay_table.take(
    table: table_of(replay),
    connection: support.rule_recording_file(),
    shell:,
    taking: input,
    within_ms: ask_support.beyond_the_test_ms,
  )
}

fn answer() -> wire_recording.Input {
  wire_recording.Answered(outcome: wire_recording.Answer)
}

pub fn a_stamped_take_gets_the_senders_time_and_touches_no_recorded_line_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(<<1, 2, 3, 4, 5, 6, 7, 8>>)),
      // A write, so the second shell's messages are not held for the next read.
      support.Out(0, <<9>>),
      support.In(0, support.now_at(3), Woken),
      support.In(0, support.now_at(4), Read(<<9, 9>>)),
      support.In(0, support.now_at(5), PeerClosed),
      support.Closed(0, Client),
    ])
  let assert Ok(second) = replay.players(1) as "a second shell"
  let assert Ok(progress) =
    dict.get(replay.progress, support.rule_recording_file())
    as "the connection's progress"
  // A stamped take of a message the link sent: the time is the stamp's, which
  // no recorded line holds, and what the link has taken and has still to take
  // are as they were.
  let stamped = fn(stamp: Now, taken: Int, next_read: option.Option(Int)) {
    second.dispatched()
    assert second.caused(stamp) == stamp
      as "the stamped take gives the sender's time"
    assert wire_replay.taken(progress) == taken
      as "no recorded input is counted for it"
    assert link.next_read() == next_read
      as "the next recorded read is the one it was"
  }
  assert link.clock(Accepted) == support.now_at(1)
  stamped(support.now_at(100), 1, Some(8))
  assert link.clock(Read(<<1, 2, 3, 4, 5, 6, 7, 8>>)) == support.now_at(2)
  stamped(support.now_at(101), 2, Some(2))
  assert link.clock(Woken) == support.now_at(3)
    as "the recorded message of line 3 was not consumed by the stamped take before it"
  assert link.clock(Read(<<9, 9>>)) == support.now_at(4)
  stamped(support.now_at(102), 4, None)
  assert link.clock(PeerClosed) == support.now_at(5)
  stamped(support.now_at(103), 5, None)
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn an_unstamped_input_of_a_recorded_kind_is_matched_in_order_from_any_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, _link) =
    handed_out(folder: folder <> "/order", steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), answer()),
      support.In(0, support.now_at(3), answer()),
      support.In(0, support.now_at(4), TimerFired(5)),
      support.In(0, support.now_at(5), PeerClosed),
      support.Closed(0, Client),
    ])
  assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
  assert took(replay:, shell: 1, input: answer()) == Ok(support.now_at(2))
    as "the answer a second shell took is the next recorded one"
  assert replay_table.taken(
      table: table_of(replay),
      connection: support.rule_recording_file(),
      within_ms: ask_support.beyond_the_test_ms,
    )
    == Ok(2)
    as "the second shell's take is counted"
  assert took(replay:, shell: 0, input: answer()) == Ok(support.now_at(3))
  assert took(replay:, shell: 1, input: PeerClosed)
    == Error(replay_table.OutOfOrder(
      line: 4,
      expected: TimerFired(5),
      taken: PeerClosed,
    ))
    as "a kind other than the recorded next fails, whichever shell took it, and no later line is taken in its place"
  let _lines = wire_replay.finish(replay)
  let #(replay, _link) =
    handed_out(folder: folder <> "/last", steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ])
  assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
  assert took(replay:, shell: 1, input: PeerClosed) == Ok(support.now_at(2))
  assert took(replay:, shell: 1, input: answer())
    == Error(replay_table.Unrecorded(line: 3))
    as "a kind after the last recorded line fails as an unrecorded input, before the closing line"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_second_shells_watch_end_after_the_last_recorded_input_takes_the_time_of_that_input_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The connection's end ends the watch its unit's shell holds on it, after
  // the recording's last input: no line holds that input, and the time the
  // connection had is the last it recorded. The connection's own shell has no
  // such input.
  let #(replay, _link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ])
  assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
  assert took(replay:, shell: 0, input: PeerClosed) == Ok(support.now_at(2))
  assert took(replay:, shell: 1, input: wire_recording.WatchEnded)
    == Ok(support.now_at(2))
    as "the second shell's watch end has the time of the connection's last input"
  assert took(replay:, shell: 0, input: wire_recording.WatchEnded)
    == Error(replay_table.Unrecorded(line: 3))
    as "the connection's own shell has no input after its last"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_payload_less_recorded_input_taken_by_a_second_shell_fails_as_ambiguous_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The recording holds no value for a delivered message or the end of a
  // watch, so the line cannot say which shell took it: the first shell to take
  // the kind owns it, and a take by another fails.
  let rows = [
    #(Woken, 1, 0, Error(replay_table.Ambiguous(line: 3, taken: Woken))),
    #(Woken, 0, 1, Error(replay_table.Ambiguous(line: 3, taken: Woken))),
    #(Woken, 0, 0, Ok(support.now_at(3))),
    #(Woken, 1, 1, Ok(support.now_at(3))),
    #(
      WatchEnded,
      1,
      0,
      Error(replay_table.Ambiguous(line: 3, taken: WatchEnded)),
    ),
    #(
      WatchEnded,
      0,
      1,
      Error(replay_table.Ambiguous(line: 3, taken: WatchEnded)),
    ),
    #(WatchEnded, 0, 0, Ok(support.now_at(3))),
  ]
  list.each(
    list.index_map(rows, fn(row, index) { #(index, row) }),
    fn(numbered) {
      let #(index, #(kind, first, second, expected)) = numbered
      let #(replay, _link) =
        handed_out(folder: folder <> "/" <> int.to_string(index), steps: [
          support.In(0, support.now_at(1), Accepted),
          support.In(0, support.now_at(2), kind),
          support.In(0, support.now_at(3), kind),
          support.Closed(0, Client),
        ])
      assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
      assert took(replay:, shell: first, input: kind) == Ok(support.now_at(2))
      assert took(replay:, shell: second, input: kind) == expected
        as { "row " <> int.to_string(index) }
      let _lines = wire_replay.finish(replay)
      Nil
    },
  )
  // A read, an answer and a timer carry values, so either shell may take them.
  let #(replay, _link) =
    handed_out(folder: folder <> "/values", steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(<<1, 2>>)),
      support.In(0, support.now_at(3), answer()),
      support.In(0, support.now_at(4), TimerFired(7)),
      support.Closed(0, Client),
    ])
  assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
  assert took(replay:, shell: 1, input: Read(<<1, 2>>)) == Ok(support.now_at(2))
  assert took(replay:, shell: 0, input: answer()) == Ok(support.now_at(3))
  assert took(replay:, shell: 1, input: TimerFired(7)) == Ok(support.now_at(4))
  let _lines = wire_replay.finish(replay)
  Nil
}

/// A started timer, as a shell's scheduler tells the table.
fn started() -> replay_table.Started {
  replay_table.Started(
    subject: process.new_subject(),
    reference: reference.new(),
  )
}

/// A replay whose connection's own shell has taken its accept, so the table
/// holds a running connection, and what the table answers is about its timers.
fn running(folder: String) -> wire_replay.Replay {
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.Closed(0, Client),
    ])
  assert link.clock(Accepted) == support.now_at(1)
  replay
}

fn start_by(
  replay replay: wire_replay.Replay,
  shell shell: Int,
  timer timer: replay_table.Started,
) -> Nil {
  replay_table.timer_started_by(
    table: table_of(replay),
    connection: support.rule_recording_file(),
    shell:,
    timer: 5,
    started: timer,
  )
}

fn cancel_by(
  replay replay: wire_replay.Replay,
  shell shell: Int,
  timer timer: replay_table.Started,
) -> Nil {
  replay_table.timer_cancelled_by(
    table: table_of(replay),
    connection: support.rule_recording_file(),
    shell:,
    timer: 5,
    reference: timer.reference,
  )
}

/// The start of timer 5 the client's wait gets, as its reference.
fn awaited(replay: wire_replay.Replay) -> Result(reference.Reference, Nil) {
  case
    replay_table.await_timer(
      table: table_of(replay),
      connection: support.rule_recording_file(),
      timer: 5,
      within_ms: ask_support.beyond_the_test_ms,
    )
  {
    Ok(replay_table.Started(reference:, ..)) -> Ok(reference)
    Error(replay_table.NotInTime) | Error(replay_table.TableEnded) -> Error(Nil)
  }
}

pub fn timers_of_two_shells_are_kept_apart_by_the_shell_that_started_them_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let first_start = started()
  let second_start = started()
  // Both start timer 5 and the line fires it: which shell's it is is not said.
  let replay = running(folder <> "/shared")
  start_by(replay:, shell: 0, timer: first_start)
  start_by(replay:, shell: 1, timer: second_start)
  assert awaited(replay) == Error(Nil)
    as "two shells started timer 5, so the wait ends with no start"
  assert replay_table.failure_of(
      table: table_of(replay),
      connection: support.rule_recording_file(),
      within_ms: ask_support.beyond_the_test_ms,
    )
    == Ok(Some(replay_table.TimerShared(timer: 5)))
    as "and the connection holds the failure that names the timer"
  let _lines = wire_replay.finish(replay)
  // Both start it and the second shell cancels its own: the first's is left,
  // which the second's start would have overwritten under a key of the timer
  // alone.
  let replay = running(folder <> "/second_cancels")
  start_by(replay:, shell: 0, timer: first_start)
  start_by(replay:, shell: 1, timer: second_start)
  cancel_by(replay:, shell: 1, timer: second_start)
  assert awaited(replay) == Ok(first_start.reference)
    as "the first shell's start fires"
  let _lines = wire_replay.finish(replay)
  // Both start it and the first cancels its own: the second's is left.
  let replay = running(folder <> "/first_cancels")
  start_by(replay:, shell: 0, timer: first_start)
  start_by(replay:, shell: 1, timer: second_start)
  cancel_by(replay:, shell: 0, timer: first_start)
  assert awaited(replay) == Ok(second_start.reference)
    as "the second shell's start fires"
  let _lines = wire_replay.finish(replay)
  // One starts, it fires, the other starts it again and it fires: a reuse of
  // the number after a firing is no collision.
  let replay = running(folder <> "/reuse")
  start_by(replay:, shell: 0, timer: first_start)
  assert awaited(replay) == Ok(first_start.reference)
  start_by(replay:, shell: 1, timer: second_start)
  assert awaited(replay) == Ok(second_start.reference)
  let _lines = wire_replay.finish(replay)
  // A wait with no time left holds its place: the start that comes goes to it
  // and is not kept, so the next wait gets the start that follows from the
  // other shell.
  let replay = running(folder <> "/waiting")
  assert replay_table.await_timer(
      table: table_of(replay),
      connection: support.rule_recording_file(),
      timer: 5,
      within_ms: 0,
    )
    == Error(replay_table.NotInTime)
    as "nothing has started timer 5"
  start_by(replay:, shell: 1, timer: second_start)
  start_by(replay:, shell: 0, timer: first_start)
  assert awaited(replay) == Ok(first_start.reference)
    as "the start the first wait took is gone, and the next wait gets the shell 0's"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn the_connections_end_is_awaited_on_its_first_shell_and_every_shells_logs_are_its_own_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), answer()),
      support.Closed(0, Client),
    ])
  assert link.clock(Accepted) == support.now_at(1)
  let assert Ok(second) = replay.players(1) as "a second shell"
  let done = process.new_subject()
  let stand_in =
    process.spawn(fn() {
      // The second shell takes an input of its own, which is no stamped take.
      assert second.clock(answer()) == support.now_at(2)
      runtime.log(step.LogWarning, "the stand-in's warning", step.no_one)
      process.send(done, process.self())
    })
  assert open_wait.received(from: done, what: "the stand-in's warning")
    == stand_in
  let table = table_of(replay)
  assert replay_table.shell_of(
      table:,
      connection: support.rule_recording_file(),
      within_ms: ask_support.beyond_the_test_ms,
    )
    == Ok(Some(process.self()))
    as "the connection's shell stays the one that took its accept, though the stand-in took after it"
  assert replay_table.shells_of(
      table:,
      connection: support.rule_recording_file(),
      within_ms: ask_support.beyond_the_test_ms,
    )
    == Ok([process.self(), stand_in])
    as "both processes are shells of the connection, the first first"
  assert list.contains(
    wire_replay.finish(replay),
    wire_replay.Logged(
      connection: support.rule_recording_file(),
      level: "warning",
      text: "the stand-in's warning",
    ),
  )
    as "the stand-in's warning is a log line of the connection"
}

@external(erlang, "erlang", "process_info")
fn process_info(pid: process.Pid, item: atom.Atom) -> #(atom.Atom, atom.Atom)

/// A client's wait for the work in flight to end, in a process of its own,
/// and where its answer arrives; it gives up after `give_up_wait_ms`, so a wait
/// the table never answers shows as `NotInTime`. It returns once the wait is in the table: the
/// process sent its call before it blocked, and a send to a process of this node
/// is in the receiver's queue when it returns.
fn waiting_for_quiet(
  replay: wire_replay.Replay,
) -> Subject(
  Result(Result(Nil, replay_table.Mismatch), replay_table.Unanswered),
) {
  let answers = process.new_subject()
  let waiter =
    process.spawn_unlinked(fn() {
      process.send(
        answers,
        replay_table.await_quiet(
          table: table_of(replay),
          connection: support.rule_recording_file(),
          within_ms: support.give_up_wait_ms,
        ),
      )
    })
  event_wait.until("the client's wait is in the table", fn() {
    let #(_item, status) = process_info(waiter, atom.create("status"))
    atom.to_string(status) == "waiting"
  })
  answers
}

pub fn a_shells_mismatch_answers_the_clients_waits_for_work_in_flight_with_it_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(<<1, 2>>)),
      support.In(0, support.now_at(3), PeerClosed),
      support.Closed(0, Client),
    ])
  let assert Ok(second) = replay.players(1) as "a second shell"
  assert link.clock(Accepted) == support.now_at(1)
  second.dispatched()
  let waiting = waiting_for_quiet(replay)
  let mismatch =
    replay_table.OutOfOrder(
      line: 2,
      expected: Read(<<1, 2>>),
      taken: PeerClosed,
    )
  assert took(replay:, shell: 1, input: PeerClosed) == Error(mismatch)
    as "the second shell took the end of the connection where a read is recorded"
  assert open_wait.received(from: waiting, what: "the wait's answer")
    == Ok(Error(mismatch))
    as "the wait that was queued when the shell failed is answered with the mismatch"
  assert replay_table.await_quiet(
      table: table_of(replay),
      connection: support.rule_recording_file(),
      within_ms: support.give_up_wait_ms,
    )
    == Ok(Error(mismatch))
    as "a wait that comes after the failure is answered with it too"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn the_last_message_in_flight_being_taken_answers_the_clients_wait_for_it_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ])
  let assert Ok(second) = replay.players(1) as "a second shell"
  second.dispatched()
  let waiting = waiting_for_quiet(replay)
  // The link takes the message the second shell sent; no step of the second
  // shell ends after it, so only this take can end the wait.
  assert link.caused(support.now_at(100)) == support.now_at(100)
  assert open_wait.received(from: waiting, what: "the wait's answer")
    == Ok(Ok(Nil))
    as "no message is in flight and the second shell has begun no step"
  let _lines = wire_replay.finish(replay)
  Nil
}

/// Whether the table says quiet, with the wait bounded: a connection that is not quiet answers
/// nothing in `give_up_wait_ms`, so the bound shows as `NotInTime`.
fn quiet_in_time(
  replay: wire_replay.Replay,
) -> Result(Result(Nil, replay_table.Mismatch), replay_table.Unanswered) {
  replay_table.await_quiet(
    table: table_of(replay),
    connection: support.rule_recording_file(),
    within_ms: 100,
  )
}

/// Whether the table says quiet, waiting as long as an answer that must come may take.
fn quiet_answered(
  replay: wire_replay.Replay,
) -> Result(Result(Nil, replay_table.Mismatch), replay_table.Unanswered) {
  replay_table.await_quiet(
    table: table_of(replay),
    connection: support.rule_recording_file(),
    within_ms: ask_support.beyond_the_test_ms,
  )
}

pub fn the_replay_table_counts_shell_0_once_the_link_calls_finished_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ])
  assert link.clock(Accepted) == support.now_at(1)
  assert quiet_answered(replay) == Ok(Ok(Nil))
    as "a link that has not called finished is no shell of the work count"
  link.finished()
  assert quiet_answered(replay) == Ok(Ok(Nil))
    as "the link's first step has ended"
  assert link.clock(PeerClosed) == support.now_at(2)
  assert quiet_in_time(replay) == Error(replay_table.NotInTime)
    as "the link has begun a step it has not ended: the client does not act"
  link.finished()
  assert quiet_answered(replay) == Ok(Ok(Nil)) as "the link ended its step"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_stamped_take_answers_a_waiting_quiet_client_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ])
  let assert Ok(second) = replay.players(1) as "a second shell"
  assert link.clock(Accepted) == support.now_at(1)
  link.finished()
  second.dispatched()
  let waiting = waiting_for_quiet(replay)
  // The link takes the message the second shell sent: the message is no longer in flight, and
  // the link's step it began answers the wait when it ends, not before.
  assert link.caused(support.now_at(100)) == support.now_at(100)
  assert quiet_in_time(replay) == Error(replay_table.NotInTime)
    as "the link's step of the stamped take has not ended"
  link.finished()
  assert open_wait.received(from: waiting, what: "the wait's answer")
    == Ok(Ok(Nil))
    as "the step that took the stamped message ended with nothing in flight"
  let _lines = wire_replay.finish(replay)
  Nil
}

/// A shell of the player in a process of its own that says it is about to send a message, and
/// where it says that it may send.
type Sending {
  Sending(shell: process.Pid, sent: Subject(Nil))
}

/// Has `sender` begin a step and say it is about to send a message. It returns once the table has
/// the call, as `waiting_for_quiet` does. The process ends with the test's.
fn dispatching(sender: script.Script) -> Sending {
  let sent = process.new_subject()
  let test_process = process.self()
  let shell =
    process.spawn_unlinked(fn() {
      let test_end = process.monitor(test_process)
      let _time = sender.caused(support.now_at(1))
      sender.dispatched()
      process.send(sent, Nil)
      process.new_selector()
      |> process.select_specific_monitor(test_end, fn(_down) { Nil })
      |> process.selector_receive_forever
    })
  waits(shell)
  Sending(shell:, sent:)
}

/// Returns once the process waits for a message.
fn waits(shell: process.Pid) -> Nil {
  event_wait.until("the shell waits", fn() {
    let #(_item, status) = process_info(shell, atom.create("status"))
    atom.to_string(status) == "waiting"
  })
}

pub fn a_message_to_the_link_waits_while_a_read_right_after_a_read_is_to_be_taken_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(<<1, 2>>)),
      support.In(0, support.now_at(3), Read(<<3, 4>>)),
      support.In(0, support.now_at(4), PeerClosed),
      support.Closed(0, Client),
    ])
  let assert Ok(unit) = replay.players(1) as "a second shell"
  assert link.clock(Accepted) == support.now_at(1)
  assert link.clock(Read(<<1, 2>>)) == support.now_at(2)
  link.dispatched()
  let sending = dispatching(unit)
  assert quiet_answered(replay) == Ok(Ok(Nil))
    as "the client sends the second read without waiting for the work of the first"
  assert link.clock(Read(<<3>>)) == support.now_at(3)
  waits(sending.shell)
  already_there.nothing(
    on: sending.sent,
    because: "the unit waits until the second read is taken whole: the table has answered this process since it took the unit's call, so its answer to the unit would be there, and a unit that waits after one has said so",
  )
  assert link.clock(Read(<<4>>)) == support.now_at(3)
  assert open_wait.received(from: sending.sent, what: "the unit's turn to send")
    == Nil
  assert quiet_in_time(replay) == Error(replay_table.NotInTime)
    as "the message that was held is counted in flight"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_message_to_the_link_waits_while_the_recording_shows_only_what_needs_no_unit_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let ping = <<7:32-little, 0:16, 9>>
  let pong = <<7:32-little, 1:16-little, 9>>
  // Rows: the lines from the one the link has taken to the read that came before the unit's
  // message, and the inputs the link takes on the way to it.
  let rows = [
    #("a read right after an ask's answer", answer(), [], []),
    #(
      "a read after the link's own pong",
      Read(ping),
      [support.Out(0, pong)],
      [],
    ),
    #(
      "a read after a pong and a service's message to the link",
      Read(ping),
      [support.Out(0, pong), support.In(0, support.now_at(2), Woken)],
      [Woken],
    ),
  ]
  list.index_map(rows, fn(row, index) {
    let #(name, first, between, on_the_way) = row
    let #(replay, link) =
      handed_out(
        folder: folder <> "/" <> int.to_string(index),
        steps: list.flatten([
          [support.In(0, support.now_at(1), first)],
          between,
          [
            support.In(0, support.now_at(3), Read(<<2>>)),
            support.In(0, support.now_at(4), PeerClosed),
            support.Closed(0, Client),
          ],
        ]),
      )
    let assert Ok(unit) = replay.players(1) as "a second shell"
    assert link.clock(first) == support.now_at(1) as name
    let sending = dispatching(unit)
    list.each(on_the_way, fn(input) {
      assert link.clock(input) == support.now_at(2) as name
    })
    assert quiet_answered(replay) == Ok(Ok(Nil))
      as { name <> ": the client sends the read without waiting for the unit" }
    waits(sending.shell)
    already_there.nothing(
      on: sending.sent,
      because: "the unit waits until the read is taken: the table has answered this process since it took the unit's call",
    )
    assert link.clock(Read(<<2>>)) == support.now_at(3) as name
    assert open_wait.received(from: sending.sent, what: name) == Nil as name
    let _lines = wire_replay.finish(replay)
    Nil
  })
  |> list.each(fn(_row) { Nil })
}

pub fn a_message_to_the_link_waits_for_a_services_message_the_unit_had_shown_nothing_before_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // Live, two services' messages came right after the map's answer, once with the client's ping
  // and its pong between and once with nothing between; the unit's entry, which the write shows,
  // came after all of them. No read follows the messages, so only what is before them says that
  // the unit came later.
  let ping = <<7:32-little, 0:16, 9>>
  let rows = [
    #("after an early ping", [Read(ping)], [
      support.In(0, support.now_at(2), Read(ping)),
      support.Out(0, <<7:32-little, 1:16-little, 9>>),
    ]),
    #("after the map's answer", [], []),
  ]
  list.index_map(rows, fn(row, index) {
    let #(name, on_the_way, between) = row
    let #(replay, link) =
      handed_out(
        folder: folder <> "/" <> int.to_string(index),
        steps: list.flatten([
          [support.In(0, support.now_at(1), answer())],
          between,
          [
            support.In(0, support.now_at(3), Woken),
            support.In(0, support.now_at(4), Woken),
            support.Out(0, <<9>>),
            support.In(0, support.now_at(5), PeerClosed),
            support.Closed(0, Client),
          ],
        ]),
      )
    let assert Ok(unit) = replay.players(1) as "a second shell"
    assert link.clock(answer()) == support.now_at(1) as name
    let sending = dispatching(unit)
    let held = fn() {
      waits(sending.shell)
      already_there.nothing(
        on: sending.sent,
        because: "the unit waits until the services' messages are taken: the table has answered this process since it took the unit's call",
      )
    }
    list.each(on_the_way, fn(input) {
      assert link.clock(input) == support.now_at(2) as name
    })
    held()
    assert link.clock(Woken) == support.now_at(3) as name
    held()
    assert link.clock(Woken) == support.now_at(4) as name
    assert open_wait.received(from: sending.sent, what: name) == Nil as name
    let _lines = wire_replay.finish(replay)
    Nil
  })
  |> list.each(fn(_row) { Nil })
}

pub fn a_units_start_is_not_held_for_an_early_read_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), answer()),
      support.In(0, support.now_at(2), Read(<<1>>)),
      support.In(0, support.now_at(3), PeerClosed),
      support.Closed(0, Client),
    ])
  assert link.clock(answer()) == support.now_at(1) as "the answer's line"
  let assert Ok(unit) = replay.players(1) as "a second shell"
  // The map calls this for the unit it starts. Held, the map would be stuck, and with it each
  // wait for the server's processes to go quiet. The call returning is the check.
  unit.dispatched()
  assert unit.caused(support.now_at(1)) == support.now_at(1)
    as "the unit's start takes the time of the message that caused it"
  let sending = dispatching(unit)
  already_there.nothing(
    on: sending.sent,
    because: "the started unit's own message waits for the read, and the table holds its call",
  )
  assert link.clock(Read(<<1>>)) == support.now_at(2) as "the read's line"
  assert open_wait.received(from: sending.sent, what: "the unit's turn to send")
    == Nil
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_mismatch_lets_a_held_message_go_on_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(replay, link) =
    handed_out(folder:, steps: [
      support.In(0, support.now_at(1), Read(<<1>>)),
      support.In(0, support.now_at(2), Read(<<2>>)),
      support.Closed(0, Client),
    ])
  let assert Ok(unit) = replay.players(1) as "a second shell"
  assert link.clock(Read(<<1>>)) == support.now_at(1)
  let sending = dispatching(unit)
  assert took(replay:, shell: 0, input: answer())
    == Error(replay_table.OutOfOrder(
      line: 2,
      expected: Read(<<2>>),
      taken: answer(),
    ))
    as "an answer where the second read is recorded is still out of order"
  assert open_wait.received(from: sending.sent, what: "the unit's turn to send")
    == Nil
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_line_between_two_reads_leaves_a_message_to_the_link_its_place_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // Rows: the line between the two reads of the connection.
  let rows = [
    #("a write of the same connection", support.Out(0, <<9>>)),
    #(
      "an input of another connection",
      support.In(1, support.now_at(2), Accepted),
    ),
    #(
      "the pong to a ping that a read holds behind another frame",
      support.Out(0, <<7:32-little, 1:16-little, 9>>),
    ),
    #(
      "an input the unit took",
      support.InBy(0, "unit_rule", support.now_at(2), Woken),
    ),
  ]
  list.index_map(rows, fn(row, index) {
    let #(between, step) = row
    let folder = folder <> "/" <> int.to_string(index)
    let connections = [
      support.Planted(rule: "replay_rule", seed: support.seed(1), ordinal: 1),
      support.Planted(rule: "replay_rule", seed: support.seed(2), ordinal: 2),
    ]
    support.write(folder:, connections:, steps: [
      support.In(0, support.now_at(1), Read(<<1>>)),
      step,
      support.In(0, support.now_at(3), Read(<<2>>)),
      support.Closed(0, Client),
      support.Closed(1, Client),
    ])
    let replay = support.start_replay(support.load(folder))
    let assert Ok(issued) = replay.scripts() as "the connection's script"
    let assert Ok(unit) = replay.players(1) as "a second shell"
    assert issued.script.clock(Read(<<1>>)) == support.now_at(1)
    assert open_wait.received(from: dispatching(unit).sent, what: between)
      == Nil
      as between
    assert quiet_in_time(replay) == Error(replay_table.NotInTime)
      as { between <> ": the client waits for the message in flight" }
    let _lines = wire_replay.finish(replay)
    Nil
  })
  |> list.each(fn(_row) { Nil })
}

pub fn a_unit_line_names_its_shell_and_replay_gives_it_to_that_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let unit = "genesis_prime/unit/process"
  let steps = [
    support.In(0, support.now_at(1), Accepted),
    support.InBy(0, unit, support.now_at(2), Woken),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
  support.write(
    folder: folder <> "/read",
    connections: support.one_connection(),
    steps:,
  )
  let assert Ok(recording) =
    wire_recording.read(read_recording(folder <> "/read"))
    as "the recording is whole"
  assert list.contains(
    recording.lines,
    wire_recording.TookBy(
      sequence: 2,
      at: support.now_at(2),
      input: Woken,
      shell: unit,
    ),
  )
    as "the line of the unit's input names the unit's rule, and the file reads it back with the name"
  // Rows: the shell that takes the line recorded for the unit's shell, and what the table says.
  // A second unit of the player (the next stay's) takes it as the first does; the connection's
  // own shell is refused it.
  let rows = [
    #(1, Ok(support.now_at(2))),
    #(2, Ok(support.now_at(2))),
    #(0, Error(replay_table.OtherShell(line: 2, taken: Woken))),
  ]
  list.each(
    list.index_map(rows, fn(row, index) { #(index, row) }),
    fn(numbered) {
      let #(index, #(shell, expected)) = numbered
      let #(replay, _link) =
        handed_out(folder: folder <> "/" <> int.to_string(index), steps:)
      assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
      assert took(replay:, shell:, input: Woken) == expected
        as { "row " <> int.to_string(index) }
      let _lines = wire_replay.finish(replay)
      Nil
    },
  )
}

pub fn a_recording_without_shell_names_replays_as_before_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // A recording made before the unit wrote lines names no shell: its lines are the connection's,
  // read as `Took`, and the first shell to take a message owns the kind, whichever it is.
  let steps = [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Woken),
    support.In(0, support.now_at(3), Woken),
    support.Closed(0, Client),
  ]
  support.write(
    folder: folder <> "/read",
    connections: support.one_connection(),
    steps:,
  )
  let assert Ok(recording) =
    wire_recording.read(read_recording(folder <> "/read"))
    as "the recording is whole"
  assert recording.lines
    == [
      wire_recording.Took(sequence: 1, at: support.now_at(1), input: Accepted),
      wire_recording.Took(sequence: 2, at: support.now_at(2), input: Woken),
      wire_recording.Took(sequence: 3, at: support.now_at(3), input: Woken),
    ]
    as "a line with no shell is the connection's"
  let #(replay, _link) = handed_out(folder: folder <> "/replay", steps:)
  assert took(replay:, shell: 0, input: Accepted) == Ok(support.now_at(1))
  assert took(replay:, shell: 1, input: Woken) == Ok(support.now_at(2))
    as "a unit's take of a message is given the next line of the kind, as before"
  assert took(replay:, shell: 0, input: Woken)
    == Error(replay_table.Ambiguous(line: 3, taken: Woken))
    as "and the other shell's take of the kind is ambiguous, as before"
  let _lines = wire_replay.finish(replay)
  Nil
}

/// The text of the recording `support.write` made in `folder`.
fn read_recording(folder: String) -> String {
  let assert Ok(text) =
    simplifile.read(folder <> "/" <> support.rule_recording_file())
    as "the recording reads"
  text
}
