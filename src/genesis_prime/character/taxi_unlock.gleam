//// The flight path nodes a player has unlocked: the frames that tell the client of them and the
//// set that holds them.
////
//// - 0x0186 tells the client one node it adds to its unlocked set; 0x0188 replaces the whole set
////   (`opcode.0x186`, `opcode.0x188`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/taxi_node_unlocked.{TaxiNodeUnlocked}
import genesis_prime/data/message/taxi_nodes_unlocked.{TaxiNodesUnlocked}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int
import gleam/list

/// The frame of the 0x0186 that tells the client one node is unlocked.
pub fn unlocked_frame(node_id node_id: Int) -> Frame {
  Frame(
    message_id: taxi_node_unlocked.message_id,
    body: bit_stream.must(
      TaxiNodeUnlocked(taxi_node_id: node_id),
      taxi_node_unlocked.encode,
    ),
  )
}

/// The frame of the 0x0188 that gives the client the whole set of unlocked nodes.
pub fn list_frame(node_ids node_ids: List(Int)) -> Frame {
  Frame(
    message_id: taxi_nodes_unlocked.message_id,
    body: bit_stream.must(
      TaxiNodesUnlocked(taxi_node_ids: node_ids),
      taxi_nodes_unlocked.encode,
    ),
  )
}

/// The set of nodes with one more, in id order, each once.
pub fn added(nodes nodes: List(Int), node_id node_id: Int) -> List(Int) {
  list.sort(list.unique([node_id, ..nodes]), int.compare)
}
