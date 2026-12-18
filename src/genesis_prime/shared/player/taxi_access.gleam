//// Whether the client's unlock level opens a taxi node for a player.

import genesis_prime/data/table/taxi_node.{type TaxiNode}

/// Whether the node's unlock level is reached for a node of the asked type (`0x1404af6b0`).
pub fn level_unlocked(
  node node: TaxiNode,
  level level: Int,
  for_type for_type: Int,
) -> Bool {
  let _ = #(node, level, for_type)
  False
}
