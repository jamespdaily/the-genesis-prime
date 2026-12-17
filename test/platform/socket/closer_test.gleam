//// What the closer says when it cannot close a listener
//// (`genesis_prime/platform/socket/closer`). The expected sentence is the closer's
//// own contract in its doc comment: a listener that cannot be closed is logged
//// as a warning with the reason Ranch gave, and the "every listener" line is
//// not logged; Ranch has no listener under a name no listener holds
//// (`ranch_server`'s table has no entry for it). A listener closed to new
//// connections has closed its listening socket; the tests read that socket,
//// never the system's answer to a connect to its freed port, which any other
//// listener on the machine can take.

import genesis_prime/platform/socket/closer
import gleam/erlang/process
import gleam/list
import gleam/otp/static_supervisor as supervisor
import gleam/string
import root/ask_support
import support/already_there
import support/asking_rule
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/supervisor_children
import tools/log_capture
import tools/owned_test
import unitest

// Whole server: the closer closes real Ranch listeners and logs what it could not close, which only a listener holds
pub fn a_listener_the_closer_cannot_close_is_logged_as_a_warning_with_the_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let nobody = process.new_name("no_listener")
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let server =
    ask_support.start_on(
      time: driven_time.new(),
      rule: asking_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { supervisor.add(builder, closer.supervised([nobody])) },
    )
  let assert [closer_pid, _listener] =
    supervisor_children.in_start_order(server.supervisor)
    as "the tree holds the closer, then its own listener"
  let closer_ended = process.monitor(closer_pid)
  ask_support.stop(server)
  let _reason =
    ask_support.ended(watched: closer_ended, what: "the closer to end")
  log_capture.stop(capture)
  let closed =
    already_there.drained(
      lines,
      because: "the closer logs in its own process before it ends, and its own DOWN was taken",
    )
    |> list.filter(fn(line) { string.contains(line.1, "listener") })
    |> list.map(fn(line) { #(line.0, line.1) })
  assert list.contains(closed, #(
    "warning",
    "a listener could not be closed to new connections: no listener runs under the name",
  ))
    as "the closer names why: Ranch has no listener under the name"
  assert !list.contains(closed, #(
    "info",
    "every listener stopped accepting new connections",
  ))
    as "and does not say every listener closed"
}

// Whole server: the closer closes real Ranch listeners and logs what it could not close, which only a listener holds
pub fn a_listener_whose_supervisor_ends_while_the_close_waits_does_not_stop_the_closer_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let time = driven_time.new()
  let first = ask_support.started_listener(time:)
  let second = ask_support.started_listener(time:)
  let second_sockets = ask_support.listening_sockets_of(second.name)
  assert list.length(second_sockets) == 1
    as "the second listener holds one listening socket before the closer runs"
  let assert [embedded] = supervisor_children.in_start_order(first.supervisor)
    as "the first listener's tree holds Ranch's embedded supervisor"
  let assert [_proxy, first_supervisor] =
    supervisor_children.in_start_order(embedded)
    as "which holds Ranch's server proxy and the listener's own supervisor"
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let closing =
    ask_support.start_on(
      time:,
      rule: asking_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) {
        supervisor.add(builder, closer.supervised([first.name, second.name]))
      },
    )
  let assert [closer, _listener] =
    supervisor_children.in_start_order(closing.supervisor)
    as "the closing tree holds the closer, then its own listener"
  // The first listener's supervisor takes no call, so the closer's call to it
  // waits, and the supervisor then ends while the call waits (an exit with the
  // reason `killed`, which the caller of a call sees as `{killed, {gen_server,
  // call, ...}}`).
  let closer_ended = process.monitor(closer)
  let assert True = ask_support.suspend_process(first_supervisor)
    as "the listener's supervisor was suspended"
  let stopping = ask_support.begin_stop_tree(closing.supervisor)
  event_wait.until("the closer's call waits at the listener's supervisor", fn() {
    mailbox_support.call_waiting_from(pid: first_supervisor, caller: closer)
  })
  process.kill(first_supervisor)
  assert ask_support.ended(
      watched: stopping,
      what: "the closing tree to stop as a stop ends it",
    )
    == ask_support.shutdown()
    as "the closing tree stopped as a stop ends it"
  let _reason =
    ask_support.ended(watched: closer_ended, what: "the closer to end")
  log_capture.stop(capture)
  assert ask_support.listening_sockets_of(second.name) == []
    as "the listener after the one that ended holds no listening socket"
  assert list.all(second_sockets, fn(socket) { !ask_support.is_open(socket) })
    as "the listener after the one that ended was closed to new connections: its socket is closed"
  let closed =
    already_there.drained(
      lines,
      because: "the closer logs in its own process before it ends, and its own DOWN was taken",
    )
    |> list.filter(fn(line) { string.contains(line.1, "listener") })
    |> list.map(fn(line) { #(line.0, line.1) })
  assert list.contains(closed, #(
    "warning",
    "a listener could not be closed to new connections: no listener runs under the name",
  ))
    as "the listener that ended is one that is not running"
  ask_support.stop(second)
}
