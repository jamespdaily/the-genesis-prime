//// The connection shell's asks, proven on the asking rule and a gate service.
//// Expected values come from these places.
//// - The shell's contract in the doc comment of `genesis_prime/connection/
////   shell` ("An ask" and "The directory's own wait"), as approved on the
////   login processes card: the outcomes, their order and when each comes.
//// - The asking rule's records in the doc comment of `asking_rule`.
//// Every wait is for an event, with a deadline a passing test never reaches,
//// except where the test is about a deadline passing: those asks wait 300
//// milliseconds of the node's own time, which the driven clock does not move (the
//// shell counts an ask's wait from the node's time), and assert only that at
//// least that much of it has passed, against a target that never answers. The
//// asking rule writes its script's clock reading. An outcome that came at once
//// and one that came at the deadline give the same code in one case (a lookup
//// that got no reply in time), so that test's script reads the node's time
//// (`on_the_nodes_time`), and a shell that waited for the deadline first shows in
//// the outcome's reading. The other at-once outcomes have codes a deadline
//// cannot give. The test of the stop a wait took gives the connections a shutdown
//// time of 1,500 ms and a send deadline of 1,000 ms, a stop budget of 500 ms on
//// the node's clock: a wait on a worker outlasts the server's exit by the budget.

import bots/game_client
import bots/item_bot
import bots/socket_read
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/vendor_items
import genesis_prime/data/message/vendor_purchase.{VendorPurchase}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/game_settings.{GameSettings}
import genesis_prime/platform/recording/writer.{type Records}
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/socket/script.{type Scripts, Issued, Script}
import genesis_prime/platform/socket/shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store
import genesis_prime/root/server
import genesis_prime/shared/combat/kill_credit.{Credit}
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import load/load_wait_lock
import mug
import pog
import root/ask_support
import shared/creature/spawn_support
import support/already_there
import support/asking_rule
import support/content_support
import support/driven_time
import support/event_wait
import support/fixture_tables
import support/game_wire_support
import support/gate_rule
import support/kill_credit_support
import support/login_support
import support/mailbox_support
import support/place_support
import support/planted_table
import support/recording_support
import support/vendor_support
import tools/log_capture
import tools/open_wait
import tools/owned_test
import tools/wire_replay_support

/// How long an ask whose deadline is meant to pass waits, in milliseconds.
const short = 300

// Whole server: the directory runs in a real connection's process, and the step's write must reach the real socket before the ask is made while a client's send waits behind the open ask
pub fn an_answer_before_the_deadline_comes_back_after_the_steps_effects_and_the_bytes_sent_during_the_ask_come_after_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let time = driven_time.new()
  // The directory, which runs in the connection's process, reports that it was
  // called and waits for the test to say it has read the step's write. A shell
  // that made the ask before carrying out the step's effects would block here
  // before writing, and the test's read of the write would time out.
  let calls = process.new_subject()
  let reaching_the_gate =
    ask_support.directory(gate:, store: None, sent: ask_support.unreported)
  // The script's clock and the node's time are one number here, so the deadline
  // the directory is given is the one the ask's record writes.
  let server =
    ask_support.start_driven(
      rule: asking_rule.rule(),
      directory: fn(request, due, reply) {
        let acknowledged = process.new_subject()
        process.send(calls, #(acknowledged, deadline.ends_at_ms(due)))
        let Nil =
          open_wait.received(
            from: acknowledged,
            what: "the test to read the step's write before the directory goes on",
          )
        reaching_the_gate(request, due, reply)
      },
      wire_recorder: None,
      scripts: on_one_time(ask_support.driven_scripts(time)),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) {
        supervisor.add(
          builder,
          ask_support.gate(name: gate, shutdown_ms: 1000, time:),
        )
      },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.await_command,
    1,
    wait_ms: ask_support.patient,
  )
  let #(acknowledged, given_deadline) =
    open_wait.received(from: calls, what: "the shell's ask to the directory")
  let asked = ask_support.read_record(client)
  assert given_deadline == asked.milliseconds
    as "the directory is given the ask's own deadline, so a lookup on the way to the process (Maps') ends by it"
  assert asked.letter == asking_rule.asked && asked.ask == 1
    as "the step's own write was carried out before the ask was made"
  process.send(acknowledged, Nil)
  // The client sends while the ask is open; the shell reads it only after the
  // outcome, since the socket is not read again while the shell waits.
  ask_support.command(client, asking_rule.ping_command, 7, wait_ms: 0)
  let _waiting = ask_support.open_key(gate, 1)
  let outcome = ask_support.read_record(client)
  assert outcome.letter == asking_rule.outcome
    && outcome.ask == 1
    && outcome.code == asking_rule.code_opened
    && outcome.extra == 1
    as "the gate's answer comes back as the outcome of ask 1"
  assert ask_support.read_pong(client) == <<0x70, 7>>
    as "the byte sent during the ask is read after the outcome"
  ask_support.stop(server)
}

