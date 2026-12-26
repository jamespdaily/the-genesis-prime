//// Who a kill is owed to, and what each is owed. Jim's decisions: each member of the party
//// within 100 units is paid as the killer is, the kill of a first-hit creature
//// (`genesis_prime/shared/creature/first_hit`) is its first hitter's party's, everyone who
//// fights any other creature is paid, and in a dungeon every member gets the quest credit.
//// Guesses of this server: a member must be alive to be paid (bezgelor), a paid hitter is paid
//// near or far, dead or alive, and everyone else in a dungeon copy gets the quest credit, also
//// just after its party ended.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/kill_credit.{type Share, Full, QuestOnly}
import genesis_prime/shared/creature/first_hit.{type FirstHit}
import genesis_prime/shared/unit/sight
import gleam/list
import gleam/result
import gleam/set

/// A player that hit the creature: the address and unit id it struck as, the group it was in
/// then (0 for none), and whether the creature has since stopped being seen by it.
pub type Hit {
  Hit(address: UnitAddress, unit_id: Int, group_id: Int, away: Bool)
}

/// A player in the map at the kill: its place, whether it is alive and its group (0 for none).
pub type Member {
  Member(address: UnitAddress, place: Place, alive: Bool, group_id: Int)
}

/// How far from the corpse a member of a hitter's party is paid, in world units.
const party_reach = 100.0

/// The players the kill is owed to, each once with what it is owed, in the order of their
/// addresses. `hits` are in the order of each player's first blow, `members` are the players
/// of the map, and `dungeon` says that the map is one party's copy of a dungeon. A creature of
/// its first hitter pays the first hit that still has someone to pay.
pub fn recipients(
  hits hits: List(Hit),
  members members: List(Member),
  corpse corpse: Place,
  rule rule: FirstHit,
  dungeon dungeon: Bool,
) -> List(#(UnitAddress, Share)) {
  let near =
    list.filter(members, fn(member) {
      member.alive
      && sight.squared_distance(member.place, corpse)
      <=. party_reach *. party_reach
    })
  let paid_in_full = case rule {
    first_hit.OpenToAll -> list.flat_map(hits, paid_by(_, members, near))
    first_hit.FirstHit ->
      list.find_map(hits, fn(hit) {
        case paid_by(hit, members, near) {
          [] -> Error(Nil)
          paid -> Ok(paid)
        }
      })
      |> result.unwrap([])
  }
  let paid_in_full = set.from_list(paid_in_full)
  members
  |> list.filter_map(fn(member) {
    case set.contains(paid_in_full, member.address), dungeon {
      True, _ -> Ok(#(member.address, Full))
      False, True -> Ok(#(member.address, QuestOnly))
      False, False -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { unit_address.compare(first.0, second.0) })
}

/// Who a hit pays: its player, when it is in the map and the creature has not stopped seeing
/// it, and the near members of its party, which is the group the player is in now, or the
/// group of the hit when it has left the map.
fn paid_by(
  hit: Hit,
  members: List(Member),
  near: List(Member),
) -> List(UnitAddress) {
  let found = list.find(members, fn(member) { member.address == hit.address })
  let group_id = case found {
    Ok(member) -> member.group_id
    Error(Nil) -> hit.group_id
  }
  let party = case group_id {
    0 -> []
    _ ->
      list.filter_map(near, fn(member) {
        case member.group_id == group_id {
          True -> Ok(member.address)
          False -> Error(Nil)
        }
      })
  }
  case found, hit.away {
    Ok(_), False -> [hit.address, ..party]
    _, _ -> party
  }
}
