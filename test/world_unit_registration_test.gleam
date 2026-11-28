//// What a map's registry of a player's unit address does with a joiner whose process ended
//// before the map registered it, in a running world: real maps and registry on a driven
//// clock, with plain processes for the players' connections. Expected values come from
//// these places.
//// - The map's join (`genesis_prime/world_map/map`): it registers the joiner's connection
////   under the unit's address, then watches that address, and a watch that ends removes
////   the unit and empties the address's group.
//// - The registry's group (`genesis_prime/connection/registry`): a connection with no
////   process joins no group, and a group with no member finds no process and takes no
////   message.
//// - The map's notices: a player that comes into sight is sent a `SeenBy` for each player
////   the map holds in sight of it.

import driven_time
import genesis_prime/client_connection.{type Message, ForUnit, SentByMap}
import genesis_prime/connection/registry
import genesis_prime/map/message as map_message
import genesis_prime/server
import genesis_prime/step
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/list
import owned_test
import world_support
import world_watch_support

/// The units the messages name as seeing the player that was sent them, in order.
fn seen_by(messages: List(Message)) -> List(UnitAddress) {
  list.filter_map(messages, fn(message) {
    case message {
      ForUnit(sent: SentByMap(map_message.SeenBy(by:, ..)), ..) -> Ok(by)
      ForUnit(..)
      | client_connection.SentBySessions(..)
      | client_connection.SentByChat(..) -> Error(Nil)
    }
  })
}

pub fn a_joiner_that_ends_before_the_map_registers_it_is_removed_by_the_watch_test() -> Nil {
  use <- owned_test.run(10_000)
  let time = driven_time.new()
  let world =
    world_watch_support.one_beast_timed(
      time:,
      respawn_ms: 60_000,
      idle_stop_ms: world_watch_support.idle_stop_ms,
    )
  let run = world_watch_support.started(world)
  let _ended = world_support.connection(world:, id: 1)
  world_support.end_connection(world:, id: 1)
  // The map takes the join of a connection that has ended: it finds no process to register.
  let _unit = world_watch_support.join(run:, connection: 1)
  let gone = world_watch_support.address_of(run:, connection: 1)
  driven_time.wait_until_quiet(time)
  assert registry.find_unit(world.connections, step.Unit(gone)) == Error(Nil)
    as "no process is registered under the address of the joiner that ended"
  let assert Ok(later) =
    server.map_message(
      to: step.Unit(gone),
      outgoing: map_message.Noticed(notice: map_message.Gone(unit_id: 1)),
    )
  assert registry.deliver_unit(world.connections, step.Unit(gone), later)
    == Error(Nil)
    as "a later message to that address reaches no one"
  // The map holds no player of that address: a player that joins in sight of it, and one
  // that joins after a live player, are told of the live one only.
  let _live = world_support.connection(world:, id: 3)
  let _live_unit = world_watch_support.join(run:, connection: 3)
  let newcomer = world_support.connection(world:, id: 2)
  let _newcomer_unit = world_watch_support.join(run:, connection: 2)
  let told =
    seen_by(world_support.sent_before_the_marker(
      world:,
      id: 2,
      received: newcomer,
    ))
  assert told != []
    as "control: a live player in sight of the newcomer is a viewer of it"
  assert !list.contains(told, gone)
    as "the joiner that ended is no viewer: the watch removed it"
  world_support.stop(world:)
}