// Whole server: the deadline a real connection shell gives its directory is counted from the node's time for the input, not from the script's reading
pub fn the_directory_is_given_the_ask_counted_from_the_nodes_time_the_script_gave_for_the_input_test() -> Nil {
  use <- owned_test.run(30_000)
  // The script's clock and the node's time are two numbers of two clocks, as
  // in a replay: the input's `Now` is a recording's (-1000) and the node's time
  // for it is 50 000. An ask that allows 1000 ms from its input is due 1000 ms
  // after the node's time, whatever the `Now` says, and the one value is what
  // the directory is given: a shell that read the node's clock once more
  // would give a deadline of its own reading.
  let assert Ok(issued) = ask_support.driven_scripts(driven_time.new())()
    as "a connection's script"
  let scripts = fn() {
    Ok(
      Issued(
        ..issued,
        script: Script(
          ..issued.script,
          clock: fn(_taking) { Now(monotonic_ms: -1000, filetime: 5) },
          node_monotonic_ms: fn(_now) { 50_000 },
        ),
      ),
    )
  }
  let given = process.new_subject()
  let server =
    ask_support.start_driven(
      rule: asking_rule.rule(),
      directory: fn(_request, due, _reply) {
        process.send(given, deadline.ends_at_ms(due))
        Error(Nil)
      },
      wire_recorder: None,
      scripts:,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(client, asking_rule.echo_command, 1, wait_ms: 1000)
  assert open_wait.received(
      from: given,
      what: "the ask's input time the node gave",
    )
    == 51_000
    as "the node's time for the input (50 000) and the 1000 ms the ask allows"
  ask_support.stop(server)
}

// Whole server: an ask to a name no process holds gives NotRunning at once from a real connection's shell and sends nothing
pub fn an_ask_to_an_address_with_no_running_process_gives_not_running_at_once_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let sent = process.new_subject()
  let server =
    ask_support.start_on(
      time: driven_time.new(),
      rule: asking_rule.rule(),
      directory: ask_support.directory(gate:, store: None, sent: fn(reached) {
        process.send(sent, reached)
      }),
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.echo_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_not_running
    as "no process holds the gate's name, so the outcome is not a deadline's"
  assert process.named(gate) == Error(Nil) as "nothing runs at the address"
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let _settled = mailbox_support.settled(connection)
  assert already_there.look(
      sent,
      because: "settled(connection) is answered after every send the shell made while it took the ask",
    )
    == Error(Nil)
    as "the directory reached no process, so nothing was sent"
  ask_support.stop(server)
}

// Whole server: a gate process that takes the ask and never answers ends a real shell's wait at its deadline and not before
pub fn a_target_that_never_answers_gives_no_answer_in_time_and_not_before_the_deadline_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  let before = ask_support.monotonic_ms()
  ask_support.command(client, asking_rule.ignore_command, 0, wait_ms: short)
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  let after = ask_support.monotonic_ms()
  assert outcome.letter == asking_rule.outcome
    && outcome.code == asking_rule.code_no_answer_in_time
    as "the gate took the ask and never answered"
  assert after - before >= short as "not before the ask's deadline"
  ask_support.stop(server)
}

// Whole server: a gate process that crashes on the ask is seen by a real shell's monitor as ended before its answer
pub fn a_target_that_ends_before_answering_gives_ended_before_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.crash_command,
    0,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_ended_before_answer
    as "the gate crashed on the ask, so the outcome is not a deadline's"
  ask_support.stop(server)
}

// Whole server: a late answer reaches a real shell's mailbox before the newer ask's answer and must not be taken for it
pub fn an_answer_after_the_deadline_gives_the_rule_no_input_and_is_never_taken_for_a_newer_asks_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  // Connection shell only: the service shell makes no ask (its request type
  // has no values), so no answer can come late to it.
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(client, asking_rule.await_command, 1, wait_ms: short)
  let _asked_first = ask_support.read_record(client)
  let first = ask_support.read_record(client)
  assert first.ask == 1 && first.code == asking_rule.code_no_answer_in_time
    as "ask 1 timed out"
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
  assert list.contains(
    mailbox_support.monitored(mailbox_support.settled(connection)),
    gate_pid,
  )
    as "the shell keeps its monitor of the gate until the late answer or the gate's end"
  let lines = process.new_subject()
  let capture = log_capture.start(from: connection, into: lines)
  // Opening key 1 makes the gate answer ask 1, which is already over, and then
  // answer this ask, 2, in that order: the older answer is in the mailbox first.
  ask_support.command(
    client,
    asking_rule.open_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked_second = ask_support.read_record(client)
  let second = ask_support.read_record(client)
  assert second.ask == 2
    && second.code == asking_rule.code_echoed
    && second.extra == 1
    as "ask 2 got the gate's answer to ask 2, not the late answer to ask 1"
  // The late answer to ask 1 reached the shell before ask 2's, so it was
  // dropped before this ping was read: the next record is the pong.
  ask_support.command(client, asking_rule.ping_command, 9, wait_ms: 0)
  assert ask_support.read_pong(client) == <<0x70, 9>>
    as "the answer to ask 1 gave the rule no input, so no record comes before the pong"
  // Not the mailbox's length: the shell's own write of the pong leaves the
  // port's reply to it in the mailbox until the shell next runs.
  assert mailbox_support.tagged_by_reference(mailbox_support.settled(connection))
    == 0
    as {
      "the late answer was taken: no answer waits in the shell's mailbox; waiting: "
      <> mailbox_support.waiting(connection)
    }
  assert !list.contains(
    mailbox_support.monitored(mailbox_support.settled(connection)),
    gate_pid,
  )
    as "and dropped: the shell holds no monitor of the gate for it"
  log_capture.stop(capture)
  assert already_there.look(
      lines,
      because: "settled(connection) above is answered after every log line the shell wrote",
    )
    == Error(Nil)
    as "the late answer logged nothing"
  ask_support.stop(server)
}

