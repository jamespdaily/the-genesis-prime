//// What the tests of the running groups service share: the server's connection registry and
//// groups supervisor (`server.groups`), started as the server's tree orders them on a driven
//// clock, and stand-in connections. A stand-in is a process that joins the registry under a
//// connection id, as the connection shell does, and passes each delivery the service sends it
//// on to the test; a test tells the service what the connection would. The deliveries of one
//// connection arrive in the order they were sent; between two connections no order is claimed.

import genesis_prime/platform/groups/groups_rule.{
  type Addressed, type Command, type Delivery, Message,
}
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/otp/static_supervisor as supervisor
import root/ask_support
import support/driven_time
import support/groups_rule_support as rule
import support/login_support
import support/supervisor_children
import tools/open_wait

/// How long a delivery that must come is waited for.
const wait_ms = 5000

/// The running tree: the settings it was started with, its driven clock, the tree's pid and
/// where the stand-ins send what they receive, each with its connection's number.
pub type Groups {
  Groups(
    settings: server.Settings,
    time: driven_time.Time,
    tree: Pid,
    deliveries: Subject(#(Int, Addressed)),
  )
}

/// The registry and the groups supervisor, running until the test ends.
pub fn started() -> Groups {
  let time = driven_time.new()
  let settings = login_support.servers_settings_on(time:)
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.groups(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  Groups(settings:, time:, tree: tree.pid, deliveries: process.new_subject())
}

/// The groups supervisor, the tree's second child.
pub fn supervisor_pid(groups: Groups) -> Pid {
  let assert [_registry, groups_supervisor] =
    supervisor_children.in_start_order(groups.tree)
    as "the registry and the groups supervisor run"
  groups_supervisor
}

/// Starts the stand-in connection of this number and gives its process.
pub fn connect(groups groups: Groups, connection number: Int) -> Pid {
  let ready = process.new_subject()
  let registry = groups.settings.registry
  let deliveries = groups.deliveries
  let pid =
    process.spawn_unlinked(fn() {
      registry.join(registry:, connection: ConnectionId(number))
      process.send(ready, Nil)
      pass_on(registry:, number:, deliveries:)
    })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
  pid
}

fn pass_on(
  registry registry: registry.Registry(exchange.Message),
  number number: Int,
  deliveries deliveries: Subject(#(Int, Addressed)),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry:,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case process.selector_receive_forever(selector) {
    exchange.SentByGroups(addressed:) ->
      process.send(deliveries, #(number, addressed))
    _ -> Nil
  }
  pass_on(registry:, number:, deliveries:)
}

/// Tells the service what the connection of this number would.
pub fn tell(
  groups groups: Groups,
  connection number: Int,
  command command: Command,
) -> Nil {
  let assert Ok(_) =
    service.send_by_name(
      name: groups.settings.groups,
      message: TellCall(message: Message(
        connection: ConnectionId(number),
        command:,
      )),
    )
    as "the groups service is running"
  Nil
}

/// The next delivery any stand-in passes on, with its connection's number.
pub fn next(groups groups: Groups, what what: String) -> #(Int, Addressed) {
  case process.receive(groups.deliveries, wait_ms) {
    Ok(delivery) -> delivery
    Error(Nil) -> panic as { "no delivery came: " <> what }
  }
}

/// The next `count` deliveries, in the order they reach the test.
pub fn take(
  groups groups: Groups,
  count count: Int,
  what what: String,
) -> List(#(Int, Addressed)) {
  list.repeat(Nil, times: count)
  |> list.map(fn(_) { next(groups:, what:) })
}

/// The deliveries of one connection among those taken, in order.
pub fn of(
  taken taken: List(#(Int, Addressed)),
  connection number: Int,
) -> List(Delivery) {
  list.filter_map(taken, fn(row) {
    case row {
      #(to, addressed) if to == number -> Ok(addressed.delivery)
      _ -> Error(Nil)
    }
  })
}

/// Starts the stand-in of this player's connection and tells the service the player is in the
/// world.
pub fn present(groups groups: Groups, number number: Int) -> Pid {
  let pid = connect(groups:, connection: number)
  tell(
    groups:,
    connection: number,
    command: groups_rule.Present(rule.id(number)),
  )
  pid
}

/// `inviter` invites `target`, as the target's connection tells it after its ignore check.
pub fn offer(
  groups groups: Groups,
  inviter inviter: Int,
  target target: Int,
) -> Nil {
  tell(
    groups:,
    connection: target,
    command: groups_rule.Offer(from: rule.card(inviter), to: rule.card(target)),
  )
}
