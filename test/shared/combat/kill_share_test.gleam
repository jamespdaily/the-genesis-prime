//// Who a kill is owed to (`genesis_prime/shared/combat/kill_share`). The rows come from
//// Jim's decisions on the party's kills (2026-12-22, 2026-12-25 and, for the dead hitters of a
//// first-hit creature, 2026-12-26) and bezgelor's `group/zone_hooks.ex` `credited` and
//// `quest_credited`. Marked guesses: a hitter of an open creature is paid near or far, dead or
//// alive, and a dead first hitter keeps the kill when no later hitter can take it. The corpse is
//// at the origin of the test place.

import genesis_prime/platform/address/unit_address
import genesis_prime/shared/combat/kill_credit.{type Share, Full, QuestOnly}
import genesis_prime/shared/combat/kill_share.{
  type Hit, type Member, Hit, Member,
}
import genesis_prime/shared/creature/first_hit.{FirstHit, OpenToAll}
import gleam/int
import gleam/list
import gleam/order
import map/map_support
import qcheck
import support/map_spawn_support as spawns
import tools/owned_test

/// The hit of player `number` with group `group_id`.
fn hit(number: Int, group_id: Int) -> Hit {
  Hit(
    address: map_support.address(number:),
    unit_id: number * 10,
    group_id:,
    away: False,
  )
}

fn away(number: Int, group_id: Int) -> Hit {
  Hit(..hit(number, group_id), away: True)
}

/// Player `number` alive at `x` in group `group_id`.
fn member(number: Int, x: Float, group_id: Int) -> Member {
  Member(
    address: map_support.address(number:),
    place: spawns.at(x),
    alive: True,
    group_id:,
  )
}

fn dead(number: Int, x: Float, group_id: Int) -> Member {
  Member(..member(number, x, group_id), alive: False)
}