// Whole server: a real shell holds a monitor on the asked process only while it waits and leaves none after the answer
pub fn a_replied_ask_monitors_its_target_while_it_waits_and_leaves_no_monitor_after_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.await_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let assert Ok(gate_pid) = process.named(gate) as "the gate runs"
  // The rule writes the asked record before the shell sends the ask and
  // monitors the gate, so the record can reach the client first.
  event_wait.until("the shell monitors the gate while it waits", fn() {
    list.contains(mailbox_support.monitored(connection), gate_pid)
  })
  let _waiting = ask_support.open_key(gate, 1)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_opened
    as "the gate's answer came back"
  assert !list.contains(
    mailbox_support.monitored(mailbox_support.settled(connection)),
    gate_pid,
  )
    as "and the answered ask left no monitor on the gate, which it would keep for as long as the gate runs"
  ask_support.stop(server)
}

// Whole server: the server's stop reaches a real connection shell during an ask and ends the wait at once
pub fn a_stop_during_an_ask_ends_the_wait_at_once_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let time = driven_time.new()
  let server =
    start_over(gate:, time:, scripts: ask_support.driven_scripts(time))
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.await_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let stopped = ask_support.begin_stop_tree(server.supervisor)
  let outcome = ask_support.read_record(client)
  let stopping = ask_support.read_record(client)
  assert outcome.ask == 1 && outcome.code == asking_rule.code_stopped_waiting
    as "the stop ended the wait, so the outcome is not a deadline's"
  assert stopping.letter == asking_rule.stopping
    as "Stopping is the input after the outcome"
  assert ask_support.ended(
      watched: stopped,
      what: "the server's tree to end after its stop",
    )
    == ask_support.shutdown()
    as "the tree stopped when the rule had stopped"
}

/// How much the node's clock lags behind the exit's taking, in the rows of the
/// test of a stop's arrival: the real milliseconds that pass in the shell
/// between taking the exit and reading the node's time for the stop.
const lags_ms = [0, 5, 50]

// Whole server: a real shell counts the stop's deadline from its arrival whatever the node clock lags, in three rows of lag
pub fn a_stop_during_an_ask_counts_its_deadline_from_the_stops_arrival_whatever_the_node_clock_lags_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(lags_ms, a_stop_arriving_with_a_lag)
}

/// Runs one row. The connection counts the stop from its script's clock, and a
/// stop's deadline is that reading plus the shutdown time less the send
/// deadline: a listener's connections have a shutdown time of twice, and a send
/// deadline of once, `beyond_the_test_ms` (`ask_support.driven_settings`). The
/// shell moves the reading back by the real time between taking the exit and
/// reading the node's time (`asking.input_time_ms`), which this row's script
/// makes `lag_ms` more. The ask's own record holds its reading, which the ask's
/// deadline is counted from.
fn a_stop_arriving_with_a_lag(lag_ms: Int) -> Nil {
  let gate = process.new_name("gate")
  let time = driven_time.new()
  let server =
    start_over(
      gate:,
      time:,
      scripts: ticking(lagging(ask_support.driven_scripts(time), lag_ms)),
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.await_command,
    1,
    wait_ms: ask_support.patient,
  )
  let asked = ask_support.read_record(client)
  let stopped = ask_support.begin_stop_tree(server.supervisor)
  let _outcome = ask_support.read_record(client)
  let stopping = ask_support.read_record(client)
  let after_stopping = reading()
  let ask_started_at = asked.milliseconds - ask_support.patient
  let stopped_at = stopping.milliseconds - ask_support.beyond_the_test_ms
  assert stopped_at > ask_started_at && stopped_at < after_stopping
    as {
      "the deadline counts from the stop's arrival, a reading after the ask's start and before the test saw the stop, with a lag of "
      <> int.to_string(lag_ms)
      <> " ms"
    }
  let _ended = ask_support.ended(watched: stopped, what: "the tree to end")
  Nil
}

pub fn ticking_readings_rise_by_more_than_any_real_lag_test() -> Nil {
  use <- owned_test.run(5000)
  let first = reading()
  let second = reading()
  assert second - first >= reading_step
    as "a reading's spacing dwarfs the real milliseconds a test can lose"
}

