//// The ways a process a shell watches can end, for the tests of what its rule is told of the
//// end (`step.WatchEnded`): the DOWN reasons a map's run is measured to give, and a target no
//// process holds.

import genesis_prime/platform/step/step
import gleam/erlang/atom
import gleam/erlang/process.{type Pid}
import gleam/list
import support/event_wait
import support/mailbox_support
import tools/open_wait

/// How the watched process ends.
pub type Way {
  /// Killed from outside: the DOWN reason is `killed`.
  Kill
  /// Asked to stop as its supervisor does: the reason is `shutdown`.
  Shutdown
  /// Crashes in its own code: the reason is an exception term.
  Panic
  /// Never held by any process: the watch's address finds none.
  Unheld
}

/// Each way and the end it is told as.
pub fn ways() -> List(#(Way, step.EndKind)) {
  [
    #(Kill, step.Crashed),
    #(Shutdown, step.Stopped),
    #(Panic, step.Crashed),
    #(Unheld, step.Crashed),
  ]
}

/// A process to watch, and what ends it the way `way` says. An `Unheld` target is a process
/// that runs on: its address is the test's to leave unfound.
pub fn target(way: Way) -> #(Pid, fn() -> Nil) {
  let handed = process.new_subject()
  let target =
    process.spawn_unlinked(fn() {
      // A subject is received from by its own process, so the target makes it and hands it out.
      let go = process.new_subject()
      process.send(handed, go)
      process.receive_forever(go)
      panic as "a planted crash of the watched process"
    })
  let go = open_wait.received(from: handed, what: "the watched process's start")
  let end = case way {
    Kill -> fn() { process.kill(target) }
    Shutdown -> fn() {
      process.send_abnormal_exit(target, atom.create("shutdown"))
    }
    Panic -> fn() { process.send(go, Nil) }
    Unheld -> fn() { Nil }
  }
  #(target, end)
}

/// Waits until a process holds a monitor on the target, for every way but `Unheld`, whose
/// address finds no process. A monitor signal and an exit signal sent by other processes have no
/// order between them, so a monitor set after `end` ran may find the target gone and give the
/// reason `noproc`, which is told as `Crashed` and not as the stop `Shutdown` asks for.
pub fn until_watched(target: Pid, way: Way) -> Nil {
  case way {
    Unheld -> Nil
    Kill | Shutdown | Panic ->
      event_wait.until("a process watches the target", fn() {
        !list.is_empty(mailbox_support.monitored_by(target))
      })
  }
}
