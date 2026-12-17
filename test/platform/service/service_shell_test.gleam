//// The service shell, proven on the hand-off rule and on the gate. Expected
//// values come from these places.
//// - The shell's contract in the doc comment of `genesis_prime/platform/service/shell`,
////   as approved on the login processes card: its first input, how callers are
////   numbered and what a stop gives.
//// - The hand-off's answers in the doc comment of `genesis_prime/platform/hand_off`.
//// - Send and Watch in the same doc comment: the address is looked up with the
////   settings' `reach`, and a watch's end comes back once as `WatchEnded` with
////   the watch's id (the watches themselves are tested in `watch_test`); a
////   target no process holds ends as the next input, after the step's effects
////   and before the mailbox is read, the step's watches in the order opened.
////   The gate answers `Opened(n)` to a caller waiting for key `n` when watch
////   `n` ends.
//// - OTP's supervisor: a permanent child is restarted when it crashes, and
////   `supervisor:which_children` answers after the supervisor has handled the
////   exit it already received.
//// Every wait is for an event, with a deadline a passing test never reaches. The
//// services read the driven clock a test makes (`driven_time`), so a timer fires
//// only when the test advances it.

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/group_registry
import genesis_prime/platform/hand_off.{
  Holder, Kept, Put, SessionKey, Take, Taken,
}
import genesis_prime/platform/login/guid
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Address, type Event, type NoAsk, type Now, type QuietServiceInput,
  type ServiceEffect, type ServiceEvent, type Step, Asked, CallerId, Connection,
  ConnectionId, Creature, CreatureNotStarted, Effects, Input, Now, OwnEffect,
  OwnEvent, Reply, Rule, Send, ServiceTimerFired, Sessions, Started, Stop,
  Stopping, TimerId, Told, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{AccountId}
import gleam/erlang/atom
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/string
import platform/service/clock_rule
import platform/service/service_shell_creature_test
import root/ask_support
import support/already_there
import support/asking_rule
import support/connection_rule_support
import support/driven_time
import support/event_wait
import support/gate_rule
import support/mailbox_support
import support/supervisor_children
import support/watched_end_support
import tools/log_capture
import tools/open_wait
import tools/owned_test