/// How the wait on the store worker goes on once the server's exit is in it.
type Ending {
  /// The worker answers.
  Answers
  /// The worker ends before it answers.
  Dies
  /// The worker neither answers nor ends, so the wait ends at its bound.
  StaysSilent
}

/// One row of the test of the stop a wait took: how the wait ends, how long the
/// exit waits in the mailbox before the wait takes it (the shell is held in the
/// directory), and the outcome's code.
type StopRow {
  StopRow(what: String, ending: Ending, held_ms: Int, code: Int)
}

/// What the test directory tells the test.
type Reported {
  /// The shell is in the directory, which goes on when the test sends `go`.
  Reaching(go: process.Subject(Nil))
  /// The directory started `worker` and gave it `answer`, the ask's reply.
  Reached(worker: process.Pid, answer: fn(asking_rule.Answer) -> Nil)
}

/// The shutdown time and the send deadline of the connections of the test of the
/// stop a wait took, whose difference is the stop budget.
const stop_shutdown_ms = 1500

const stop_send_deadline_ms = 1000

const stop_budget_ms = 500

/// A reading of the node's clock may differ by this much from the timeout that
/// was counted to it, in milliseconds.
const grain_ms = 2

/// What a loaded machine may add to a wait before the test's read of it, in
/// milliseconds.
const slack_ms = 1500

// Whole server: a real shell held in its directory takes the server's exit and the stop whatever the worker did (answered, ended, stayed silent), after a hold of 0 or 300 ms
pub fn the_connection_shell_notes_the_stop_whatever_the_wait_ended_with_test() -> Nil {
  use <- owned_test.run(60_000)
  assert stop_budget_ms == stop_shutdown_ms - stop_send_deadline_ms
  [
    StopRow(
      what: "the worker answers after the exit",
      ending: Answers,
      held_ms: 0,
      code: asking_rule.code_no_such_account,
    ),
    StopRow(
      what: "the worker ends after the exit",
      ending: Dies,
      held_ms: 0,
      code: asking_rule.code_ended_before_answer,
    ),
    StopRow(
      what: "the bound passes with the worker silent",
      ending: StaysSilent,
      held_ms: 0,
      code: asking_rule.code_no_answer_in_time,
    ),
    StopRow(
      what: "the exit is taken 300 ms after it arrived and the worker answers",
      ending: Answers,
      held_ms: 300,
      code: asking_rule.code_no_such_account,
    ),
    StopRow(
      what: "the exit is taken 300 ms after it arrived and the bound passes",
      ending: StaysSilent,
      held_ms: 300,
      code: asking_rule.code_no_answer_in_time,
    ),
  ]
  |> list.each(a_stop_taken_in_a_wait)
}

