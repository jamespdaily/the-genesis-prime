//// Starting a child of a named factory supervisor (`service.start_child`), the
//// asker's way into the store. Expected values come from OTP: `supervisor:
//// start_child/2` is a `gen_server:call` with no timeout, which exits the
//// caller with `{noproc, {gen_server, call, _}}` when no process holds the
//// name, and with `{shutdown, {gen_server, call, _}}` when the supervisor
//// ends, with the reason `shutdown`, while the call waits in its mailbox, as
//// it does for a call made while the supervisor stops its children. Both mean
//// the supervisor is not running, which `start_child` answers
//// `SupervisorNotRunning`. A supervisor that runs and whose child's start
//// reports a failure gives that failure, as `factory_supervisor.start_child`
//// returns it (`ChildNotStarted`).

import genesis_prime/platform/service/service
import genesis_prime/platform/step/runtime.{Shutdown}
import gleam/dynamic
import gleam/erlang/atom
import gleam/erlang/process.{type Pid, type Subject}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import gleam/string
import root/ask_support
import support/already_there
import support/event_wait
import support/mailbox_support
import tools/log_capture
import tools/open_wait
import tools/owned_test

/// What the held child sends when its supervisor has asked it to stop: the
/// subject that lets it end.
type Held =
  Subject(Subject(Nil))

/// A named factory supervisor of children that trap exits, and when asked to
/// stop hand `held` the subject that lets them end.
fn start_supervisor(
  name name: process.Name(factory_supervisor.Message(Held, Nil)),
) -> Pid {
  let assert Ok(started) =
    factory_supervisor.worker_child(fn(held: Held) {
      let ready = process.new_subject()
      let pid =
        process.spawn(fn() {
          process.trap_exits(True)
          process.send(ready, Nil)
          let _exit =
            process.new_selector()
            |> process.select_trapped_exits(fn(exit) { exit })
            |> process.selector_receive_forever
          let release = process.new_subject()
          process.send(held, release)
          let Nil =
            open_wait.received(
              from: release,
              what: "the test to let the child end",
            )
          runtime.exit_now(Shutdown)
        })
      // The child is started once it traps exits: the stop the supervisor
      // sends it is then a message it answers, and no exit signal ends it first.
      let Nil = open_wait.received(from: ready, what: "the child to trap exits")
      Ok(actor.Started(pid:, data: Nil))
    })
    |> factory_supervisor.named(name)
    |> factory_supervisor.restart_strategy(supervision.Temporary)
    |> factory_supervisor.restart_tolerance(intensity: 1, period: 5)
    |> factory_supervisor.timeout(ms: 30_000)
    |> factory_supervisor.start
    as "the supervisor started"
  // Its stop is the test's to watch: it must not take the test with it.
  process.unlink(started.pid)
  started.pid
}

pub fn a_name_no_process_holds_is_a_supervisor_that_is_not_running_test() -> Nil {
  use <- owned_test.run(10_000)
  let name = process.new_name("nobody")
  assert service.start_child(supervisor: name, argument: process.new_subject())
    == Error(service.SupervisorNotRunning)
}

pub fn a_child_whose_start_fails_gives_the_reason_its_start_reported_test() -> Nil {
  use <- owned_test.run(10_000)
  let name = process.new_name("failing_children")
  let assert Ok(started) =
    factory_supervisor.worker_child(fn(_argument: Nil) {
      Error(actor.InitFailed("no room"))
    })
    |> factory_supervisor.named(name)
    |> factory_supervisor.restart_strategy(supervision.Temporary)
    |> factory_supervisor.restart_tolerance(intensity: 1, period: 5)
    |> factory_supervisor.start
    as "the supervisor started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  assert service.start_child(supervisor: name, argument: Nil)
    == Error(service.ChildNotStarted(actor.InitFailed("no room")))
    as "the supervisor runs, and the child's start said InitFailed(\"no room\"), which factory_supervisor.start_child gives as it is"
}

pub fn an_asker_of_a_child_that_does_not_start_logs_the_reason_and_one_of_a_supervisor_not_running_logs_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let name = process.new_name("failing_children")
  let assert Ok(started) =
    factory_supervisor.worker_child(fn(_argument: Nil) {
      Error(actor.InitFailed("no room"))
    })
    |> factory_supervisor.named(name)
    |> factory_supervisor.restart_strategy(supervision.Temporary)
    |> factory_supervisor.restart_tolerance(intensity: 1, period: 5)
    |> factory_supervisor.start
    as "the supervisor started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let lines = process.new_subject()
  let capture = log_capture.start(from: process.self(), into: lines)
  assert service.sent_to_worker(service.start_child(
      supervisor: name,
      argument: Nil,
    ))
    == Error(Nil)
    as "the asker's directory gives no process for a child that did not start"
  let #(level, text) =
    open_wait.received(from: lines, what: "the log line of the failed start")
  assert level == "warning" as "an outside failure the server went on from"
  assert string.contains(text, "no room")
    as "the reason the child's start gave is in the line"
  let nobody = process.new_name("nobody")
  assert service.sent_to_worker(service.start_child(
      supervisor: nobody,
      argument: Nil,
    ))
    == Error(Nil)
  log_capture.stop(capture)
  assert already_there.look(
      lines,
      because: "the capture is of this process, start_child ran in it and the logger sends in line; stop orders nothing",
    )
    == Error(Nil)
    as "a supervisor that is not running logs nothing: it is stopping or restarting, and says so itself"
}

