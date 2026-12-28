//// Who a kill is owed to, and what each is owed. Jim's decisions:
//// - each member of the party within 100 units is paid as the killer is;
//// - the kill of a first-hit creature (`genesis_prime/shared/creature/first_hit`) is its first
////   hitter's party's, and everyone who fights any other creature is paid;
//// - a member that hit a first-hit creature is paid near or far, dead or alive;
//// - a first hitter that is dead, with no living member of its party within the same 100 units,
////   gives the kill to the next hitter;
//// - in a dungeon every member gets the quest credit.
//// Guesses of this server:
//// - a member that did not hit the creature must be alive to be paid (bezgelor);
//// - a hitter of any other creature is paid near or far, dead or alive, too;
//// - a dead first hitter keeps the kill when no later hitter can take it;
//// - everyone else in a dungeon copy gets the quest credit, also just after its party ended.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/kill_credit.{type Share, Full, QuestOnly}
import genesis_prime/shared/creature/first_hit.{type FirstHit}
import genesis_prime/shared/unit/sight
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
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

/// How far from the corpse a member of a hitter's party counts as near, in world units.
const party_reach = 100.0

/// What a hit claims of the kill: its player, when it is in the map and the creature has not
/// stopped seeing it, and its party, which is the group the player is in now, or the group of
/// the hit when it has left the map (0 for none).
type Claim {
  Claim(player: Option(Member), group_id: Int)
}

/// The players the kill is owed to, each once with what it is owed, in the order of their
/// addresses. A full share counts the members of its player's party paid in full, the player
/// itself included, by the groups the players are in at the kill. `hits` are in the order of each player's first blow, `members` are the players
/// of the map, and `dungeon` says that the map is one party's copy of a dungeon.
pub fn recipients(
  hits hits: List(Hit),
  members members: List(Member),
  corpse corpse: Place,
  rule rule: FirstHit,
  dungeon dungeon: Bool,
) -> List(#(UnitAddress, Share)) {
  let by_address =
    members
    |> list.map(fn(member) { #(member.address, member) })
    |> dict.from_list
  let claims = list.map(hits, claim_of(_, by_address))
  let fought =
    claims
    |> list.filter_map(fn(claim) { option.to_result(claim.player, Nil) })
    |> list.map(fn(member) { member.address })
    |> set.from_list
  let near =
    list.filter(members, fn(member) {
      member.alive
      && sight.squared_distance(member.place, corpse)
      <=. party_reach *. party_reach
    })
  let paid_in_full = case rule {
    first_hit.OpenToAll -> list.flat_map(claims, paid_by(_, near))
    first_hit.FirstHit -> {
      // The party of the kill's owner: those near, and those that fought, dead or alive.
      let sharing =
        list.filter(members, fn(member) { set.contains(fought, member.address) })
        |> list.append(near)
      list.find(claims, holds(_, near))
      |> result.lazy_or(fn() {
        list.find(claims, fn(claim) { paid_by(claim, sharing) != [] })
      })
      |> result.map(paid_by(_, sharing))
      |> result.unwrap([])
    }
  }
  let paid_in_full = set.from_list(paid_in_full)
  let paid =
    list.filter(members, fn(member) {
      set.contains(paid_in_full, member.address)
    })
  members
  |> list.filter_map(fn(member) {
    case set.contains(paid_in_full, member.address), dungeon {
      True, _ -> Ok(#(member.address, Full(sharers: sharers(member, paid))))
      False, True -> Ok(#(member.address, QuestOnly))
      False, False -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { unit_address.compare(first.0, second.0) })
}

/// How many of the paid are of the paid member's party, itself included: 1 with no party.
fn sharers(member: Member, paid: List(Member)) -> Int {
  use <- bool.guard(when: member.group_id == 0, return: 1)
  list.count(paid, fn(other) { other.group_id == member.group_id })
}

fn claim_of(hit: Hit, by_address: Dict(UnitAddress, Member)) -> Claim {
  case dict.get(by_address, hit.address), hit.away {
    Ok(member), False -> Claim(player: Some(member), group_id: member.group_id)
    Ok(member), True -> Claim(player: None, group_id: member.group_id)
    Error(Nil), _ -> Claim(player: None, group_id: hit.group_id)
  }
}

/// Whether a claim takes a first-hit creature before the claims after it: its player is alive,
/// or a living member of its party is near.
fn holds(claim: Claim, near: List(Member)) -> Bool {
  case claim.player {
    Some(Member(alive: True, ..)) -> True
    Some(Member(alive: False, ..)) | None -> party_of(claim, near) != []
  }
}

/// Who a claim pays: its player, and those of `sharing` that are of its party.
fn paid_by(claim: Claim, sharing: List(Member)) -> List(UnitAddress) {
  let party = party_of(claim, sharing)
  case claim.player {
    Some(member) -> [member.address, ..party]
    None -> party
  }
}

/// Those of `among` that are of the claim's party: nobody when it has none.
fn party_of(claim: Claim, among: List(Member)) -> List(UnitAddress) {
  use <- bool.guard(when: claim.group_id == 0, return: [])
  list.filter_map(among, fn(member) {
    case member.group_id == claim.group_id {
      True -> Ok(member.address)
      False -> Error(Nil)
    }
  })
}