/// The numbers of the players owed in full and owed the quest only, each in order.
fn shares(
  hits hits: List(Hit),
  members members: List(Member),
  rule rule: first_hit.FirstHit,
  dungeon dungeon: Bool,
) -> #(List(Int), List(Int)) {
  let owed =
    kill_share.recipients(
      hits:,
      members:,
      corpse: spawns.at(0.0),
      rule:,
      dungeon:,
    )
  let addresses = list.map(owed, fn(one) { one.0 })
  assert list.length(addresses) == list.length(list.unique(addresses))
    as "no player is owed twice"
  let numbers = fn(full) {
    owed
    |> list.filter_map(fn(one) {
      case in_full(one.1) == full {
        True -> Ok(unit_address.rank(address: one.0))
        False -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  }
  #(numbers(True), numbers(False))
}

fn in_full(share: Share) -> Bool {
  case share {
    Full(..) -> True
    QuestOnly -> False
  }
}

/// Each player owed the kill, by number, with what it is owed: the count of a full share is
/// this server's choice, the members of the player's party paid in full.
fn owed_shares(
  hits hits: List(Hit),
  members members: List(Member),
  rule rule: first_hit.FirstHit,
  dungeon dungeon: Bool,
) -> List(#(Int, Share)) {
  kill_share.recipients(
    hits:,
    members:,
    corpse: spawns.at(0.0),
    rule:,
    dungeon:,
  )
  |> list.map(fn(one) { #(unit_address.rank(address: one.0), one.1) })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The counts of the paid shares: the members of the party paid in full, itself included.
fn the_counts_of_the_paid() -> Nil {
  let rows = [
    #(
      "two near members share between two",
      [hit(1, 7)],
      [member(1, 1.0, 7), member(2, 2.0, 7)],
      FirstHit,
      False,
      [#(1, Full(2)), #(2, Full(2))],
    ),
    #(
      "a hitter far from the corpse is paid and counted",
      [hit(1, 7)],
      [member(1, 500.0, 7), member(2, 2.0, 7)],
      FirstHit,
      False,
      [#(1, Full(2)), #(2, Full(2))],
    ),
    #(
      "a dead member that did not hit is not counted",
      [hit(1, 7)],
      [member(1, 1.0, 7), dead(2, 2.0, 7), member(3, 3.0, 7)],
      FirstHit,
      True,
      [#(1, Full(2)), #(2, QuestOnly), #(3, Full(2))],
    ),
    #(
      "a stranger on an open creature counts alone and takes nothing from the party",
      [hit(1, 7), hit(3, 0)],
      [member(1, 1.0, 7), member(2, 2.0, 7), member(3, 3.0, 0)],
      OpenToAll,
      False,
      [#(1, Full(2)), #(2, Full(2)), #(3, Full(1))],
    ),
    #(
      "a first hitter that left the map is not counted",
      [hit(1, 7), hit(3, 0)],
      [member(2, 2.0, 7), member(3, 3.0, 0), member(4, 4.0, 7)],
      FirstHit,
      False,
      [#(2, Full(2)), #(4, Full(2))],
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, hits, members, rule, dungeon, expected) = row
    assert owed_shares(hits:, members:, rule:, dungeon:) == expected as reason
  })
}

pub fn a_kill_is_owed_to_the_hitters_and_their_party_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #("a player alone", [hit(1, 0)], [member(1, 1.0, 0)], FirstHit, [1]),
    #(
      "a member at 100.0 is paid and one at 100.1 is not",
      [hit(1, 7)],
      [member(1, 1.0, 7), member(2, 100.0, 7), member(3, 100.1, 7)],
      FirstHit,
      [1, 2],
    ),
    #(
      "a dead member is not paid",
      [hit(1, 7)],
      [member(1, 1.0, 7), dead(2, 2.0, 7)],
      FirstHit,
      [1],
    ),
    #(
      "a hitter far from the corpse is paid",
      [hit(1, 7)],
      [member(1, 500.0, 7)],
      FirstHit,
      [1],
    ),
    #(
      "two hitters of one party are paid once each",
      [hit(1, 7), hit(2, 7)],
      [member(1, 1.0, 7), member(2, 2.0, 7)],
      OpenToAll,
      [1, 2],
    ),
    #(
      "a first-hit creature pays the first hitter's party and no stranger",
      [hit(1, 7), hit(3, 0)],
      [member(1, 1.0, 7), member(2, 2.0, 7), member(3, 3.0, 0)],
      FirstHit,
      [1, 2],
    ),
    #(
      "an open creature pays the stranger too",
      [hit(1, 7), hit(3, 0)],
      [member(1, 1.0, 7), member(2, 2.0, 7), member(3, 3.0, 0)],
      OpenToAll,
      [1, 2, 3],
    ),
    #(
      "a first hitter that left the fight takes no kill: the second player does",
      [away(1, 0), hit(3, 0)],
      [member(1, 500.0, 0), member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      "a first hitter that left the fight still pays its member near the corpse",
      [away(1, 7), hit(3, 0)],
      [member(1, 500.0, 7), member(2, 2.0, 7), member(3, 3.0, 0)],
      FirstHit,
      [2],
    ),
    #(
      "a first hitter that left the map pays its member by the group of the hit",
      [hit(1, 7), hit(3, 0)],
      [member(2, 2.0, 7), member(3, 3.0, 0)],
      FirstHit,
      [2],
    ),
    #(
      "a first hitter that left the map with nobody left to pay: the next hitter is paid",
      [hit(1, 7), hit(3, 0)],
      [member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      "a member that joined the hitter's group after the hit counts",
      [hit(1, 0)],
      [member(1, 1.0, 9), member(2, 2.0, 9)],
      FirstHit,
      [1, 2],
    ),
    #(
      // The killing blow's striker is last in the hits, whether or not it saw the creature.
      "a killer that was no viewer, hitting last, is paid when nobody before it can be",
      [hit(1, 0), hit(4, 0)],
      [member(4, 3.0, 0)],
      FirstHit,
      [4],
    ),
    #("a dead killer is paid", [hit(1, 0)], [dead(1, 1.0, 0)], FirstHit, [1]),
    #(
      "each member of the first hitter's party that struck is paid, dead or far, and a dead one that did not strike is not",
      [hit(1, 7), hit(2, 7), hit(3, 7)],
      [
        member(1, 1.0, 7),
        dead(2, 2.0, 7),
        member(3, 500.0, 7),
        dead(4, 4.0, 7),
      ],
      FirstHit,
      [1, 2, 3],
    ),
    #(
      "a first hitter that lies dead with no party gives the kill to the next hitter",
      [hit(1, 0), hit(3, 0)],
      [dead(1, 1.0, 0), member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      "a dead first hitter with a living member at 100.0 keeps the kill",
      [hit(1, 7), hit(3, 0)],
      [dead(1, 1.0, 7), member(2, 100.0, 7), member(3, 3.0, 0)],
      FirstHit,
      [1, 2],
    ),
    #(
      "a dead first hitter whose living member is at 100.1 gives it to the next hitter",
      [hit(1, 7), hit(3, 0)],
      [dead(1, 1.0, 7), member(2, 100.1, 7), member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      "the next hitter is dead too: the one after it is paid",
      [hit(1, 0), hit(2, 0), hit(3, 0)],
      [dead(1, 1.0, 0), dead(2, 2.0, 0), member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      "every hitter is dead: the first hitter keeps the kill",
      [hit(1, 0), hit(2, 0)],
      [dead(1, 1.0, 0), dead(2, 2.0, 0)],
      FirstHit,
      [1],
    ),
    #(
      "a first hitter gone from the map whose one member there struck and lies dead gives the kill to the next living hitter",
      [hit(1, 7), hit(2, 7), hit(3, 0)],
      [dead(2, 2.0, 7), member(3, 3.0, 0)],
      FirstHit,
      [3],
    ),
    #(
      // The map passes a creature that does not fight as open.
      "a creature that does not fight pays every hitter",
      [hit(1, 0), hit(3, 0)],
      [member(1, 1.0, 0), member(3, 3.0, 0)],
      OpenToAll,
      [1, 3],
    ),
    #(
      "the group 0 brings nobody",
      [hit(1, 0)],
      [member(1, 1.0, 0), member(2, 2.0, 0)],
      FirstHit,
      [1],
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, hits, members, rule, full) = row
    assert shares(hits:, members:, rule:, dungeon: False) == #(full, [])
      as reason
  })
  the_counts_of_the_paid()
}

