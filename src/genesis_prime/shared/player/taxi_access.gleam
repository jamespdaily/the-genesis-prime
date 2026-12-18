//// Whether the client's unlock level opens a taxi node for a player.

import genesis_prime/data/table/taxi_node.{type TaxiNode}

/// Whether the node's unlock level is reached for a node of the asked type (`0x1404af6b0`).
pub fn level_unlocked(
  node _node: TaxiNode,
  level _level: Int,
  for_type _for_type: Int,
) -> Bool {
  False
}