/// Runs one row: the shell is held in the directory while the server's exit
/// arrives and waits `held_ms`, then the wait takes the exit and the worker
/// ends the wait as the row says. The rule writes the outcome and then the stop,
/// whose deadline is the first exit taken plus the stop budget, on the node's
/// own time.
fn a_stop_taken_in_a_wait(row: StopRow) -> Nil {
  let told = process.new_subject()
  let connection =
    ask_support.driven_settings(
      rule: asking_rule.rule(),
      directory: worker_directory(told),
      wire_recorder: None,
      scripts: on_the_nodes_time(ask_support.driven_scripts(driven_time.new())),
      send_deadline_ms: stop_send_deadline_ms,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      deliver: fn(_address, _request) { Error(Nil) },
    )
  let server =
    ask_support.start_with(
      connection: shell.Settings(..connection, shutdown_ms: stop_shutdown_ms),
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.store_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let assert Reaching(go:) =
    open_wait.received(from: told, what: "the shell's ask to the directory")
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let stopped = ask_support.begin_stop_tree(server.supervisor)
  event_wait.until("the connection holds the server's exit", fn() {
    mailbox_support.tagged(connection, atom.create("EXIT")) == 1
  })
  ask_support.let_pass(ms: row.held_ms)
  let released_ms = ask_support.monotonic_ms()
  process.send(go, Nil)
  let assert Reached(worker:, answer:) =
    open_wait.received(from: told, what: "the worker the directory started")
  event_wait.until("the wait to take the exit", fn() {
    mailbox_support.tagged(connection, atom.create("EXIT")) == 0
  })
  case row.ending {
    Answers ->
      answer(asking_rule.FromStore(store.ForLogin(store.NoSuchAccount)))
    Dies -> process.kill(worker)
    StaysSilent -> Nil
  }
  let outcome = ask_support.read_record(client)
  let stopping = ask_support.read_record(client)
  let read_ms = ask_support.monotonic_ms()
  assert outcome.letter == asking_rule.outcome && outcome.code == row.code
    as {
      row.what <> ": the wait ended as the worker ended it, not at the exit"
    }
  assert stopping.letter == asking_rule.stopping
    as { row.what <> ": the stop is the input after the outcome" }
  assert stopping.milliseconds >= released_ms + stop_budget_ms
    && stopping.milliseconds <= read_ms + stop_budget_ms
    as {
      row.what
      <> ": the stop's deadline is the first exit taken plus the stop budget"
    }
  case row.ending {
    StaysSilent -> {
      assert outcome.milliseconds + grain_ms >= stopping.milliseconds
        && outcome.milliseconds < stopping.milliseconds + slack_ms
        as { row.what <> ": the wait lasted to the bound, and not past it" }
      event_wait.until("the shell ended the silent worker at the bound", fn() {
        !process.is_alive(worker)
      })
    }
    Answers | Dies -> Nil
  }
  assert ask_support.ended(
      watched: stopped,
      what: "the server's tree to end after its stop",
    )
    == ask_support.shutdown()
    as { row.what <> ": the tree stopped when the rule had stopped" }
}

/// A directory that starts a worker for the store's asks and reports it to
/// `told`; it goes on when the test says so, after it has reported that the shell
/// is in it. The worker runs until the test ends it. The test answers for it,
/// with the reply the directory was given.
fn worker_directory(
  told: process.Subject(Reported),
) -> fn(asking_rule.Request, Deadline, fn(asking_rule.Answer) -> Nil) ->
  Result(service.Sent, Nil) {
  fn(request, _deadline, reply) {
    let assert asking_rule.OfStore(_) = request
      as "the rule asks the store only"
    let go = process.new_subject()
    process.send(told, Reaching(go:))
    open_wait.received(from: go, what: "the test to let the directory go on")
    let worker = ask_support.idle_process()
    process.send(told, Reached(worker:, answer: reply))
    Ok(service.ToWorker(pid: worker))
  }
}

// Whole server: a recorded session of a real connection with two asks and a ping replays to the same bytes with no other process running
pub fn a_recorded_session_with_asks_replays_to_the_same_bytes_with_no_other_process_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let gate = process.new_name("gate")
  let server =
    start_recorded(gate:, wire_recorder: recording_support.records(folder))
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.echo_command,
    5,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let _echoed = ask_support.read_record(client)
  ask_support.command(
    client,
    asking_rule.open_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let _opened = ask_support.read_record(client)
  ask_support.command(client, asking_rule.ping_command, 3, wait_ms: 0)
  let _pong = ask_support.read_pong(client)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  let watched = process.monitor(connection)
  let assert Ok(Nil) = mug.shutdown(client) as "the client closed"
  let _reason =
    ask_support.ended(
      watched: watched,
      what: "the connection to end after the client closed",
    )
  ask_support.stop(server)
  assert process.named(gate) == Error(Nil)
    as "no other process runs: the gate and the listener are gone"
  // The replay runs a gate of its own, on the answers it gives again.
  let replayed_gate = process.new_name("replayed_gate")
  wire_replay_support.empty_fixture(folder)
  assert wire_replay_support.run_with(
      folder:,
      rule: asking_rule.rule(),
      directory: ask_support.directory(
        gate: replayed_gate,
        store: None,
        sent: ask_support.unreported,
      ),
      with: fn(builder) {
        supervisor.add(
          builder,
          ask_support.gate(
            name: replayed_gate,
            shutdown_ms: 1000,
            time: driven_time.new(),
          ),
        )
      },
    )
    == Ok(Nil)
    as "the session the shell recorded, two asks and a ping, writes the same bytes again"
}

// Whole server: a real shell writes the bytes of a step of stop then write before it closes the socket, so the client reads the bytes and then the close
pub fn a_connection_step_of_stop_then_write_still_writes_the_bytes_before_the_socket_closes_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.stop_then_write_command,
    4,
    wait_ms: 0,
  )
  assert ask_support.read_pong(client) == <<0x71, 4>>
    as "the write after Stop reached the client"
  assert socket_read.receive(
      socket: client,
      limit: socket_read.Open,
      what: "the socket to close",
    )
    == Error(mug.Closed)
    as "and the socket closed after it"
  ask_support.stop(server)
}

// Whole server: a real shell writes a step's two writes in the order given and then closes the socket for the Stop, as the client reads them
pub fn the_writes_of_a_step_before_its_stop_leave_in_the_order_the_rule_gave_and_then_the_socket_closes_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.pongs_then_stop_command,
    4,
    wait_ms: 0,
  )
  assert [ask_support.read_pong(client), ask_support.read_pong(client)]
    == [<<0x70, 4>>, <<0x71, 4>>]
    as "the asking rule's contract: a step's effects are carried out in the order it gave them, the two writes first and Stop last"
  assert socket_read.receive(
      socket: client,
      limit: socket_read.Open,
      what: "the socket to close",
    )
    == Error(mug.Closed)
    as "and the socket closed after them"
  ask_support.stop(server)
}

