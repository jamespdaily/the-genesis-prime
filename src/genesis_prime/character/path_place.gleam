//// The places of the Explorer's and Settler's path missions.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}

/// One place of an area: its WorldLocation2's world, position and radius.
pub type Node {
  Node(world_id: Int, x: Float, y: Float, z: Float, radius: Float)
}

pub fn node(
  tables _tables: table_store.Tables,
  area_id _area_id: Int,
  number _number: Int,
) -> Result(Node, Nil) {
  Error(Nil)
}

pub fn count(
  tables _tables: table_store.Tables,
  area_id _area_id: Int,
) -> Int {
  0
}

pub fn within(node _node: Node, stand _stand: Place) -> Bool {
  False
}