pub fn in_a_dungeon_a_dead_or_far_member_is_owed_the_quest_only_test() -> Nil {
  use <- owned_test.run(5000)
  let hits = [hit(1, 7)]
  let members = [
    member(1, 1.0, 7),
    dead(2, 2.0, 7),
    member(3, 500.0, 7),
    member(4, 4.0, 7),
    // Its party just ended.
    member(5, 5.0, 0),
  ]
  assert shares(hits:, members:, rule: FirstHit, dungeon: True)
    == #([1, 4], [2, 3, 5])
    as "the near member is paid in full; the dead one, the far one and the one whose party just ended are owed the quest only"
  assert shares(hits:, members:, rule: FirstHit, dungeon: False)
    == #([1, 4], [])
    as "outside a dungeon they are owed nothing"
  assert shares(
      hits: [hit(1, 7), hit(2, 7)],
      members:,
      rule: FirstHit,
      dungeon: True,
    )
    == #([1, 2, 4], [3, 5])
    as "the dead member that struck is paid in full"
  // A hitter in a dungeon is paid in full, not quest only as well.
  assert shares(
      hits: [hit(2, 7)],
      members: [dead(2, 500.0, 7)],
      rule: FirstHit,
      dungeon: True,
    )
    == #([2], [])
    as "a hitter is owed in full, once"
}

/// A drawn player: whether it is in the map, alive, near the corpse, its group, whether it
/// hit and whether the creature stopped seeing it since.
type Drawn {
  Drawn(
    in_map: Bool,
    alive: Bool,
    near: Bool,
    group_id: Int,
    hit: Bool,
    away: Bool,
  )
}

