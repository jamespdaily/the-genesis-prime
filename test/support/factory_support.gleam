//// Named factory supervisors for the tests of the health report's tree: the real kind
//// (`service.temporary_factory`, the one the server's store, writers, creatures, units and maps
//// are) with children that do nothing, under a parent the test can watch end. The parent runs in
//// a process of its own that ends with the test, so a supervisor that gives up does not end the
//// test with it.

import genesis_prime/platform/service/service
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor as supervisor
import root/ask_support
import support/event_wait
import tools/open_wait

/// The name of a factory supervisor of the tests.
pub type FactoryName =
  Name(factory_supervisor.Message(Nil, Subject(Nil)))

/// A name nobody holds yet.
pub fn new_name(prefix: String) -> FactoryName {
  process.new_name(prefix)
}

/// A child that does nothing.
fn idle(_argument: Nil) -> actor.StartResult(Subject(Nil)) {
  actor.new(Nil)
  |> actor.on_message(fn(state, _message: Nil) { actor.continue(state) })
  |> actor.start
}

/// Starts a supervisor with `strategy` and the restart limit `intensity` in `period` seconds over
/// one factory supervisor for each name, in order, each permanent, and returns it. It is stopped
/// when the test's process ends.
pub fn start(
  strategy: supervisor.Strategy,
  intensity intensity: Int,
  period period: Int,
  names names: List(FactoryName),
) -> Pid {
  let owner = process.self()
  let started = process.new_subject()
  let _parent =
    process.spawn_unlinked(fn() {
      let builder =
        list.fold(
          names,
          supervisor.new(strategy)
            |> supervisor.restart_tolerance(intensity:, period:),
          fn(builder, name) {
            supervisor.add(
              builder,
              service.temporary_factory(name:, shutdown_ms: 1000, start: idle),
            )
          },
        )
      let assert Ok(actor.Started(pid:, ..)) = supervisor.start(builder)
        as "the factories' supervisor starts"
      process.send(started, pid)
      until_down(owner)
    })
  open_wait.received(started, "the factories' supervisor start")
}

/// Waits in the calling process until `owner` ends.
fn until_down(owner: Pid) -> Nil {
  let monitor = process.monitor(owner)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  Nil
}

/// Starts a process that holds `name` and does nothing, until the test's process ends; returns
/// it. For a test that asks which process a name leads to, whatever kind of process the server
/// puts under it.
pub fn hold(name: Name(message)) -> Pid {
  let owner = process.self()
  let started = process.new_subject()
  let _holder =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) = process.register(process.self(), name)
        as "the name is free"
      process.send(started, process.self())
      until_down(owner)
    })
  open_wait.received(started, "the process that holds the name")
}

/// The process that holds the name.
pub fn pid_of(name: FactoryName) -> Pid {
  let assert Ok(pid) = process.named(name) as "a process holds the name"
  pid
}

/// Starts `children` children of the named supervisor.
pub fn fill(name: FactoryName, children children: Int) -> Nil {
  int.range(from: 0, to: children, with: Nil, run: fn(_, _) {
    let assert Ok(_started) =
      service.start_child(supervisor: name, argument: Nil)
      as "a child starts"
    Nil
  })
}

/// Kills the process that holds the name, and returns the process it killed.
pub fn kill(name: FactoryName) -> Pid {
  let killed = pid_of(name)
  process.kill(killed)
  killed
}

/// Waits until a process other than `killed` holds the name, which its parent restarted.
pub fn restarted(name: FactoryName, killed killed: Pid) -> Pid {
  ask_support.await_new_pid(name:, not: killed)
}

/// Waits until no process holds any of the names.
pub fn gone(names: List(FactoryName)) -> Nil {
  event_wait.until("no process holds the names", fn() {
    list.all(names, fn(name) { process.named(name) == Error(Nil) })
  })
}