// Whole server: a real shell writes the step's write before it makes the ask, and the ask's own record is the step's last write
pub fn the_write_of_a_step_before_its_ask_leaves_before_the_ask_is_made_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let server = start_with(gate:)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.pong_then_ask_command,
    9,
    wait_ms: ask_support.patient,
  )
  assert ask_support.read_pong(client) == <<0x70, 9>>
    as "the asking rule's contract: the write the step gave before its ask leaves first"
  let asked = ask_support.read_record(client)
  assert asked.letter == asking_rule.asked && asked.ask == 1
    as "the ask's own record is the step's last write: the ask is made after the step's effects"
  ask_support.stop(server)
}

// ---- helpers ----

fn start_with(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
) -> ask_support.Server {
  start_timed(gate:, time: driven_time.new())
}

/// As `start_with`, on the driven clock `time`.
fn start_timed(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  time time: driven_time.Time,
) -> ask_support.Server {
  start_over(gate:, time:, scripts: ask_support.driven_scripts(time))
}

/// As `start_with`, whose connections take `scripts`, and whose gate runs on the
/// driven clock `time`.
fn start_over(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  time time: driven_time.Time,
  scripts scripts: Scripts,
) -> ask_support.Server {
  ask_support.start_driven(
    rule: asking_rule.rule(),
    directory: ask_support.directory(
      gate:,
      store: None,
      sent: ask_support.unreported,
    ),
    wire_recorder: None,
    scripts:,
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) {
      supervisor.add(
        builder,
        ask_support.gate(name: gate, shutdown_ms: 1000, time:),
      )
    },
  )
}

/// The scripts as they are, with a clock that gives each input a reading of its
/// own, later than the last: an ask's start and a stop's arrival are two
/// readings, which the driven clock, standing still, would make one.
fn ticking(scripts: Scripts) -> Scripts {
  fn() {
    use issued <- result.map(scripts())
    Issued(
      ..issued,
      script: Script(..issued.script, clock: fn(_taking) {
        let reading = reading()
        Now(monotonic_ms: reading, filetime: reading)
      }),
    )
  }
}

/// The scripts as they are, whose node time for an input is the real
/// time plus `lag_ms`: the real time that passed in the shell since the input
/// was taken.
fn lagging(scripts: Scripts, lag_ms: Int) -> Scripts {
  fn() {
    use issued <- result.map(scripts())
    Issued(
      ..issued,
      script: Script(..issued.script, node_monotonic_ms: fn(_now) {
        runtime.monotonic_ms() + lag_ms
      }),
    )
  }
}

/// The gap between two readings of `ticking`'s clock, in counts.
const reading_step = 1_000_000

/// A reading of `ticking`'s clock, later than the last by at least
/// `reading_step`: the shell counts a stop's arrival back by the real
/// milliseconds it lost, so a reading's spacing must exceed any real lag.
fn reading() -> Int {
  recording_support.unique_number() * reading_step
}

/// As `start_with`, with the connections recorded on the wire.
fn start_recorded(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  wire_recorder wire_recorder: Records,
) -> ask_support.Server {
  let time = driven_time.new()
  ask_support.start_driven(
    rule: asking_rule.rule(),
    directory: ask_support.directory(
      gate:,
      store: None,
      sent: ask_support.unreported,
    ),
    wire_recorder: Some(wire_recorder),
    scripts: ask_support.driven_scripts(time),
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) {
      supervisor.add(
        builder,
        ask_support.gate(name: gate, shutdown_ms: 1000, time:),
      )
    },
  )
}

/// The scripts as they are, with the node's time for an input the input's own
/// reading of the script's clock: the two are one number, as in the operating
/// system's script.
fn on_one_time(scripts: Scripts) -> Scripts {
  fn() {
    use issued <- result.map(scripts())
    Issued(
      ..issued,
      script: Script(..issued.script, node_monotonic_ms: fn(now: Now) {
        now.monotonic_ms
      }),
    )
  }
}

/// The scripts as they are, whose clock reads the node's time for each input,
/// so what the rule writes is the node's time and a wait the shell makes shows
/// in it. The clock is still the driven one's call, so the driven clock counts
/// the connection as a participant.
fn on_the_nodes_time(scripts: Scripts) -> Scripts {
  fn() {
    use issued <- result.map(scripts())
    let driven = issued.script.clock
    Issued(
      ..issued,
      script: Script(
        ..issued.script,
        clock: fn(taking) {
          Now(..driven(taking), monotonic_ms: runtime.monotonic_ms())
        },
        node_monotonic_ms: fn(now: Now) { now.monotonic_ms },
      ),
    )
  }
}

// ---- a leave's ask of a map's run ----

// Whole server: a directory that gets no reply by the deadline gives a real shell NoAnswerInTime at once and sends nothing
pub fn a_directory_that_got_no_reply_in_time_gives_no_answer_in_time_at_once_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let server =
    ask_support.start_driven(
      rule: asking_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Ok(service.NoReplyInTime) },
      wire_recorder: None,
      scripts: on_the_nodes_time(ask_support.driven_scripts(driven_time.new())),
      registry: None,
      locate: fn(_address) { Error(Nil) },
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
  let outcome = ask_support.read_record(client)
  assert outcome.letter == asking_rule.outcome
    && outcome.code == asking_rule.code_no_answer_in_time
    as "the directory's lookup got no reply by the deadline: the rule is told no answer came, never that the process is not running"
  assert outcome.milliseconds < asked.milliseconds
    as "at once: the deadline has passed, so there is nothing to wait for; the outcome's reading of the node's time is before the ask's deadline"
  ask_support.stop(server)
}

