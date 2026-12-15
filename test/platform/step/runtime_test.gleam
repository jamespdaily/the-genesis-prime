//// The sentences the shells and the application log for a process that ended
//// or did not start (`genesis_prime/platform/step/runtime`). The expected texts are
//// Erlang's own writing of the reason (`io_lib:format("~0p")`: an atom bare, a
//// tuple in braces, a map as `#{key => value}`), so the log line says what
//// ended the process.

import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/dynamic
import gleam/erlang/atom
import gleam/erlang/process
import gleam/list
import gleam/otp/actor
import tools/owned_test

pub fn an_exit_is_described_by_its_reason_as_erlang_writes_it_test() -> Nil {
  use <- owned_test.run(5000)
  let boom = atom.to_dynamic(atom.create("boom"))
  assert runtime.describe_exit(process.Normal) == "normal"
  assert runtime.describe_exit(process.Killed) == "killed"
  assert runtime.describe_exit(
      process.Abnormal(atom.to_dynamic(atom.create("shutdown"))),
    )
    == "shutdown"
    as "an atom is its name"
  assert runtime.describe_exit(
      process.Abnormal(dynamic.array([boom, dynamic.int(7)])),
    )
    == "{boom,7}"
    as "a tuple is not only 'a tuple': its elements are in the line"
  assert runtime.describe_exit(
      process.Abnormal(dynamic.properties([#(boom, dynamic.string("on fire"))])),
    )
    == "#{boom => <<\"on fire\">>}"
    as "a map is not only 'a map'"
}

pub fn a_start_error_is_a_phrase_for_the_caller_to_put_after_its_subject_test() -> Nil {
  use <- owned_test.run(5000)
  assert runtime.describe_start_error(actor.InitTimeout)
    == "did not start in time"
  assert runtime.describe_start_error(actor.InitFailed("no room"))
    == "failed to start: no room"
  assert runtime.describe_start_error(
      actor.InitExited(process.Abnormal(dynamic.array([dynamic.int(7)]))),
    )
    == "exited while it started: {7}"
    as "the exit reason is in the phrase, whatever its shape"
  assert runtime.describe_start_error(actor.InitExited(process.Killed))
    == "exited while it started: killed"
}

pub fn a_down_reason_is_stopped_only_for_shutdown_test() -> Nil {
  use <- owned_test.run(5000)
  // The reasons measured as the DOWN reasons of a map's run: `shutdown` of a process its
  // supervisor stopped (and `{shutdown, _}`, the supervisor's own way to end a child), `killed` of
  // a kill and of a supervisor's timeout, an exception term of a crash. `noproc` is the reason of
  // a monitor of a process that was already gone; `normal` is a return.
  let reason = fn(name) { process.Abnormal(atom.to_dynamic(atom.create(name))) }
  let rows = [
    #("shutdown", reason("shutdown"), step.Stopped),
    #(
      "{shutdown, _}",
      process.Abnormal(
        dynamic.array([
          atom.to_dynamic(atom.create("shutdown")),
          dynamic.string("a map's end"),
        ]),
      ),
      step.Stopped,
    ),
    #("killed", process.Killed, step.Crashed),
    #(
      "an exception term",
      process.Abnormal(
        dynamic.array([
          atom.to_dynamic(atom.create("badarg")),
          dynamic.string("a stack"),
        ]),
      ),
      step.Crashed,
    ),
    #("noproc", reason("noproc"), step.Crashed),
    #("normal", process.Normal, step.Crashed),
    #(
      "a tuple that does not start with shutdown",
      process.Abnormal(
        dynamic.array([
          dynamic.int(1),
          atom.to_dynamic(atom.create("shutdown")),
        ]),
      ),
      step.Crashed,
    ),
  ]
  list.each(rows, fn(row) {
    assert runtime.end_kind(row.1) == row.2 as row.0
  })
}
