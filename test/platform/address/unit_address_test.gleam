//// The address of a unit the map brought itself (`genesis_prime/platform/address/unit_address`):
//// its order against a player's and its own number.

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address
import gleam/list
import gleam/order
import map/map_support
import tools/owned_test

pub fn a_brought_units_address_comes_before_every_players_test() -> Nil {
  use <- owned_test.run(5000)
  let map = MapId(world_id: 3460, instance: 0)
  let brought = fn(unit_id) {
    unit_address.of_brought(map:, incarnation: 1, unit_id:)
  }
  assert unit_address.brought_unit(address: brought(40)) == Ok(40)
  // The first player a run admits, and one whose connection ranks lowest.
  list.each(
    [
      map_support.address(number: 1),
      map_support.address_for(incarnation: 1, number: 1, rank: 0),
    ],
    fn(player) {
      assert unit_address.compare(first: brought(40), second: player)
        == order.Lt
      assert unit_address.brought_unit(address: player) == Error(Nil)
    },
  )
  assert unit_address.compare(first: brought(40), second: brought(41))
    == order.Lt
    as "among brought units, the lower unit id, the earlier row's"
}
