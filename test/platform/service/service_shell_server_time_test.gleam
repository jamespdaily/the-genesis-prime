//// What a service shell takes from the server's own time (`service_shell.real_time`): the
//// receiver of a stamped message reads the node's clock, not the stamp the sender put on it,
//// and the player's hooks, which a replay counts the work with, do nothing. Expected values:
//// the contract of `genesis_prime/platform/socket/script` (`Caused`, `Script`) and of
//// `genesis_prime/platform/service/shell`; the node's clock is read before and after the input, so the
//// input's time lies between the two readings.

import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{Input, Now}
import gleam/erlang/process
import platform/service/clock_rule
import platform/service/service_shell_test
import tools/owned_test

pub fn the_servers_hooks_do_nothing_and_the_receiver_reads_the_node_clock_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = service_shell.real_time()
  assert time.dispatched() == Nil
  assert time.finished() == Nil
  let target = process.spawn_unlinked(process.sleep_forever)
  let sink = process.new_subject()
  let service = service_shell_test.clocked(time:, sink:, target:)
  let assert Ok(pid) = process.subject_owner(service)
  process.unlink(pid)
  let _first = service_shell_test.took(sink, what: "the first input")
  let stamp = Now(monotonic_ms: 1, filetime: 1)
  let before = runtime.now()
  process.send(service, service.TellStamped(message: clock_rule.Report, stamp:))
  let Input(now:, ..) = service_shell_test.took(sink, what: "the stamped tell")
  let after = runtime.now()
  assert now != stamp as "the server's receiver does not take the sender's time"
  assert now.monotonic_ms >= before.monotonic_ms
    && now.monotonic_ms <= after.monotonic_ms
    as "it reads the node's clock for the input"
}
