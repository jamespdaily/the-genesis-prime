//// The flight path nodes a player has unlocked: the frames that tell the client of them and the
//// set that holds them.
////
//// - 0x0186 tells the client one node it adds to its unlocked set; 0x0188 replaces the whole set
////   (`opcode.0x186`, `opcode.0x188`).
//// - The kind of click the client marks a flight path creature with: 45 for a shuttle node, 46 for
////   a settler node, 47 for a node it does not hold that is not open, 48 for one that is open
////   (`0x140479560.taxi_kinds`). The client sends no other kind for the unit, so a request of
////   another kind is refused.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/taxi_node_unlocked.{TaxiNodeUnlocked}
import genesis_prime/data/message/taxi_nodes_unlocked.{TaxiNodesUnlocked}
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{TaxiNodeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/taxi_node.{type TaxiNode}
import genesis_prime/data/table/world_location2
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/int
import gleam/list
import gleam/result

/// The kind of the shuttle node's click.
pub const shuttle_kind = 45

/// The kind of the settler node's click.
pub const settler_kind = 46

/// The kind of the click on a node that is not open, which unlocks it.
pub const new_node_kind = 47

/// The kind of the click on a node that is open.
pub const known_node_kind = 48

/// The `taxiNodeTypeEnum` of a node the client leaves out of its taxi graph (`0x1404ae270`).
const type_without_graph = 2

/// The `flightPathTypeEnum` of a shuttle node.
const shuttle_type = 1

/// The `flags` bit of a settler node.
const settler_flag = 4

/// The `flags` bit that opens a node of type 0 or 1 to every player.
const open_flag = 1

/// Why the client would mark a creature with no taxi kind.
pub type Refusal {
  /// The creature's row holds no taxi node.
  NotAFlightPath
  /// The creature's taxi node has no TaxiNode row.
  NoNodeRow(node_id: Int)
  /// The node has no WorldLocation2 row.
  NoNodeLocation(node_id: Int)
  /// The node is of type 2, which the client keeps out of its taxi graph.
  NodeOutOfGraph(node_id: Int)
  /// The node's faction value excludes the player's faction.
  NodeOfOtherFaction(node_id: Int, faction_enum: Int)
}

/// The node and the one kind the client marks the creature with, for a player of this faction
/// and level who holds these nodes, or why the client marks it with none.
pub fn chosen(
  tables tables: table_store.Tables,
  row row: Creature2,
  faction faction: PlayerFaction,
  level level: Int,
  held held: List(Int),
) -> Result(#(Int, Int), Refusal) {
  let node_id = creature2.taxi_node_id(row).value
  use <- guard_not(node_id == 0, NotAFlightPath)
  use #(node, _world) <- result.try(graph_node(tables:, node_id:))
  case node.flight_path_type_enum == shuttle_type, is_settler(node:) {
    True, _ -> Ok(#(node_id, shuttle_kind))
    False, True -> Ok(#(node_id, settler_kind))
    False, False ->
      case faction_fits(node:, faction:) {
        False ->
          Error(NodeOfOtherFaction(
            node_id:,
            faction_enum: node.taxi_node_faction_enum,
          ))
        True ->
          case is_open(node:, level:, held:) {
            True -> Ok(#(node_id, known_node_kind))
            False -> Ok(#(node_id, new_node_kind))
          }
      }
  }
}

/// The node's row and the world of its place, when the client's taxi graph holds the node: it has
/// a TaxiNode row, a WorldLocation2 row, and is not of type 2 (`0x1404ae270`).
pub fn graph_node(
  tables tables: table_store.Tables,
  node_id node_id: Int,
) -> Result(#(TaxiNode, Int), Refusal) {
  use node <- result.try(
    taxi_node.get(tables:, id: TaxiNodeId(node_id))
    |> result.replace_error(NoNodeRow(node_id:)),
  )
  use location <- result.try(
    world_location2.get(tables:, id: taxi_node.world_location2_id(node))
    |> result.replace_error(NoNodeLocation(node_id:)),
  )
  use <- guard_not(
    node.taxi_node_type_enum == type_without_graph,
    NodeOutOfGraph(node_id:),
  )
  Ok(#(node, world_location2.world_id(location).value))
}

fn guard_not(
  refused refused: Bool,
  with refusal: Refusal,
  next next: fn() -> Result(a, Refusal),
) -> Result(a, Refusal) {
  case refused {
    True -> Error(refusal)
    False -> next()
  }
}

fn has_flag(node node: TaxiNode, bit bit: Int) -> Bool {
  int.bitwise_and(node.flags, bit) != 0
}

/// Whether the node is a settler node (`flags` bit 4), which a flight may start from without it
/// being open (`0x1404acfa0`).
pub fn is_settler(node node: TaxiNode) -> Bool {
  has_flag(node, settler_flag)
}

/// Whether the node's faction value fits the player: 0 fits all, 1 fits an Exile, 2 a Dominion
/// (`0x1404adb70`).
pub fn faction_fits(
  node node: TaxiNode,
  faction faction: PlayerFaction,
) -> Bool {
  case node.taxi_node_faction_enum {
    0 -> True
    1 -> faction == player_faction.Exile
    2 -> faction == player_faction.Dominion
    _ -> False
  }
}

/// Whether the client counts the node open for the player (`0x1404ad9b0`): held, or of type 0 or 1
/// with the open flag, or of type 0 or 1 with an unlock level the player has reached.
pub fn is_open(
  node node: TaxiNode,
  level level: Int,
  held held: List(Int),
) -> Bool {
  let below_two = node.taxi_node_type_enum == 0 || node.taxi_node_type_enum == 1
  list.contains(held, node.id)
  || { below_two && has_flag(node, open_flag) }
  || {
    below_two && node.auto_unlock_level != 0 && level >= node.auto_unlock_level
  }
}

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
