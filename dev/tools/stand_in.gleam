//// A stand-in connection for a test or a load run of a running service: a process that joins the
//// connection registry under a connection id, as the connection shell does, and passes each
//// message its caller keeps on to the caller.

import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Pid, type Subject}
import tools/open_wait

/// Starts the stand-in connection of this number and gives its process once it has joined. What
/// `kept` gives of a message goes to `deliveries` with the number. The number is the caller's, so
/// this is for a server with no listener: a client's connection could be given the same one. A
/// stand-in beside clients takes `connect_beside_clients`.
pub fn connect(
  registry registry: Registry(exchange.Message),
  number number: Int,
  deliveries deliveries: Subject(#(Int, delivery)),
  kept kept: fn(exchange.Message) -> Result(delivery, Nil),
) -> Pid {
  let ready = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      registry.join(registry:, connection: ConnectionId(number))
      process.send(ready, Nil)
      pass_on(registry:, number:, deliveries:, kept:)
    })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
  pid
}

/// Starts a stand-in connection on a server that clients connect to, and gives its number with
/// its process. The number comes from the counter that numbers the clients' connections
/// (`runtime.unique_id`), so no client is ever given it.
pub fn connect_beside_clients(
  registry registry: Registry(exchange.Message),
  deliveries deliveries: Subject(#(Int, delivery)),
  kept kept: fn(exchange.Message) -> Result(delivery, Nil),
) -> #(Int, Pid) {
  let number = runtime.unique_id()
  #(number, connect(registry:, number:, deliveries:, kept:))
}

fn pass_on(
  registry registry: Registry(exchange.Message),
  number number: Int,
  deliveries deliveries: Subject(#(Int, delivery)),
  kept kept: fn(exchange.Message) -> Result(delivery, Nil),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry:,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case kept(process.selector_receive_forever(selector)) {
    Ok(delivery) -> process.send(deliveries, #(number, delivery))
    Error(Nil) -> Nil
  }
  pass_on(registry:, number:, deliveries:, kept:)
}