pub fn a_service_starts_under_its_supervisor_by_its_name_and_its_first_input_is_started_test() -> Nil {
  use <- owned_test.run(30_000)
  let name = process.new_name("hand_off")
  let observed = process.new_subject()
  let tree =
    ask_support.start_tree(hand_off_child(
      name:,
      shutdown_ms: 1000,
      observed: Some(observed),
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(name) as "the name is registered"
  assert supervisor_children.in_start_order(tree) == [pid]
    as "the process holding the name is the supervisor's child"
  let assert #(OwnEvent(Started), first) =
    open_wait.received(from: observed, what: "the first input the rule took")
  assert first == Effects([]) as "Started does nothing"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn an_ask_reaches_the_rule_as_asked_and_its_reply_reaches_the_asker_test() -> Nil {
  use <- owned_test.run(30_000)
  let name = process.new_name("hand_off")
  let observed = process.new_subject()
  let tree =
    ask_support.start_tree(hand_off_child(
      name:,
      shutdown_ms: 1000,
      observed: Some(observed),
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(name) as "the name is registered"
  let key = SessionKey(a_guid())
  let holder =
    Holder(
      account_id: AccountId(7),
      login_name: "login-7",
      game_account_id: a_guid(),
    )
  let replies = process.new_subject()
  assert service.call(name, Put(key:, holder:, lifetime_ms: 60_000), fn(answer) {
      process.send(replies, answer)
    })
    == Ok(service.ToService(pid))
    as "the call reached the process holding the name"
  assert open_wait.received(
      from: replies,
      what: "the rule's reply to the first ask",
    )
    == Kept
    as "the rule's reply reached the asker"
  assert service.call(name, Take(key:), fn(answer) {
      process.send(replies, answer)
    })
    == Ok(service.ToService(pid))
  assert open_wait.received(
      from: replies,
      what: "the rule's reply to the second ask",
    )
    == Taken(holder:)
    as "the second ask is answered with the holder the first one put"
  let _reason = ask_support.stop_tree(tree)
  let assert [
    #(OwnEvent(Started), _),
    #(
      OwnEvent(Asked(caller: CallerId(1), message: Put(lifetime_ms: 60_000, ..))),
      Effects([OwnEffect(Reply(CallerId(1), Kept))]),
    ),
    #(
      OwnEvent(Asked(caller: CallerId(2), message: Take(..))),
      Effects([OwnEffect(Reply(CallerId(2), Taken(..)))]),
    ),
    ..
  ] =
    already_there.drained(
      observed,
      because: "the observe hook sends inside the rule's step before its effects, and the reply to the second ask was taken",
    )
    as "the callers are numbered from 1 in the order the asks arrived"
  Nil
}

// Whole server: a real connection's ask is ended while the gate holds it, so the gate answers an asker that has gone and goes on to answer the next
pub fn a_reply_to_an_asker_that_stopped_waiting_is_dropped_and_the_process_goes_on_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let time = driven_time.new()
  let server = start_asking(gate:, time:)
  let assert Ok(pid) = process.named(gate) as "the gate runs"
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
  // The connection has sent its ask once it monitors the gate, so the gate holds
  // the asker's wait when the asker is ended. The poll is not
  // `driven_time.wait_for`: a connection in an ask is never quiet on the driven
  // clock, since the ask's deadline counts the node's time, so that wait would
  // end only at the ask's deadline.
  event_wait.until("the shell monitors the gate while it waits", fn() {
    list.contains(mailbox_support.monitored(connection), pid)
  })
  let gone = process.monitor(connection)
  process.kill(connection)
  let _reason =
    ask_support.ended(watched: gone, what: "the killed connection to end")
  assert ask_support.open_key(gate, 1) == 1
    as "the gate answered the asker that had gone, and went on to answer us"
  assert process.named(gate) == Ok(pid) as "the same process goes on"
  assert ask_support.call_gate(gate, gate_rule.Echo(3)) == gate_rule.Echoed(3)
    as "and still answers"
  ask_support.stop(server)
}

pub fn the_trees_stop_arrives_as_stopping_with_the_childs_shutdown_time_from_its_arrival_test() -> Nil {
  use <- owned_test.run(30_000)
  let name = process.new_name("hand_off")
  let shutdown_ms = 1500
  let observed = process.new_subject()
  let time = driven_time.new()
  let tree =
    ask_support.start_tree(hand_off_child(
      name:,
      shutdown_ms:,
      observed: Some(observed),
      time:,
    ))
  let assert Ok(pid) = process.named(name) as "the name is registered"
  let service = process.monitor(pid)
  let stopped = ask_support.begin_stop_tree(tree)
  assert ask_support.ended(
      watched: service,
      what: "the service to end at the stop",
    )
    == ask_support.shutdown()
    as "the service exits with the reason shutdown, never normal"
  let _reason =
    ask_support.ended(watched: stopped, what: "the stopped tree to end")
  let assert [#(OwnEvent(Started), _), #(Stopping(deadline_ms:), stop)] =
    already_there.drained(
      observed,
      because: "the shell sent every observe before it ended, and its own DOWN was taken",
    )
    as "Stopping came as the second input and the rule stopped"
  assert stop == Effects([Stop])
  assert deadline_ms == driven_time.now(time:).monotonic_ms + shutdown_ms
    as "the deadline is the shutdown time from the stop's arrival, on the service's clock, which the stop did not move"
}

// Whole server: a service whose rule crashes is restarted empty by its supervisor, and an ask a real connection makes meanwhile ends before its answer
pub fn a_crash_in_the_rule_restarts_it_empty_and_an_ask_made_meanwhile_gets_ended_before_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let time = driven_time.new()
  let server = start_asking(gate:, time:)
  let assert Ok(first) = process.named(gate) as "the gate runs"
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.open_command,
    5,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let opened = ask_support.read_record(client)
  assert opened.code == asking_rule.code_echoed
    as "key 5 is open in the gate's state"
  ask_support.command(
    client,
    asking_rule.crash_command,
    0,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let crashed = ask_support.read_record(client)
  assert crashed.code == asking_rule.code_ended_before_answer
    as "the ask the gate crashed on ends with its process"
  let restarted = ask_support.await_new_pid(name: gate, not: first)
  ask_support.command(
    client,
    asking_rule.await_command,
    5,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let assert [connection] = ask_support.connections(server)
    as "one connection process"
  // Not `driven_time.wait_for`, as in the test above: the connection is in an
  // ask counted on the node's time.
  event_wait.until("the shell monitors the restarted gate while it waits", fn() {
    list.contains(mailbox_support.monitored(connection), restarted)
  })
  assert ask_support.open_key(gate, 5) == 1
    as "the ask for key 5 waits in the restarted gate, so key 5 is not open in it: the restart began from the rule's `new`"
  let waited = ask_support.read_record(client)
  assert waited.code == asking_rule.code_opened
    as "and the waiting ask is answered when key 5 opens"
  ask_support.stop(server)
}

pub fn a_send_is_handed_to_the_receivers_address_and_one_to_a_receiver_not_running_is_dropped_test() -> Nil {
  use <- owned_test.run(30_000)
  let sent = process.new_subject()
  let running = Connection(ConnectionId(1))
  let reach =
    service.Reach(
      ..service.watch_only(locate: fn(_address) { Error(Nil) }),
      send: fn(to, message) {
        process.send(sent, #(to, message))
        case to == running {
          True -> Ok(Nil)
          False -> Error(Nil)
        }
      },
      start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
    )
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(ask_support.reaching(
      name: gate,
      shutdown_ms: 1000,
      reach:,
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(gate) as "the gate runs"
  assert ask_support.call_gate(gate, gate_rule.SendTo(running, 3))
    == gate_rule.Echoed(3)
    as "the step went on to its reply"
  assert open_wait.received(
      from: sent,
      what: "the shell's send of the rule's message to the running receiver",
    )
    == #(running, gate_rule.Echoed(3))
    as "the shell asked reach to send the rule's message to the rule's address"
  let absent = Connection(ConnectionId(2))
  assert ask_support.call_gate(gate, gate_rule.SendTo(absent, 4))
    == gate_rule.Echoed(4)
    as "a receiver that is not running drops the message and the step goes on"
  assert open_wait.received(
      from: sent,
      what: "the shell's send of the rule's message to the absent receiver",
    )
    == #(absent, gate_rule.Echoed(4))
  assert process.named(gate) == Ok(pid)
    as "the same process goes on: a dropped message is no failure"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_watched_process_that_ends_comes_back_once_as_watch_ended_with_the_watchs_id_test() -> Nil {
  use <- owned_test.run(30_000)
  let target = process.spawn_unlinked(process.sleep_forever)
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(watching(
      gate:,
      locating: Sessions,
      at: target,
      time: driven_time.new(),
    ))
  let replies = process.new_subject()
  let assert Ok(service.ToService(_)) =
    service.call(gate, gate_rule.Await(key: 1), fn(answer) {
      process.send(replies, answer)
    })
    as "the gate took the wait for key 1"
  assert ask_support.call_gate(gate, gate_rule.WatchAddress(1, Sessions))
    == gate_rule.Echoed(1)
    as "the address is found with reach's locate, which names the target"
  assert ask_support.call_gate(gate, gate_rule.Echo(0)) == gate_rule.Echoed(0)
  assert already_there.look(
      replies,
      because: "the shell answered Echo(0) after it took the wait, so a reply to the wait would have been sent before it, by the one sender",
    )
    == Error(Nil)
    as "the target runs, so the watch has not ended"
  let ended = process.monitor(target)
  process.kill(target)
  let _reason =
    ask_support.ended(watched: ended, what: "the killed target to end")
  assert open_wait.received(
      from: replies,
      what: "the rule's input for the target's end",
    )
    == gate_rule.Opened(1)
    as "the target's end reached the rule as WatchEnded(WatchId(1))"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn the_service_shell_gives_a_watch_ended_input_the_end_kind_of_the_down_test() -> Nil {
  use <- owned_test.run(60_000)
  // A rule that watches a process gets the end as the DOWN reason says: a stop its supervisor
  // asks for is `Stopped`; a kill, a crash and a target no process holds are `Crashed`.
  list.each(watched_end_support.ways(), fn(row) {
    let #(way, expected) = row
    let #(target, end) = watched_end_support.target(way)
    let gate = process.new_name("gate")
    let observed = process.new_subject()
    let tree =
      ask_support.start_tree(ask_support.observed_reaching(
        name: gate,
        shutdown_ms: 1000,
        reach: service.Reach(
          ..service.watch_only(locate: fn(address) {
            case address, way {
              Sessions, watched_end_support.Unheld -> Error(Nil)
              Sessions, _ -> Ok(target)
              _, _ -> Error(Nil)
            }
          }),
          send: fn(_to, _message) { Error(Nil) },
          start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
        ),
        into: observed,
        time: driven_time.new(),
      ))
    assert ask_support.call_gate(gate, gate_rule.WatchAddress(1, Sessions))
      == gate_rule.Echoed(1)
      as "the address is watched"
    end()
    assert the_end_seen(observed) == expected
      as { "the end of a watched process, " <> string.inspect(way) }
    // An unheld target is a process that runs on: it ends with the test's answer.
    process.kill(target)
    let _reason = ask_support.stop_tree(tree)
    Nil
  })
}

/// The end the gate's shell gave its rule for watch 1.
fn the_end_seen(
  observed: Subject(Event(ServiceEvent(gate_rule.Message, step.NoAnswer))),
) -> step.EndKind {
  case
    open_wait.received(from: observed, what: "the end of the watched process")
  {
    WatchEnded(watch: WatchId(1), end:) -> end
    _ -> the_end_seen(observed)
  }
}

pub fn a_watch_ended_input_still_records_as_kind_watch_ended_test() -> Nil {
  use <- owned_test.run(5000)
  // The recording keeps the kind of an input, not its fields, so a recording made before the
  // end kind existed replays and one made after it reads the same.
  list.each([step.Crashed, step.Stopped], fn(end) {
    assert service_shell.input_kind(WatchEnded(watch: WatchId(1), end:))
      == wire_recording.WatchEnded
  })
}

pub fn a_watch_of_a_target_no_process_holds_ends_as_the_next_input_before_a_message_already_queued_test() -> Nil {
  use <- owned_test.run(30_000)
  assert inputs_when_queued(
      first: gate_rule.WatchAddress(1, Sessions),
      then: gate_rule.Echo(2),
    )
    == [
      OwnEvent(Started),
      OwnEvent(Asked(
        caller: CallerId(1),
        message: gate_rule.WatchAddress(1, Sessions),
      )),
      WatchEnded(watch: WatchId(1), end: step.Crashed),
      OwnEvent(Asked(caller: CallerId(2), message: gate_rule.Echo(2))),
    ]
    as "the rule's inputs are X, then the end of X's watch, then Y: the end is the next input after the step, before the mailbox is read"
}

pub fn two_watches_of_targets_no_process_holds_end_in_the_order_opened_before_the_next_mailbox_input_test() -> Nil {
  use <- owned_test.run(30_000)
  assert inputs_when_queued(
      first: gate_rule.WatchEach([1, 2], Sessions),
      then: gate_rule.Echo(3),
    )
    == [
      OwnEvent(Started),
      OwnEvent(Asked(
        caller: CallerId(1),
        message: gate_rule.WatchEach([1, 2], Sessions),
      )),
      WatchEnded(watch: WatchId(1), end: step.Crashed),
      WatchEnded(watch: WatchId(2), end: step.Crashed),
      OwnEvent(Asked(caller: CallerId(2), message: gate_rule.Echo(3))),
    ]
    as "one step's two watches end in the order opened, both before Y"
}

pub fn a_service_step_of_stop_then_reply_still_answers_the_caller_before_the_process_ends_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(ask_support.gate(
      name: gate,
      shutdown_ms: 1000,
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(gate) as "the gate runs"
  let service = process.monitor(pid)
  let replies = process.new_subject()
  let assert Ok(service.ToService(_)) =
    service.call(gate, gate_rule.StopThenReply, fn(answer) {
      process.send(replies, answer)
    })
    as "the gate took the ask"
  assert open_wait.received(
      from: replies,
      what: "the reply carried out after Stop",
    )
    == gate_rule.Echoed(9)
    as "the reply after Stop was carried out"
  assert ask_support.ended(
      watched: service,
      what: "the service to end at the stop",
    )
    == ask_support.shutdown()
    as "and then the process ended with the reason shutdown"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_message_no_selector_takes_is_dropped_and_logged_by_its_kind_and_the_service_goes_on_test() -> Nil {
  use <- owned_test.run(30_000)
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(ask_support.gate(
      name: gate,
      shutdown_ms: 1000,
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(gate) as "the gate runs"
  let lines = process.new_subject()
  let capture = log_capture.start(from: pid, into: lines)
  mailbox_support.send_raw(
    pid,
    #(atom.create("stray_message"), <<
      "a-fake-session-key":utf8,
    >>),
  )
  let #(level, text) =
    open_wait.received(from: lines, what: "the log line of the stray message")
  log_capture.stop(capture)
  assert level == "warning" as "a message nobody takes is a warning"
  assert string.contains(text, "stray_message")
    as "the line names the message's kind, its tag"
  assert !string.contains(text, "a-fake-session-key")
    as "and never its contents, which could hold a secret"
  assert mailbox_support.tagged(
      mailbox_support.settled(pid),
      atom.create("stray_message"),
    )
    == 0
    as "the message was taken from the mailbox"
  assert ask_support.call_gate(gate:, message: gate_rule.Echo(3))
    == gate_rule.Echoed(3)
    as "and the service goes on"
  let _reason = ask_support.stop_tree(tree)
  Nil
}

// ---- helpers ----

/// The inputs a gate takes when `first` and then `second` are queued behind
/// its suspended shell and it is resumed. The gate finds no process at any
/// address, so a watch of one is a watch of an address no process holds. They
/// are read as the gate's shell takes them, without the stop that ends it.
fn inputs_when_queued(
  first first: gate_rule.Message,
  then second: gate_rule.Message,
) -> List(Event(ServiceEvent(gate_rule.Message, step.NoAnswer))) {
  let gate = process.new_name("gate")
  let observed = process.new_subject()
  let tree =
    ask_support.start_tree(ask_support.observed_gate(
      name: gate,
      shutdown_ms: 1000,
      into: observed,
      time: driven_time.new(),
    ))
  let assert Ok(pid) = process.named(gate) as "the gate runs"
  let replies = process.new_subject()
  ask_support.while_suspended(pid, fn() {
    let assert Ok(service.ToService(_)) =
      service.call(gate, first, fn(_answer) { Nil })
      as "the gate took the first message"
    let assert Ok(service.ToService(_)) =
      service.call(gate, second, fn(answer) { process.send(replies, answer) })
      as "the gate took the second message"
    Nil
  })
  let _answer =
    open_wait.received(from: replies, what: "the answer to the second message")
  let _reason = ask_support.stop_tree(tree)
  let seen =
    already_there.drained(
      observed,
      because: "the observe hook sends before the step's effects, and the reply to the second message was taken",
    )
  list.filter(seen, fn(event) {
    case event {
      Stopping(..) -> False
      OwnEvent(..) | WatchEnded(..) -> True
    }
  })
}

/// The gate as a child whose `locate` finds `target` at `locating` and no
/// process at any other address.
fn watching(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  locating locating: Address,
  at target: process.Pid,
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  ask_support.reaching(
    name: gate,
    shutdown_ms: 1000,
    reach: service.Reach(
      ..service.watch_only(locate: fn(address) {
        case address == locating {
          True -> Ok(target)
          False -> Error(Nil)
        }
      }),
      send: fn(_to, _message) { Error(Nil) },
      start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
    ),
    time:,
  )
}

/// A listener whose connections run the asking rule against the gate `gate`,
/// which runs beside them on the driven clock `time`.
fn start_asking(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  time time: driven_time.Time,
) -> ask_support.Server {
  ask_support.start_on(
    time:,
    rule: asking_rule.rule(),
    directory: ask_support.directory(
      gate:,
      store: None,
      sent: ask_support.unreported,
    ),
    with: fn(builder) {
      supervisor.add(
        builder,
        ask_support.gate(name: gate, shutdown_ms: 1000, time:),
      )
    },
  )
}

fn hand_off_child(
  name name: process.Name(service.Call(hand_off.Message, hand_off.Answer)),
  shutdown_ms shutdown_ms: Int,
  observed observed: Option(
    Subject(
      #(
        Event(ServiceEvent(hand_off.Message, step.NoAnswer)),
        Step(NoAsk, ServiceEffect(hand_off.Answer)),
      ),
    ),
  ),
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  let rule = hand_off.rule()
  service_shell.supervised(
    name:,
    settings: service_shell.Settings(
      directory: service.no_asks,
      rule: case observed {
        Some(observed) ->
          Rule(..rule, step: fn(state, input) {
            let #(state, taken) = rule.step(state, input)
            process.send(observed, #(input.event, taken))
            #(state, taken)
          })
        None -> rule
      },
      reach: service.watch_only(locate: fn(_address) { Error(Nil) }),
      shutdown_ms:,
      found_at: None,
      time: driven_time.service_time(time),
    ),
  )
}

fn a_guid() -> guid.Guid {
  let assert Ok(guid) =
    guid.from_wire(<<1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16>>)
    as "sixteen bytes are a GUID"
  guid
}

// ---- a service with no name ----

/// The hand-off's settings with no name, for a service found by its subject, on
/// the driven clock `time`.
fn unnamed_hand_off(
  time time: driven_time.Time,
) -> service_shell.Settings(
  Nil,
  hand_off.State,
  step.NoAsk,
  hand_off.Message,
  step.NoAnswer,
  hand_off.Answer,
) {
  service_shell.Settings(
    directory: service.no_asks,
    rule: hand_off.rule(),
    reach: service.watch_only(locate: fn(_address) { Error(Nil) }),
    shutdown_ms: 1000,
    found_at: None,
    time: driven_time.service_time(time),
  )
}

pub fn an_unnamed_service_is_asked_through_the_subject_its_start_returns_and_says_where_it_went_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(started) =
    service_shell.start_unnamed(unnamed_hand_off(time: driven_time.new()))
    as "an unnamed service starts as a child of the process that runs the start"
  let key = SessionKey(a_guid())
  let holder =
    Holder(
      account_id: AccountId(7),
      login_name: "login-7",
      game_account_id: a_guid(),
    )
  let #(sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(
        started.data,
        Put(key:, holder:, lifetime_ms: 60_000),
        reply,
      )
    })
  assert sent == service.ToService(started.pid)
    as "the asker is told the service's own process, which it monitors"
  assert answer == Kept as "the rule's reply reached the asker"
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(started.data, Take(key:), reply)
    })
  assert answer == Taken(holder:)
    as "the second ask is answered by the same service"
}

pub fn a_message_to_an_unnamed_service_that_ended_is_dropped_and_its_pid_is_still_reported_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(started) =
    service_shell.start_unnamed(unnamed_hand_off(time: driven_time.new()))
    as "an unnamed service starts"
  process.unlink(started.pid)
  let ended = process.monitor(started.pid)
  process.kill(started.pid)
  let _reason =
    ask_support.ended(watched: ended, what: "the killed service to end")
  assert service.call_subject(
      started.data,
      Take(key: SessionKey(a_guid())),
      fn(_answer) { Nil },
    )
    == Ok(service.ToService(started.pid))
    as "no process holds the subject, and the asker's monitor of the pid it is told gives EndedBeforeAnswer"
}

// ---- a service found at an address ----

pub fn a_service_found_at_an_address_is_found_there_when_its_first_step_sends_test() -> Nil {
  use <- owned_test.run(30_000)
  let scope = group_registry.new(label: "found_at")
  let tree = ask_support.start_tree(group_registry.supervised(scope:))
  let address =
    Creature(
      map: MapId(world_id: 1387, instance: 0),
      incarnation: 1,
      unit_id: 5,
      life: 2,
    )
  // The send of the first step's message hands the test the sender and waits
  // for the test's lookup, so the lookup is made while that step is carried out.
  let sent = process.new_subject()
  let settings =
    service_shell.Settings(
      directory: service.no_asks,
      rule: Rule(
        name: "found at",
        settings: Nil,
        new: fn(_settings) { Nil },
        step: fn(state, input) {
          case input.event {
            OwnEvent(Started) -> #(
              state,
              Effects([OwnEffect(Send(to: Sessions, message: Nil))]),
            )
            OwnEvent(ServiceTimerFired(..))
            | OwnEvent(CreatureNotStarted(..))
            | OwnEvent(step.UnitNotStarted(..))
            | OwnEvent(step.UnitStarted(..))
            | OwnEvent(Asked(..))
            | OwnEvent(Told(..))
            | OwnEvent(step.ServiceAnswered(..))
            | WatchEnded(..)
            | Stopping(..) -> #(state, Effects([]))
          }
        },
      ),
      reach: service.Reach(
        ..service.watch_only(locate: fn(_address) { Error(Nil) }),
        send: fn(_to, _message) {
          let looked = process.new_subject()
          process.send(sent, #(process.self(), looked))
          let Nil =
            open_wait.received(from: looked, what: "the lookup of the service")
          Ok(Nil)
        },
        start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
      ),
      shutdown_ms: 1000,
      found_at: Some(service_shell.FoundAt(scope:, address:)),
      time: driven_time.service_time(driven_time.new()),
    )
  let _starter =
    process.spawn(fn() {
      let assert Ok(_started) = service_shell.start_unnamed(settings)
        as "the service starts"
      process.sleep_forever()
    })
  let #(service, looked) =
    open_wait.received(from: sent, what: "the message of the first step")
  assert group_registry.find(scope:, group: address) == Ok(service)
    as "the service is found at its address when its first step sends"
  process.send(looked, Nil)
  let _reason = ask_support.stop_tree(tree)
  Nil
}

// ---- the clock and the timers a service is given ----

/// What a service of the clock rule is asked, and what it answers with.
pub type Clocked =
  QuietServiceInput(clock_rule.Command)

/// A service of the clock rule that takes its time from `time`, tells `sink` each
/// input it takes that is not an ask, finds a creature's address at `target` and
/// no other, and starts no creature.
pub fn clocked(
  time time: service_shell.ServiceTime,
  sink sink: Subject(Clocked),
  target target: Pid,
) -> Subject(service.Call(clock_rule.Command, Clocked)) {
  let assert Ok(started) =
    service_shell.start_unnamed(service_shell.Settings(
      directory: service.no_asks,
      rule: Rule(
        name: "clock",
        settings: Nil,
        new: connection_rule_support.new_keeping_nothing,
        step: clock_rule.step,
      ),
      reach: service.Reach(
        ..service.watch_only(locate: fn(address) {
          case address == service_shell_creature_test.a_creatures_address() {
            True -> Ok(target)
            False -> Error(Nil)
          }
        }),
        send: fn(_to, message) {
          process.send(sink, message)
          Ok(Nil)
        },
        start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
      ),
      shutdown_ms: 1000,
      found_at: None,
      time:,
    ))
    as "the service of the clock rule starts"
  started.data
}

/// The next input the service told the test of, waited for without a limit of its
/// own.
pub fn took(sink: Subject(Clocked), what what: String) -> Clocked {
  open_wait.received(from: sink, what: what)
}

/// Asks the service and waits for its answer, which is the ask as the service took
/// it, after its command was carried out.
fn asked(
  service: Subject(service.Call(clock_rule.Command, Clocked)),
  command command: clock_rule.Command,
) -> Clocked {
  let answers = process.new_subject()
  let assert Ok(_sent) =
    service.call_subject(service, command, fn(answer) {
      process.send(answers, answer)
    })
    as "the ask reached the service"
  open_wait.received(from: answers, what: "the service to answer")
}

/// A clock that always reads this: no real clock does.
const the_clocks_now = Now(monotonic_ms: 4242, filetime: 133_000_000_000_000_000)

pub fn a_service_given_a_time_takes_each_inputs_now_from_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let sink = process.new_subject()
  let target = process.spawn_unlinked(process.sleep_forever)
  // Its timers are a driven clock's, which the test advances to fire a timer of
  // 0 ms.
  let driven = driven_time.new()
  let time =
    service_shell.ServiceTime(
      ..driven_time.service_time(driven),
      clock: fn(_taking) { the_clocks_now },
    )
  let service = clocked(time:, sink:, target:)
  let assert Ok(pid) = process.subject_owner(service)
  process.unlink(pid)
  assert took(sink, what: "the first input")
    == Input(now: the_clocks_now, event: OwnEvent(Started))
    as "the first input's Now is the given clock's"
  assert asked(service, command: clock_rule.Report)
    == Input(
      now: the_clocks_now,
      event: OwnEvent(Asked(caller: CallerId(1), message: clock_rule.Report)),
    )
    as "an ask's Now is the given clock's"
  let assert Ok(_sent) = service.tell_subject(service, clock_rule.Report)
  assert took(sink, what: "the tell")
    == Input(
      now: the_clocks_now,
      event: OwnEvent(Told(message: clock_rule.Report)),
    )
    as "a tell's Now is the given clock's"
  let _answer =
    asked(service, command: clock_rule.StartTimer(timer: 1, after_ms: 0))
  driven_time.advance(time: driven, ms: 0)
  assert took(sink, what: "the timer's firing")
    == Input(
      now: the_clocks_now,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(1))),
    )
    as "a timer firing's Now is the given clock's"
  let _answer =
    asked(
      service,
      command: clock_rule.StartCreatureAs(
        watch: 5,
        creature: service_shell_creature_test.a_creature(),
      ),
    )
  let Input(now:, event:) = took(sink, what: "the creature that did not start")
  let assert OwnEvent(CreatureNotStarted(watch: WatchId(5), ..)) = event
    as "the creature that did not start comes back as the next input"
  assert now == the_clocks_now
    as "the Now of a creature that did not start is the given clock's"
  let _answer =
    asked(service, command: clock_rule.WatchAddress(watch: 6, target: Sessions))
  assert took(sink, what: "the end of a watch of no process")
    == Input(
      now: the_clocks_now,
      event: WatchEnded(watch: WatchId(6), end: step.Crashed),
    )
    as "the Now of a watch that found no process is the given clock's"
  let _answer =
    asked(
      service,
      command: clock_rule.WatchAddress(
        watch: 7,
        target: service_shell_creature_test.a_creatures_address(),
      ),
    )
  process.kill(target)
  assert took(sink, what: "the end of a watched process")
    == Input(
      now: the_clocks_now,
      event: WatchEnded(watch: WatchId(7), end: step.Crashed),
    )
    as "the Now of the end of a watched process is the given clock's"
  process.send_abnormal_exit(pid, runtime.Shutdown)
  let Input(now:, event:) = took(sink, what: "the stop")
  let assert Stopping(..) = event as "the parent's exit comes as Stopping"
  assert now == the_clocks_now as "the Now of the stop is the given clock's"
}

pub fn a_service_timer_fires_only_when_its_time_has_come_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let sink = process.new_subject()
  let service =
    clocked(time: driven_time.service_time(time), sink:, target: process.self())
  let _first = took(sink, what: "the first input")
  let Input(now: started_at, ..) =
    asked(service, command: clock_rule.StartTimer(timer: 1, after_ms: 1000))
  driven_time.advance(time:, ms: 999)
  assert already_there.drained(
      sink,
      because: "the advance(999) barrier settled the shell, which sent every input to the sink before its reply",
    )
    == []
    as "a timer started for 1000 ms has not fired at 999 ms"
  driven_time.advance(time:, ms: 1)
  let assert [Input(now:, event: OwnEvent(ServiceTimerFired(TimerId(1))))] =
    already_there.drained(
      sink,
      because: "the advance(1) barrier settled the shell, which sent every input to the sink before its reply",
    )
    as "the timer fired once at 1000 ms"
  assert now.monotonic_ms == started_at.monotonic_ms + 1000
    as "the firing's Now is the time the timer was due"
}

pub fn a_cancelled_service_timer_never_fires_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let sink = process.new_subject()
  let service =
    clocked(time: driven_time.service_time(time), sink:, target: process.self())
  let _first = took(sink, what: "the first input")
  let _answer =
    asked(service, command: clock_rule.StartTimer(timer: 1, after_ms: 1000))
  let _answer =
    asked(service, command: clock_rule.StartTimer(timer: 2, after_ms: 1000))
  let _answer = asked(service, command: clock_rule.CancelTimer(timer: 1))
  driven_time.advance(time:, ms: 2000)
  let assert [Input(event: OwnEvent(ServiceTimerFired(TimerId(2))), ..)] =
    already_there.drained(
      sink,
      because: "the advance(2000) barrier settled the shell, which sent every input to the sink before its reply",
    )
    as "only the timer that was not cancelled fired, once"
  Nil
}

