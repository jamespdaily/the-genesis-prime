//// How the routes that carry a `Tell` effect place a request (genesis_prime/connection/tell_route):
//// a tell of the map, whichever it is, is no tell to a connection or to a unit and no join, so
//// the routes that deliver a request to one process skip it, and the one that delivers it to the
//// map (`unit/tell` `told_to_the_map`) takes it. Layer: the pure routes, no process.

import genesis_prime/connection/tell_route
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{Connection, ConnectionId}
import genesis_prime/unit/exchange.{TellMap}
import gleam/list
import map/map_support
import tools/owned_test

pub fn every_map_tell_is_other_kind_in_the_route_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = map_support.address(number: 7)
  let tells = [
    map_message.Ready(unit:, seq: 1),
    map_message.FromCharacter(map_message.Released(unit_id: 3)),
    map_message.Expired(unit_id: 3, life: 1),
  ]
  list.each(tells, fn(told) {
    let request = AskGame(TellMap(told:))
    assert tell_route.kind_of(request:) == tell_route.OtherKind
      as "a map tell is no chat, friend, unit or join request"
    assert tell_route.told_to_a_connection(
        to: Connection(connection: ConnectionId(1)),
        request:,
      )
      == Error(Nil)
      as "a map tell is no tell to a connection"
    assert tell_route.told_to_a_unit(request:) == Error(Nil)
      as "a map tell is no tell to the player's own unit"
  })
}
