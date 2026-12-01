//// What the registry tests share: a connection registry running under its own supervisor,
//// ended with the test.

import genesis_prime/platform/socket/registry.{type Registry}
import gleam/erlang/process
import gleam/otp/static_supervisor as supervisor
import root/ask_support

/// A registry whose `pg` scope runs under a supervisor that ends with the test.
pub fn started() -> Registry(message) {
  let scope = registry.new()
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(scope))
    |> supervisor.start
    as "the scope started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  scope
}