// ---- the kind of each input, and a shell of a player ----

pub fn the_clock_of_a_service_is_told_the_kind_of_each_input_test() -> Nil {
  use <- owned_test.run(30_000)
  // The kinds `script.Clock` documents: the first input of a process is its own start
  // (`Accepted`), a message from another process is `Woken`, a timer is `TimerFired` with its
  // number, the end of a watch is `WatchEnded`, and the stop is `Stopping`; an ask's outcome
  // is `Answered` with how it ended; a start's outcome is `Woken` (the supervisor told it).
  let events = [
    #(OwnEvent(Started), wire_recording.Accepted),
    #(
      OwnEvent(Asked(caller: CallerId(1), message: clock_rule.Report)),
      wire_recording.Woken,
    ),
    #(OwnEvent(Told(message: clock_rule.Report)), wire_recording.Woken),
    #(
      OwnEvent(ServiceTimerFired(timer: TimerId(3))),
      wire_recording.TimerFired(timer: 3),
    ),
    #(
      OwnEvent(CreatureNotStarted(watch: WatchId(1), reason: "no")),
      wire_recording.Woken,
    ),
    #(OwnEvent(step.UnitStarted(watch: WatchId(1))), wire_recording.Woken),
    #(
      OwnEvent(step.UnitNotStarted(watch: WatchId(1), reason: "no")),
      wire_recording.Woken,
    ),
    #(
      OwnEvent(step.ServiceAnswered(
        ask: step.AskId(1),
        outcome: step.NotRunning,
      )),
      wire_recording.Answered(outcome: wire_recording.NotRunning),
    ),
    #(
      OwnEvent(step.ServiceAnswered(
        ask: step.AskId(1),
        outcome: step.Answer(Nil),
      )),
      wire_recording.Answered(outcome: wire_recording.Answer),
    ),
    #(
      WatchEnded(watch: WatchId(1), end: step.Crashed),
      wire_recording.WatchEnded,
    ),
    #(Stopping(deadline_ms: 5), wire_recording.Stopping),
  ]
  list.each(events, fn(row) {
    assert service_shell.input_kind(row.0) == row.1
  })
  // And the shell tells its clock that kind at each call.
  let kinds = process.new_subject()
  let target = process.spawn_unlinked(process.sleep_forever)
  let driven = driven_time.new()
  let time =
    service_shell.ServiceTime(
      ..driven_time.service_time(driven),
      clock: fn(taking) {
        process.send(kinds, taking)
        the_clocks_now
      },
    )
  let sink = process.new_subject()
  let service = clocked(time:, sink:, target:)
  let assert Ok(pid) = process.subject_owner(service)
  process.unlink(pid)
  let _first = took(sink, what: "the first input")
  let _answer = asked(service, command: clock_rule.Report)
  let assert Ok(_sent) = service.tell_subject(service, clock_rule.Report)
  let _told = took(sink, what: "the tell")
  let _answer =
    asked(service, command: clock_rule.StartTimer(timer: 1, after_ms: 0))
  driven_time.advance(time: driven, ms: 0)
  let _fired = took(sink, what: "the timer's firing")
  let _answer =
    asked(
      service,
      command: clock_rule.StartCreatureAs(
        watch: 5,
        creature: service_shell_creature_test.a_creature(),
      ),
    )
  let _unstarted = took(sink, what: "the creature that did not start")
  let _answer =
    asked(service, command: clock_rule.WatchAddress(watch: 6, target: Sessions))
  let _ended = took(sink, what: "the end of a watch of no process")
  process.send_abnormal_exit(pid, runtime.Shutdown)
  let _stopped = took(sink, what: "the stop")
  assert already_there.drained(
      kinds,
      because: "the shell's clock hook sends kinds before the input reaches the sink, and the stop input was taken from the sink",
    )
    == [
      wire_recording.Accepted,
      wire_recording.Woken,
      wire_recording.Woken,
      wire_recording.Woken,
      wire_recording.TimerFired(timer: 1),
      wire_recording.Woken,
      wire_recording.Woken,
      wire_recording.Woken,
      wire_recording.WatchEnded,
      wire_recording.Stopping,
    ]
    as "the clock was told each input's kind: start, ask, tell, ask, timer, ask, creature not started, ask, watch end, stop"
}

