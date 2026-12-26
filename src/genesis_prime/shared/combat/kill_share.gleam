//// Who a kill is owed to, and what each is owed.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/kill_credit.{type Share}
import genesis_prime/shared/creature/first_hit.{type FirstHit}

/// A player that hit the creature: the address and unit id it struck as, the group it was in
/// then (0 for none), and whether the creature has since stopped being seen by it.
pub type Hit {
  Hit(address: UnitAddress, unit_id: Int, group_id: Int, away: Bool)
}

/// A player in the map at the kill: its place, whether it is alive and its group (0 for none).
pub type Member {
  Member(address: UnitAddress, place: Place, alive: Bool, group_id: Int)
}

/// The players the kill is owed to, each once with what it is owed.
pub fn recipients(
  hits _hits: List(Hit),
  members _members: List(Member),
  corpse _corpse: Place,
  rule _rule: FirstHit,
  dungeon _dungeon: Bool,
) -> List(#(UnitAddress, Share)) {
  []
}