pub fn no_player_is_owed_a_kill_twice_and_a_party_never_costs_its_hitter_test() -> Nil {
  use <- owned_test.run(60_000)
  let player =
    qcheck.map2(
      qcheck.tuple3(qcheck.bool(), qcheck.bool(), qcheck.bool()),
      qcheck.tuple3(
        qcheck.bounded_int(from: 0, to: 2),
        qcheck.bool(),
        qcheck.bool(),
      ),
      fn(first, second) {
        Drawn(
          in_map: first.0,
          alive: first.1,
          near: first.2,
          group_id: second.0,
          hit: second.1,
          away: second.2,
        )
      },
    )
  qcheck.given(
    qcheck.tuple4(
      qcheck.tuple4(player, player, player, player),
      // The player that struck the killing blow, which is in the map and hits last.
      qcheck.tuple2(qcheck.bounded_int(from: 1, to: 4), player),
      qcheck.bool(),
      qcheck.bool(),
    ),
    fn(drawn) {
      let #(#(a, b, c, d), #(killer, killed_by), first, dungeon) = drawn
      let players =
        [a, b, c, d]
        |> list.index_map(fn(one, index) { #(index + 1, one) })
        |> list.map(fn(one) {
          case one.0 == killer {
            True -> #(
              one.0,
              Drawn(..killed_by, in_map: True, hit: True, away: False),
            )
            False -> one
          }
        })
      let hits =
        players
        |> list.filter(fn(one) { { one.1 }.hit })
        |> list.sort(fn(first, second) {
          case first.0 == killer, second.0 == killer {
            True, False -> order.Gt
            False, True -> order.Lt
            _, _ -> int.compare(first.0, second.0)
          }
        })
        |> list.map(fn(one) {
          let #(number, drawn) = one
          Hit(..hit(number, drawn.group_id), away: drawn.away)
        })
      let members =
        list.filter_map(players, fn(one) {
          let #(number, drawn) = one
          let x = case drawn.near {
            True -> 5.0
            False -> 500.0
          }
          case drawn.in_map {
            True ->
              Ok(
                Member(..member(number, x, drawn.group_id), alive: drawn.alive),
              )
            False -> Error(Nil)
          }
        })
      let rule = case first {
        True -> FirstHit
        False -> OpenToAll
      }
      let owed =
        kill_share.recipients(
          hits:,
          members:,
          corpse: spawns.at(0.0),
          rule:,
          dungeon:,
        )
      let addresses = list.map(owed, fn(one) { one.0 })
      assert list.length(addresses) == list.length(list.unique(addresses))
        as "no player is owed twice"
      assert list.any(owed, fn(one) { in_full(one.1) })
        as "with the killer in the map someone is paid in full"
      the_counts_match_the_paid(owed, members)
      let living = fn(address) {
        list.any(members, fn(one) { one.address == address && one.alive })
      }
      assert !list.any(hits, fn(one) { !one.away && living(one.address) })
        || list.any(owed, fn(one) { in_full(one.1) && living(one.0) })
        as "while a hitter still stands, the dead alone never take the kill"
      case hits {
        [only] -> {
          let assert Ok(Full(..)) = list.key_find(owed, only.address)
            as "a player who fought alone is paid in full"
          Nil
        }
        _ -> Nil
      }
      // On an open creature no group takes a hitter's full share away.
      case rule {
        OpenToAll ->
          list.each(hits, fn(each) {
            case
              !each.away
              && list.any(members, fn(one) { one.address == each.address })
            {
              True -> {
                let assert Ok(Full(..)) = list.key_find(owed, each.address)
                  as "every hitter of an open creature that is still there is paid in full"
                Nil
              }
              False -> Nil
            }
          })
        FirstHit -> Nil
      }
    },
  )
}

/// Each full share counts the members of its player's party that are paid in full, the player
/// itself included.
fn the_counts_match_the_paid(
  owed: List(#(unit_address.UnitAddress, Share)),
  members: List(Member),
) -> Nil {
  let group_of = fn(address) {
    let assert Ok(member) =
      list.find(members, fn(one) { one.address == address })
      as "a player owed is in the map"
    member.group_id
  }
  let paid =
    list.filter_map(owed, fn(one) {
      case one.1 {
        Full(sharers:) -> Ok(#(one.0, sharers))
        QuestOnly -> Error(Nil)
      }
    })
  list.each(paid, fn(one) {
    let #(address, sharers) = one
    let party = case group_of(address) {
      0 -> 1
      group_id -> list.count(paid, fn(other) { group_of(other.0) == group_id })
    }
    assert sharers == party as "the count is the party's paid members"
  })
}