/// What a shell's time hooks were called with, in the order of the calls.
type Hook {
  Caused(stamp: Now)
  Dispatched
  Finished
}

pub fn a_message_between_a_players_shells_carries_the_stamp_and_the_receiver_takes_the_time_the_script_gives_test() -> Nil {
  use <- owned_test.run(30_000)
  let hooks = process.new_subject()
  let stamp = Now(monotonic_ms: 7, filetime: 700)
  let given = Now(monotonic_ms: 9, filetime: 900)
  let target = process.spawn_unlinked(process.sleep_forever)
  let time =
    service_shell.ServiceTime(
      ..driven_time.service_time(driven_time.new()),
      caused: fn(stamped) {
        process.send(hooks, Caused(stamp: stamped))
        given
      },
      dispatched: fn() { process.send(hooks, Dispatched) },
      finished: fn() { process.send(hooks, Finished) },
    )
  let sink = process.new_subject()
  let service = clocked(time:, sink:, target:)
  let assert Ok(pid) = process.subject_owner(service)
  process.unlink(pid)
  let _first = took(sink, what: "the first input")
  assert open_wait.received(from: hooks, what: "the first step's end")
    == Finished
    as "a step's end is told to the script as finished"
  process.send(
    service,
    service.TellStamped(
      message: clock_rule.SendToConnection(connection: 5),
      stamp:,
    ),
  )
  let _sent = took(sink, what: "the message the step sent")
  let Input(now:, event:) = took(sink, what: "the stamped tell")
  assert event == OwnEvent(Told(message: clock_rule.SendToConnection(5)))
  assert now == given
    as "the input a stamped tell caused is taken at the time the script gives the stamp"
  assert [
      open_wait.received(from: hooks, what: "the stamped take"),
      open_wait.received(from: hooks, what: "the send to the connection"),
      open_wait.received(from: hooks, what: "the step's end"),
    ]
    == [Caused(stamp:), Dispatched, Finished]
    as "the shell took the stamp, then counted the message it sent a peer, then ended its step"
}
