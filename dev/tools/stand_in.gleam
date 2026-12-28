//// A stand-in connection for a test or a load run of a running service: a process that joins the
//// connection registry under a connection id, as the connection shell does, and passes each
//// message its caller keeps on to the caller.

import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Pid, type Subject}
import tools/open_wait

/// Starts the stand-in connection of this number and gives its process once it has joined. What
/// `kept` gives of a message goes to `deliveries` with the number.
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