// ---- what the game connection takes after an ask's answer, over the whole server ----

/// The Creature2 row the test gives QuestObjective 1961 (quest 1857's one objective, type 2,
/// count 1): Supplier Ingavak's, which the tables hold.
const quest_1857_creature = 28_739

/// What a map's send to a player's unit reaches: the address, and the map's way of sending.
type UnitSend =
  #(UnitAddress, fn(step.Address, map_message.Outgoing) -> Result(Nil, Nil))

/// A reach of the world's maps that reports each send to a unit address, with the map's own way
/// of sending, and carries every send out as the map made it.
fn reporting_unit_sends(
  into into: process.Subject(UnitSend),
) -> fn(service.Reach(map_message.Outgoing)) ->
  service.Reach(map_message.Outgoing) {
  fn(reach) {
    service.Reach(..reach, send: fn(to, outgoing) {
      case to {
        step.Unit(address:) -> process.send(into, #(address, reach.send))
        _ -> Nil
      }
      reach.send(to, outgoing)
    })
  }
}

/// The map's tell of the credit for the kill of unit `unit_id`, a creature quest 1857's
/// objective names.
fn kill_told(unit_id unit_id: Int) -> map_message.Outgoing {
  map_message.Relayed(
    delivered: map_message.Tell(
      payload: map_message.KillCredit(credit: Credit(
        unit_id:,
        creature_id: Creature2Id(quest_1857_creature),
        faction_id: Faction2Id(0),
        level: 1,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      )),
    ),
  )
}

/// Holds a row lock on the character's credits until the returned release is called: the
/// store's update of the credits, which a buy makes, waits for it. Returns once the lock is held.
fn locking_the_credits(
  pool pool: pog.Connection,
  character character: Int,
) -> fn() -> Nil {
  let locked = process.new_subject()
  let _holder =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) =
        pog.transaction(pool, fn(connection) {
          let assert Ok(_) =
            pog.query(
              "select amount from character_currency where character_id = $1 and currency_type_id = 1 for update",
            )
            |> pog.parameter(pog.int(character))
            |> pog.execute(connection)
            as "the credits row was locked"
          let release = process.new_subject()
          process.send(locked, release)
          process.receive_forever(release)
          Ok(Nil)
        })
        as "the lock's transaction ended"
      Nil
    })
  let release = open_wait.received(from: locked, what: "the credits row's lock")
  fn() { process.send(release, Nil) }
}

/// The ids of the frames the answers of the test's buy, its vendor window and its kills write,
/// in order: 0x111 an item added, the vendor window, 0x1ac an experience, 0x361 an objective's
/// progress and 0x35c a quest's state (`game_connection_objective_test`).
fn in_order_of_the_answers(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0111 | 0x01AC | 0x0361 | 0x035C -> Ok(frame.message_id)
      id if id == vendor_items.message_id -> Ok(id)
      _ -> Error(Nil)
    }
  })
}