pub fn a_child_that_exits_while_it_starts_with_a_structured_reason_is_logged_with_the_reason_in_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let name = process.new_name("exiting_children")
  let reason =
    dynamic.array([atom.to_dynamic(atom.create("boom")), dynamic.int(7)])
  let assert Ok(started) =
    factory_supervisor.worker_child(fn(_argument: Nil) {
      Error(actor.InitExited(process.Abnormal(reason)))
    })
    |> factory_supervisor.named(name)
    |> factory_supervisor.restart_strategy(supervision.Temporary)
    |> factory_supervisor.restart_tolerance(intensity: 1, period: 5)
    |> factory_supervisor.start
    as "the supervisor started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let lines = process.new_subject()
  let capture = log_capture.start(from: process.self(), into: lines)
  assert service.sent_to_worker(service.start_child(
      supervisor: name,
      argument: Nil,
    ))
    == Error(Nil)
    as "the asker's directory gives no process for a child that did not start"
  let #(level, text) =
    open_wait.received(from: lines, what: "the log line of the failed start")
  log_capture.stop(capture)
  assert level == "warning" as "an outside failure the server went on from"
  assert string.contains(text, "{boom,7}")
    as "the exit reason is Erlang's own term {boom, 7}, so the line says what ended the child and not only that it was a tuple"
}

/// OTP's `gen_server:call` ends a caller whose callee is killed with
/// `{killed, {gen_server, call, Arguments}}`, whose arguments hold the child's argument, and the
/// caller's crash report prints that reason.
pub fn a_caller_whose_supervisor_is_killed_ends_without_the_argument_in_its_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  let secret = "hunter2"
  let name = process.new_name("killed_supervisor")
  // It takes no call: it holds the supervisor's name and waits for ever.
  let ready = process.new_subject()
  let supervisor =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) = process.register(process.self(), name)
        as "the name is free"
      process.send(ready, Nil)
      process.sleep_forever()
    })
  ask_support.guard(supervisor)
  let Nil =
    open_wait.received(from: ready, what: "the supervisor's name to be held")
  let caller =
    process.spawn_unlinked(fn() {
      let _never: Result(actor.Started(Nil), service.StartChildError) =
        service.start_child(supervisor: name, argument: secret)
      Nil
    })
  let watched = process.monitor(caller)
  event_wait.until("the caller's call waits at the supervisor", fn() {
    mailbox_support.call_waiting_from(pid: supervisor, caller:)
  })
  process.kill(supervisor)
  let reason =
    ask_support.ended(watched:, what: "the caller to end with the supervisor")
    |> runtime.describe_exit
  assert reason == "{killed,{gen_server,call,arguments_left_out}}"
    as "the caller still ends by the supervisor's reason, and no request is in it"
}

pub fn a_supervisor_that_ends_while_the_call_waits_is_a_supervisor_that_is_not_running_test() -> Nil {
  use <- owned_test.run(30_000)
  let name = process.new_name("stopping_supervisor")
  let supervisor = start_supervisor(name:)
  let held = process.new_subject()
  let assert Ok(_child) = service.start_child(supervisor: name, argument: held)
    as "a child started"
  // The supervisor now stops its child, which holds the stop open.
  let stopped = ask_support.begin_stop_tree(supervisor)
  let release =
    open_wait.received(from: held, what: "the child to be asked to stop")
  let results = process.new_subject()
  let caller =
    process.spawn_unlinked(fn() {
      process.send(
        results,
        service.start_child(supervisor: name, argument: held),
      )
    })
  event_wait.until("the caller's call waits at the stopping supervisor", fn() {
    mailbox_support.call_waiting_from(pid: supervisor, caller:)
  })
  process.send(release, Nil)
  let _reason =
    ask_support.ended(watched: stopped, what: "the stopping supervisor to end")
  let result = open_wait.received(from: results, what: "the call to return")
  assert result == Error(service.SupervisorNotRunning)
    as "a call that waited while the supervisor stopped, and ended with it, is answered not running"
}
