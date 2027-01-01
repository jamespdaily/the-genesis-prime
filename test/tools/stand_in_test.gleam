import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/runtime
import gleam/erlang/process
import gleam/otp/static_supervisor as supervisor
import root/ask_support
import tools/owned_test
import tools/stand_in

/// Two processes that join the registry under one number crash every service that watches it
/// (`group_registry`): a stand-in numbered by hand met a client's connection of that number once.
pub fn a_stand_in_beside_clients_takes_a_number_no_connection_is_given_test() -> Nil {
  use <- owned_test.run(5000)
  let connections = registry.new()
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(connections))
    |> supervisor.start
    as "the registry started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let before = runtime.unique_id()
  let #(number, _) =
    stand_in.connect_beside_clients(
      registry: connections,
      deliveries: process.new_subject(),
      kept: fn(_) { Error(Nil) },
    )
  let after = runtime.unique_id()
  assert before < number && number < after
    as "the server's own counter gave the number, so it gives it to no connection"
}