// Whole server: a buy's store answer held by a lock on the credits row, and two kills told to the player's unit during the wait, are taken after the ask's answer in arrival order, which needs the whole server's connection, unit and store
/// Messages and timers that arrive while the connection waits on an ask are taken after its
/// answer, in the order they arrived. Over the whole server, with the store's answer to a buy
/// held by a lock on the character's credits row, two kills of the creature quest 1857 names,
/// told to the player's unit during the wait:
/// - **The kills' own sequence holds**: the first kill achieves the quest, whose completion the
///   connection asks the store for; the saved row holds the experience of all three gains, so the
///   completion's save does not lose the second kill. The objective's progress (0x361) comes
///   before the quest's states (0x35C): Achieved, then Completed.
/// - **The buy's 0x111 comes before the second request's vendor window**: both are the
///   connection's own answers to frames read in one write.
/// - **No order between the buy's frames and the kills' frames is asserted**: the unit takes the
///   kills while the connection waits on the store, so its frames can come before the buy's.
///   The client needs none (part 0, rows D and E: 0x1AC and the objective frames read
///   no unit, and no row orders a vendor buy's 0x111 or the window against a kill's frames). Row C,
///   the one order the client's result depends on, is a level rise's 0x938 before the
///   objective frames; no 0x938 is written here, as the player stays at level 1.
///
/// The timers' rows are at the shell, with the signalling rule, which fires a timer during an
/// ask on the driven clock and cancels or restarts it at the answer
/// (`connection_signal_test`); the whole server's maps take part in the driven clock, so a timer
/// cannot fire while a connection waits here.
pub fn messages_and_timers_arriving_during_an_ask_are_taken_after_its_answer_in_arrival_order_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 1857's objective counts kills of Supplier Ingavak's row, which the tables hold, in
  // place of the creature of the client's own row.
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("data", planted_table.Integer(quest_1857_creature)),
  ])
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(
      creature_ids: [28_739],
      items: vendor_support.ingavaks_items,
    )
  let sends = process.new_subject()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(
            ..settings.game.settings(),
            tables:,
            vendors:,
            game: GameSettings(
              ..settings.game.settings().game,
              camp_countdown_ms: game_wire_support.bot_countdown_ms,
            ),
          )
        }),
        world: server.World(
          ..settings.world,
          maps_reach: reporting_unit_sends(into: sends),
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [game_wire_support.supplier_ingavak(vendors:, ahead: True)],
            respawn_ms: 60_000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 1000)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds credits"
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 1857, 1, null, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "quest 1857 is accepted, its objective at 0 of 1"
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && game_client.creatures_created_in(frames:) != []
    })
  let assert [shown] = game_client.creatures_created_in(frames: entry)
    as "Supplier Ingavak is in sight"
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: shown.unit_id)
  let assert Ok(stimpack) =
    list.find(window.items, fn(item) { item.entry_id == 14_838 })
    as "the window shows Item2 14838"
  let #(address, send) =
    open_wait.received(from: sends, what: "a send to the player's unit")
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  // The buy, and a second request for the vendor's window in the same write, while the store's
  // update of the credits waits for the lock. The two kills are told after the connection
  // waits on it.
  // The server's pool holds two connections, one of them the buy's: the lock and the watch on it
  // have a pool of their own.
  let locks =
    content_support.connect_with(
      config: pog.Config(
        ..started.settings.pool,
        pool_name: process.new_name("lock_pool"),
        pool_size: 2,
      ),
    )
  let release = locking_the_credits(pool: locks, character:)
  let assert Ok(purchase) =
    vendor_purchase.encode(VendorPurchase(
      unique_id: stimpack.unique_id,
      quantity: 1,
    ))
    as "0xBE encodes"
  let assert Ok(window_request) =
    interaction_request.encode(InteractionRequest(
      unit_id: shown.unit_id,
      kind: 0x31,
    ))
    as "0x7EA encodes"
  game_client.send_worlds(game:, messages: [
    #(vendor_purchase.message_id, purchase),
    #(interaction_request.message_id, window_request),
  ])
  event_wait.until("the buy's update waits for the credits row's lock", fn() {
    load_wait_lock.waiting(pool: locks) == 1
  })
  assert send(step.Unit(address), kill_told(unit_id: 7)) == Ok(Nil)
  assert send(step.Unit(address), kill_told(unit_id: 8)) == Ok(Nil)
  event_wait.until("the two kills wait in the connection's mailbox", fn() {
    mailbox_support.tagged(connection, atom.create("woken")) >= 2
  })
  release()
  let #(taken, have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the second kill's experience",
      found: fn(frames) {
        list.count(frames, fn(frame) { frame.message_id == 0x01AC }) == 3
      },
    )
  let answers = in_order_of_the_answers(frames: taken)
  let only = fn(ids: List(Int)) {
    list.filter(answers, fn(id) { list.contains(ids, id) })
  }
  assert only([0x0111, vendor_items.message_id])
    == [0x0111, vendor_items.message_id]
    as "the buy's item is added once and the second request's window follows it: the connection's two answers to one read (no part 0 row orders them against a kill's frame)"
  assert only([0x0361, 0x035C]) == [0x0361, 0x035C, 0x035C]
    as "the objective's progress, then the quest's Achieved and its Completed: the character's own sequence (part 0 row E: the objective frames read no unit, so their place among the unit's frames is free)"
  assert only([0x01AC]) == [0x01AC, 0x01AC, 0x01AC]
    as "the three experience frames are each written once (part 0 row D: 0x1AC reads no unit)"
  assert list.all(taken, fn(frame) { frame.message_id != 0x0938 })
    as "no level rise: part 0 row C, the one order the client's result needs, does not apply"
  let gains =
    list.filter_map(taken, fn(frame) {
      case frame.message_id == 0x01AC {
        True ->
          experience_gained.decode(frame.body) |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  assert list.sort(
      list.map(gains, fn(gain) { gain.source_unit_id }),
      int.compare,
    )
    == [0, 7, 8]
    as "the experience is the quest's own (no unit), the first kill's (unit 7) and the second kill's (unit 8), each once; their order is free (part 0 row D)"
  let #(_, _) = game_client.camp_and_play(game:, have:, character_id: character)
  let assert Ok(saved) =
    pog.query(
      "select experience, (select state::int from character_quest where character_id = $1 and quest_id = 1857) from character where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use experience <- decode.field(0, decode.int)
      use state <- decode.field(1, decode.int)
      decode.success(#(experience, state))
    })
    |> pog.execute(pool)
    as "the saved character was read"
  assert saved.rows
    == [#(int.sum(list.map(gains, fn(gain) { gain.experience })), 3)]
    as "the saved experience holds all three gains and the quest is saved Completed: the completion's save did not lose the second kill"
  game_client.close(game:)
  login_support.stop(started)
}
