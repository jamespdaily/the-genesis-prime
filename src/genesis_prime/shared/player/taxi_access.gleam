//// Whether a taxi node is open to a player, by the client's own rules: the faction a node fits, the
//// unlock level a node opens at, and the node open to every player. A flight asks them with the
//// node type 1 and a rapid transport with the node type 2.

import genesis_prime/data/table/taxi_node.{type TaxiNode}
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import gleam/int

/// The `taxiNodeTypeEnum` a flight asks the unlock level with.
pub const flight_type = 1

/// The `taxiNodeTypeEnum` a rapid transport asks the unlock level with.
pub const transport_type = 2

/// The `flags` bit that opens a node of type 0 (and of the asked type, for a flight 1 and for a
/// rapid transport 2) to every player.
const open_flag = 1

/// Whether the node's `flags` hold the bit.
pub fn has_flag(node node: TaxiNode, bit bit: Int) -> Bool {
  int.bitwise_and(node.flags, bit) != 0
}

/// Whether the node's faction value fits the player: 0 fits all, 1 fits an Exile, 2 a Dominion
/// (`0x1404adb70`, and the same test in `0x1404ada70`).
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

/// Whether the node's unlock level is reached for a node of the asked type (`0x1404af6b0`): the
/// node has an unlock level, is of type 0 or of the type asked, and the level is at least the
/// unlock level.
pub fn level_unlocked(
  node node: TaxiNode,
  level level: Int,
  for_type for_type: Int,
) -> Bool {
  node.auto_unlock_level != 0
  && { node.taxi_node_type_enum == 0 || node.taxi_node_type_enum == for_type }
  && level >= node.auto_unlock_level
}

/// Whether the node is of type 0 or of the asked type and carries the open flag, which opens it
/// to every player.
pub fn open_to_all(node node: TaxiNode, for_type for_type: Int) -> Bool {
  { node.taxi_node_type_enum == 0 || node.taxi_node_type_enum == for_type }
  && has_flag(node:, bit: open_flag)
}

/// Whether the client counts the node open for a rapid transport of a player of this faction and
/// level (`IsRapidTransportNodeOpen` 0x1404ada70): the node's faction fits the player, and the node
/// is open to all or its unlock level is reached. The nodes the player has unlocked do not count.
pub fn transport_open(
  node node: TaxiNode,
  faction faction: PlayerFaction,
  level level: Int,
) -> Bool {
  faction_fits(node:, faction:)
  && {
    open_to_all(node:, for_type: transport_type)
    || level_unlocked(node:, level:, for_type: transport_type)
  }
}
