//// A party in the group finder, and a team of several dungeons, through the groups service's
//// rule and each player's group feature (`support/finder_scene_support`), the service's timers
//// driven by the test. Expected values come from these places.
//// - `0x1405c2fd0`: the client's own checks of a party's queue: 7 with no group, 5 for a
////   member who is disconnected, 2 for a level the map refuses. That only the leader queues
////   and leaves a party's queue is the client's (`opcode.0x5f3`, `0x5b6`).
//// - `MatchMakingLib.MatchQueueResult`: 2 level, 5 offline member, 6 role check failed, 7 not
////   in a group, 8 somebody already matching, 11 left, 12 declined, 14 unable to queue.
//// - `opcode.0x5f1`, `0x600`, `0x5b2`, `0x5e3.status`: the role check.
//// - `opcode.0x5ca`, `0x5bc`, `0x5e1`: the ready check.
//// - `opcode.0x405`, `0x427`, `0x42d`: a member added, a group joined, a group left.
//// - `MatchingGameMap.dungeons`: maps 8 (levels 35 to 50), 10 (20 to 50), 11 (25 to 50) and
////   12 (40 to 50).
//// - bezgelor's values, taken as marked guesses: the role check of 30,000 ms, the party kept
////   and its members staying in it, the average of the last 10 waits.
//// - This project's guesses: the wait of 45,000 ms, the average with no sample, a full party
////   starting at once, the dungeon the time picks.

import genesis_prime/character/group/finder
import genesis_prime/data/message/finder_asked
import genesis_prime/data/message/finder_role_answer.{FinderRoleAnswer}
import genesis_prime/data/message/group_add
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/match_type
import genesis_prime/platform/groups/finder_rule.{
  Added, InCheck, InQueue, InRoleCheck, Matched, Nowhere, WithParty,
}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

const wait_ms = 45_000

const ready_ms = 60_000

const role_ms = 30_000

// ---- scenes ----

/// The first of `members` invites the others, who accept.
fn party(scene: Scene, members: List(Int)) -> Scene {
  let assert [leader, ..others] = members
  list.fold(others, scene, fn(scene, other) {
    scenes.invite(scene, leader, other)
  })
}

/// Each of the players takes the role given in the role check.
fn roles(scene: Scene, taken: List(#(Int, Int))) -> Scene {
  list.fold(taken, scene, fn(scene, role) {
    scenes.takes(scene, role.0, role.1)
  })
}

/// The party of the players, led by the first, queued for `maps` with these roles.
fn party_queued(
  scene: Scene,
  maps: List(Int),
  taken: List(#(Int, Int)),
) -> Scene {
  let assert [#(leader, role), ..] = taken
  party(scene, list.map(taken, fn(role) { role.0 }))
  |> scenes.press(leader, scenes.party_queue(maps, role))
  |> roles(taken)
}

fn queued_for(scene: Scene, number: Int, maps: List(Int), role: Int) -> Scene {
  scenes.press(scene, number, scenes.maps_queue(maps, role))
}

fn result(result: Int, status: Int) -> Frame {
  scenes.result_frame(result:, status:)
}

/// What a player put out of a role check or a party's queue is sent.
fn over(code: Int) -> List(Frame) {
  [result(code, 0), scenes.idle_state()]
}

/// The maps of the matches the player was told started.
fn started_maps(scene: Scene, number: Int) -> List(Int) {
  list.filter_map(scenes.notices(scene, number), fn(notice) {
    case notice {
      finder_rule.MatchStarted(matching_game_map_id:, ..) ->
        Ok(matching_game_map_id)
      _ -> Error(Nil)
    }
  })
}

// ---- the queue of a party ----

pub fn only_a_leader_queues_a_party_that_is_whole_and_free_test() -> Nil {
  use <- owned_test.run(60_000)
  let press = scenes.party_queue([11], 4)
  let base = scenes.new(5) |> party([1, 2]) |> scenes.cleared
  let refused = fn(why, scene, number, frames) {
    let after = scenes.press(scene |> scenes.cleared, number, press)
    assert #(why, scenes.finds(after, number)) == #(why, frames)
    list.each([1, 2, 3, 4, 5], fn(other) {
      case other == number {
        True -> Nil
        False -> {
          assert #(why, other, scenes.finds(after, other)) == #(why, other, [])
        }
      }
    })
  }
  refused("in no party", base, 3, [result(7, 0)])
  refused("not the leader", base, 2, [result(7, 0)])
  refused("a member offline", scenes.disconnect(base, 2), 1, [result(5, 0)])

  let checking = scenes.press(base, 1, press)
  assert scenes.finds(checking, 1) == scenes.role_check_frames(leads: True)
  assert scenes.finds(checking, 2) == scenes.role_check_frames(leads: False)
  assert scenes.all_held(checking, [1, 2], InRoleCheck)
  refused("a second press during the role check", checking, 1, [result(8, 3)])
  let solo = scenes.queue(scenes.cleared(checking), 2)
  assert scenes.finds(solo, 2) == [result(14, 4)]
    as "a member's solo queue during a role check keeps its window"

  let queued = checking |> roles([#(1, 4), #(2, 4)])
  assert scenes.all_held(queued, [1, 2], InQueue)
  refused("queued already", queued, 1, [result(8, 1)])
  let solo = scenes.queue(scenes.cleared(queued), 2)
  assert scenes.finds(solo, 2) == [result(14, 1)] as "a member's solo queue"

  let check = scenes.after(queued, wait_ms)
  assert scenes.all_held(check, [1, 2], InCheck)
  refused("in a ready check", check, 1, [result(8, 5)])

  // The leader left its match; a member is still in its own. The match is
  // finished first, so that leaving it does not bar the leader.
  let matched =
    check
    |> scenes.accept_all([1, 2])
    |> scenes.finishes(1)
    |> scenes.press(1, scenes.leave_match())
  assert scenes.held(matched, 1) == Nowhere
  assert scenes.held(matched, 2) == Matched(WithParty)
  refused("a member matched", matched, 1, [result(8, 0)])
}

pub fn every_member_answers_the_role_check_test() -> Nil {
  use <- owned_test.run(60_000)
  let check =
    scenes.new(3)
    |> party([1, 2, 3])
    |> scenes.cleared
    |> scenes.press(1, scenes.party_queue([11], 1))

  let asked = scenes.cleared(check)
  let first = scenes.takes(asked, 1, 1)
  assert scenes.finds(first, 1) == []
  assert scenes.finds(first, 2) == [scenes.member_roles_frame(1, 1)]
  let both = scenes.takes(first, 2, 2)
  let all = scenes.takes(both, 3, 4)
  let joined = fn(roles) {
    [
      scenes.joined_queue_frame(
        maps: [11],
        roles:,
        random: 0,
        as_group: 1,
        average: 45_000,
      ),
      scenes.waiting_state(),
    ]
  }
  assert scenes.finds(all, 1)
    == [
      scenes.member_roles_frame(2, 2),
      scenes.member_roles_frame(3, 4),
      ..joined(1)
    ]
  assert scenes.finds(all, 3)
    == [
      scenes.member_roles_frame(1, 1),
      scenes.member_roles_frame(2, 2),
      ..joined(4)
    ]
  assert scenes.all_held(all, [1, 2, 3], InQueue)

  let fails = fn(why, scene: Scene) {
    list.each([1, 2, 3], fn(number) {
      assert #(why, number, scenes.finds(scene, number))
        == #(why, number, over(6))
    })
    assert #(why, scenes.all_held(scene, [1, 2, 3], Nowhere)) == #(why, True)
  }
  fails("one declines", scenes.press(asked, 2, scenes.role_answer(0, 0)))
  let before = scenes.after(asked, role_ms - 1)
  assert scenes.all_held(before, [1, 2, 3], InRoleCheck)
  fails("30 s pass", scenes.after(before, 1))

  let nothing = fn(why, scene: Scene) {
    list.each([1, 2, 3], fn(number) {
      assert #(why, number, scenes.finds(scene, number)) == #(why, number, [])
    })
    assert #(why, scenes.all_held(scene, [1, 2, 3], InRoleCheck))
      == #(why, True)
  }
  // Player 2 is of a class that heals or does damage (`opcode.0x5b2`).
  nothing("a role outside the class", scenes.takes(asked, 2, 1))
  nothing(
    "a decline with a role",
    scenes.press(asked, 2, scenes.role_answer(0, 4)),
  )
  nothing(
    "another match type",
    scenes.press(
      asked,
      2,
      finder_asked.FinderRoleAnswer(message: FinderRoleAnswer(
        match_type: match_type.Other(2),
        roles: 4,
        accepted: 1,
      )),
    ),
  )
  let second = scenes.takes(scenes.cleared(first), 1, 4)
  nothing("a second answer of one member", second)

  let loading = scenes.takes(asked, 2, 0)
  assert scenes.finds(loading, 2) == [scenes.role_window_frame()]
    as "an accept with no role builds the window again"
  assert scenes.held(loading, 2) == InRoleCheck

  let idle = scenes.takes(scenes.new(1) |> scenes.cleared, 1, 4)
  assert scenes.finds(idle, 1) == [] as "no role check is open"

  // The answer of an earlier check, on its way while the leader queued again.
  let assert finder.RoleChecking(number: earlier, ..) =
    scenes.seat(check, 2).group.finder
  let again =
    scenes.after(asked, role_ms)
    |> scenes.press(1, scenes.party_queue([10], 1))
    |> scenes.cleared
    |> scenes.tell(
      2,
      groups_rule.Finds(
        card: groups.card(2),
        ask: finder_rule.RoleAnswer(check: earlier, reply: finder_rule.Declines),
      ),
    )
  nothing("an answer of an earlier check", again)
}

pub fn a_party_change_ends_the_role_check_and_the_partys_queue_test() -> Nil {
  use <- owned_test.run(60_000)
  let checking =
    scenes.new(4)
    |> party([1, 2, 3])
    |> scenes.press(1, scenes.party_queue([11], 4))
    |> scenes.cleared
  let queued = checking |> roles([#(1, 4), #(2, 4), #(3, 4)]) |> scenes.cleared
  let group = fn(scene) { groups_rule.GroupId(scenes.group_id(scene, 1)) }
  let kick = fn(scene) {
    scenes.tell(
      scene,
      1,
      groups_rule.Kick(
        from: groups.id(1),
        group: group(scene),
        member: groups.id(3),
      ),
    )
  }
  let leaves = fn(number) {
    fn(scene) {
      scenes.tell(
        scene,
        number,
        groups_rule.Leave(from: groups.id(number), group: group(scene)),
      )
    }
  }
  list.each(
    [
      // The change, who is told, and what a queued party is told of it.
      #("a member leaves", leaves(3), [1, 2, 3], 11),
      #("a member is kicked", kick, [1, 2, 3], 11),
      #(
        "somebody joins",
        fn(scene) { scenes.invite(scene, 1, 4) },
        [1, 2, 3],
        11,
      ),
      #("the leader leaves", leaves(1), [1, 2, 3], 11),
      #("a member disconnects", scenes.disconnect(_, 3), [1, 2], 5),
      #("a member camps", scenes.camp(_, 3), [1, 2], 5),
      #("a second login", scenes.log_in(_, 3), [1, 2], 11),
    ],
    fn(row) {
      let #(why, change, told, code) = row
      list.each([#(checking, 6), #(queued, code)], fn(start) {
        let after = change(start.0)
        list.each(told, fn(number) {
          assert #(why, number, scenes.finds(after, number))
            == #(why, number, over(start.1))
        })
        assert #(why, scenes.all_held(after, [1, 2, 3], Nowhere))
          == #(why, True)
      })
    },
  )

  list.each([#(checking, InRoleCheck), #(queued, InQueue)], fn(start) {
    let promoted =
      scenes.tell(
        start.0,
        1,
        groups_rule.Promote(
          from: groups.id(1),
          group: group(start.0),
          member: groups.id(2),
        ),
      )
    assert scenes.finds(promoted, 1) == [] && scenes.finds(promoted, 2) == []
      as "a lead that passes changes nothing"
    assert scenes.all_held(promoted, [1, 2, 3], start.1)
    let left = scenes.press(promoted, 2, scenes.leave_queues())
    assert scenes.all_held(left, [1, 2, 3], Nowhere)
      as "the new leader leaves it"
  })
}

pub fn a_party_is_queued_only_for_maps_every_member_may_play_test() -> Nil {
  use <- owned_test.run(60_000)
  let at = fn(leader_level, member_level) {
    scenes.new(2)
    |> scenes.levelled(1, leader_level)
    |> scenes.levelled(2, member_level)
    |> party([1, 2])
    |> scenes.cleared
  }
  let too_low = fn(why, scene, press) {
    let after = scenes.press(scene, 1, press)
    assert #(why, scenes.finds(after, 1))
      == #(why, list.append(scenes.role_check_frames(leads: True), over(2)))
    assert #(why, scenes.finds(after, 2)) == #(why, over(2))
    assert #(why, scenes.all_held(after, [1, 2], Nowhere)) == #(why, True)
  }
  too_low("Skullcano at level 30", at(40, 30), scenes.party_queue([8], 4))
  too_low("one of two maps", at(40, 30), scenes.party_queue([11, 8], 4))
  too_low("no map of a random queue", at(50, 19), scenes.random_party_queue(4))

  let random =
    at(50, 30)
    |> scenes.press(1, scenes.random_party_queue(4))
    |> roles([#(1, 4), #(2, 4)])
  let joined =
    scenes.joined_queue_frame(
      maps: [10, 11],
      roles: 4,
      random: 1,
      as_group: 1,
      average: 45_000,
    )
  assert list.contains(scenes.finds(random, 1), joined)
    && list.contains(scenes.finds(random, 2), joined)
    as "a random queue holds the maps every member may play"

  // No two members' levels leave them without a shared map, so the service is told so.
  let asked = at(50, 50) |> scenes.press(1, scenes.random_party_queue(4))
  let assert finder.RoleChecking(number:, ..) =
    scenes.seat(asked, 2).group.finder
  let none =
    asked
    |> scenes.takes(1, 4)
    |> scenes.cleared
    |> scenes.tell(
      2,
      groups_rule.Finds(
        card: groups.card(2),
        ask: finder_rule.RoleAnswer(
          check: number,
          reply: finder_rule.Takes(roles: 4, maps: []),
        ),
      ),
    )
  assert list.contains(scenes.finds(none, 1), result(2, 0))
    && scenes.all_held(none, [1, 2], Nowhere)
    as "no map every member may play"
}

// ---- the teams ----

pub fn a_team_takes_a_party_whole_test() -> Nil {
  use <- owned_test.run(60_000)
  // Player 1 may tank, player 2 heal, and every player may do damage.
  let two_and_three =
    scenes.new(5)
    |> party_queued([11], [#(1, 1), #(2, 2)])
    |> queued_for(3, [11], 4)
    |> queued_for(4, [11], 4)
    |> queued_for(5, [11], 4)
  assert scenes.all_held(two_and_three, [1, 2, 3, 4, 5], InCheck)
    as "a party of two and three alone"
  list.each([1, 2, 3, 4, 5], fn(number) {
    assert list.contains(
      scenes.notices(two_and_three, number),
      finder_rule.MatchFound(players: 5),
    )
  })

  let three_and_two =
    scenes.new(5)
    |> party_queued([11], [#(1, 1), #(2, 2), #(3, 4)])
    |> party_queued([11], [#(4, 4), #(5, 4)])
  assert scenes.all_held(three_and_two, [1, 2, 3, 4, 5], InCheck) as "3 and 2"

  let two_and_four =
    scenes.new(6)
    |> party_queued([11], [#(1, 1), #(2, 2)])
    |> scenes.after(1000)
    |> party_queued([11], [#(3, 4), #(4, 4), #(5, 4), #(6, 4)])
  assert scenes.all_held(two_and_four, [1, 2, 3, 4, 5, 6], InQueue)
    as "a party of 4 is not split for a team of 2"
  let first = scenes.after(two_and_four, wait_ms - 1000)
  assert scenes.all_held(first, [1, 2], InCheck)
    && scenes.all_held(first, [3, 4, 5, 6], InQueue)
  assert scenes.all_held(scenes.after(first, 1000), [3, 4, 5, 6], InCheck)

  let five =
    scenes.new(5)
    |> party_queued([11], [#(1, 4), #(2, 4), #(3, 4), #(4, 4), #(5, 4)])
  assert scenes.all_held(five, [1, 2, 3, 4, 5], InCheck)
    as "a full party starts at once, with no tank and no healer"

  let shared =
    scenes.new(5)
    |> scenes.levelled(1, 40)
    |> scenes.levelled(3, 40)
    |> queued_for(1, [10, 11], 1)
    |> queued_for(2, [11], 2)
    |> queued_for(3, [8, 11], 4)
    |> queued_for(4, [11], 4)
    |> queued_for(5, [11], 4)
    |> scenes.accept_all([1, 2, 3, 4, 5])
  list.each([1, 2, 3, 4, 5], fn(number) {
    assert started_maps(shared, number) == [11] as "the map all share"
  })

  let most =
    scenes.new(2)
    |> queued_for(1, [10, 11], 4)
    |> scenes.after(1000)
    |> queued_for(2, [11], 4)
    |> scenes.after(wait_ms - 1000)
    |> scenes.accept_all([1, 2])
  assert started_maps(most, 1) == [11] && started_maps(most, 2) == [11]
    as "the map that gives the most players"

  let picks =
    list.map([0, 1, 2, 3], fn(later) {
      let alone =
        scenes.new(1)
        |> scenes.levelled(1, 50)
        |> queued_for(1, [8, 10, 11, 12], 4)
        |> scenes.after(wait_ms)
        |> scenes.after(later)
        |> scenes.accept(1)
      let assert [map] = started_maps(alone, 1)
      map
    })
  assert list.sort(picks, int.compare) == [8, 10, 11, 12]
    as "the time reaches every map"

  // A refusal of a Kel Voreth team does not hold the queue of Stormtalon's Lair.
  let refused =
    scenes.new(3)
    |> queued_for(1, [11], 4)
    |> queued_for(2, [11], 4)
    |> scenes.after(wait_ms)
    |> queued_for(3, [10], 4)
    |> scenes.refuse(2)
  let later = scenes.after(refused, wait_ms)
  assert scenes.all_held(later, [1, 3], InCheck)
  assert scenes.held(scenes.after(refused, wait_ms - 1), 1) == InQueue
    as "an entry put back waits anew"

  // Ten all of damage: each has its own wait, and one timer makes one team.
  let ten = list.repeat(Nil, 9) |> list.index_map(fn(_, index) { index + 2 })
  let many =
    list.fold(
      ten,
      scenes.new(10) |> queued_for(1, [11], 4) |> scenes.after(1000),
      fn(scene, number) { queued_for(scene, number, [11], 4) },
    )
  let due = scenes.after(many, wait_ms - 1000)
  assert scenes.all_held(due, [1, 2, 3, 4, 5], InCheck)
    && scenes.all_held(due, [6, 7, 8, 9, 10], InQueue)
}

// ---- the match of a party ----

pub fn a_match_keeps_the_largest_party_and_moves_the_others_into_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let everybody = [1, 2, 3, 4, 5]
  let matched_as = fn(why, scene, kept: List(Int)) {
    list.each(everybody, fn(number) {
      let came = case list.contains(kept, number) {
        True -> WithParty
        False -> Added
      }
      assert #(why, number, scenes.held(scene, number))
        == #(why, number, Matched(came))
    })
  }
  let one_party =
    scenes.new(5)
    |> party_queued([11], [#(1, 1), #(2, 2)])
    |> queued_for(3, [11], 4)
    |> queued_for(4, [11], 4)
    |> queued_for(5, [11], 4)
  let group = scenes.group_id(one_party, 1)
  let formed = scenes.accept_all(scenes.cleared(one_party), everybody)
  list.each(everybody, fn(number) {
    assert scenes.group_id(formed, number) == group as "the party's own number"
  })
  matched_as("one party and three strangers", formed, [1, 2])

  // The second party queued first, the first is larger.
  let two =
    scenes.new(5)
    |> party_queued([11], [#(4, 4), #(5, 4)])
    |> party_queued([11], [#(1, 1), #(2, 2), #(3, 4)])
  let larger = scenes.group_id(two, 1)
  let merged = scenes.accept_all(scenes.cleared(two), everybody)
  list.each(everybody, fn(number) {
    assert scenes.group_id(merged, number) == larger
  })
  matched_as("two parties", merged, [1, 2, 3])
  list.each([4, 5], fn(number) {
    let ids = scenes.frame_ids(merged, number)
    let after_left =
      list.drop_while(ids, fn(id) { id != group_left.message_id })
    assert list.count(ids, fn(id) { id == group_left.message_id }) == 1
      && list.contains(after_left, group_join.message_id)
      as "out of the old party, into the kept one"
  })
  assert !list.contains(scenes.frame_ids(merged, 1), group_left.message_id)
    && list.count(scenes.frame_ids(merged, 1), fn(id) {
      id == group_add.message_id
    })
    == 2
    as "the kept party is told of the two it takes in"

  let tied =
    scenes.new(5)
    |> party_queued([11], [#(3, 4), #(4, 4)])
    |> party_queued([11], [#(1, 1), #(2, 2)])
  let earlier = scenes.group_id(tied, 3)
  let tied = tied |> queued_for(5, [11], 4) |> scenes.accept_all(everybody)
  assert scenes.group_id(tied, 1) == earlier as "on a tie the earlier queued"
  matched_as("two parties of a size", tied, [3, 4])

  // One party and nobody else is not a player alone.
  let whole =
    scenes.new(5)
    |> party_queued([11], [#(1, 4), #(2, 4), #(3, 4), #(4, 4), #(5, 4)])
    |> scenes.accept_all(everybody)
  matched_as("one party of five", whole, everybody)
  let away = scenes.disconnect(whole, 1)
  assert scenes.held(away, 1) == Matched(WithParty)
  let out =
    scenes.tell(
      whole,
      2,
      groups_rule.Leave(
        from: groups.id(2),
        group: groups_rule.GroupId(scenes.group_id(whole, 2)),
      ),
    )
  assert scenes.held(out, 2) == Nowhere

  // A member leaves the match and stays; an added player leaves the party too.
  // The match is finished first, so that nobody who leaves it is barred.
  let formed = scenes.finishes(formed, 1) |> scenes.cleared
  let stayed = scenes.press(formed, 2, scenes.leave_match())
  assert scenes.held(stayed, 2) == Nowhere
    && scenes.group_id(stayed, 2) == group
  assert scenes.finds(stayed, 2) == scenes.left_frames()
  let gone = scenes.press(stayed, 3, scenes.leave_match())
  assert scenes.held(gone, 3) == Nowhere && scenes.group_id(gone, 3) == 0
  let again =
    list.fold([1, 4, 5], gone, fn(scene, number) {
      scenes.press(scene, number, scenes.leave_match())
    })
  assert scenes.group_id(again, 1) == group
    && scenes.group_id(again, 2) == group
  let again =
    again
    |> scenes.cleared
    |> scenes.press(1, scenes.party_queue([11], 4))
  assert scenes.all_held(again, [1, 2], InRoleCheck) as "the party queues again"
}

pub fn a_refused_ready_check_takes_the_whole_party_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let check =
    scenes.new(3)
    |> party_queued([11], [#(1, 4), #(2, 4)])
    |> queued_for(3, [11], 4)
    |> scenes.after(wait_ms)
    |> scenes.cleared
  assert scenes.all_held(check, [1, 2, 3], InCheck)
  let out = fn(why, scene, party_told, other_told) {
    assert #(why, scenes.finds(scene, 1), scenes.finds(scene, 2))
      == #(why, party_told, party_told)
    assert #(why, scenes.finds(scene, 3)) == #(why, other_told)
    assert #(
        why,
        scenes.all_held(scene, [1, 2], Nowhere),
        scenes.held(scene, 3),
      )
      == #(why, True, InQueue)
  }
  out(
    "one member refuses",
    scenes.refuse(check, 2),
    scenes.dropped_frames(12),
    scenes.cancelled_frames(),
  )
  let silent = check |> scenes.accept_all([1, 3]) |> scenes.after(ready_ms)
  let accepts = [scenes.accepted_frame(), scenes.accepted_frame()]
  assert scenes.finds(silent, 1)
    == list.append(accepts, scenes.dropped_frames(12))
  assert scenes.finds(silent, 2)
    == list.append(accepts, scenes.dropped_frames(12))
  assert scenes.finds(silent, 3)
    == list.append(accepts, scenes.cancelled_frames())
    as "one member is silent"
  assert scenes.all_held(silent, [1, 2], Nowhere)
    && scenes.held(silent, 3) == InQueue

  let away = scenes.disconnect(check, 2)
  assert scenes.finds(away, 1) == scenes.dropped_frames(5)
    as "a member goes offline"
  assert scenes.finds(away, 3) == scenes.cancelled_frames()
  assert scenes.held(away, 1) == Nowhere && scenes.held(away, 3) == InQueue
  let camped = scenes.camp(check, 2)
  assert scenes.finds(camped, 1) == scenes.dropped_frames(5) as "a member camps"
  let again = scenes.log_in(check, 2)
  assert scenes.finds(again, 1) == scenes.dropped_frames(11)
    as "a second login leaves nobody offline"
}

/// Whether the service logs what the player's connection tells it, and sends nothing.
fn only_logged(
  scene: Scene,
  number: Int,
  ask: finder_rule.Ask(groups_rule.Identity),
) -> Bool {
  let assert Some(connection) = scenes.seat(scene, number).connection
  let #(_, done) =
    groups.told_at(
      state: scene.service,
      connection:,
      command: groups_rule.Finds(card: groups.card(number), ask:),
      at_ms: scene.now_ms,
    )
  support.effects_but_logs(done) == [] && support.effects_of(done) != []
}

pub fn only_the_leader_leaves_a_partys_queue_test() -> Nil {
  use <- owned_test.run(60_000)
  let checking =
    scenes.new(2)
    |> party([1, 2])
    |> scenes.press(1, scenes.party_queue([11], 4))
    |> scenes.cleared
  let queued = checking |> roles([#(1, 4), #(2, 4)]) |> scenes.cleared
  let check = scenes.after(queued, wait_ms) |> scenes.cleared
  list.each(
    [
      #("0x5b4", scenes.leave_queues()),
      #("0x5b5", scenes.leave_queue(match_type.Dungeon)),
      #("0x5b6", scenes.leave_party_queue()),
    ],
    fn(button) {
      let #(why, asked) = button
      list.each(
        [
          #(checking, InRoleCheck, over(6)),
          #(queued, InQueue, over(11)),
          #(check, InCheck, scenes.dropped_frames(11)),
        ],
        fn(place) {
          let #(scene, held, told) = place
          let by_member = scenes.press(scene, 2, asked)
          assert #(why, held, scenes.finds(by_member, 1)) == #(why, held, [])
          assert #(why, held, scenes.finds(by_member, 2)) == #(why, held, [])
          assert #(why, scenes.all_held(by_member, [1, 2], held))
            == #(why, True)
          assert #(why, held, only_logged(scene, 2, finder_rule.LeaveQueue))
            == #(why, held, True)
          let by_leader = scenes.press(scene, 1, asked)
          assert #(why, held, scenes.finds(by_leader, 1)) == #(why, held, told)
          assert #(why, held, scenes.finds(by_leader, 2)) == #(why, held, told)
          assert #(why, scenes.all_held(by_leader, [1, 2], Nowhere))
            == #(why, True)
        },
      )
    },
  )
}

pub fn the_average_wait_is_of_the_last_matches_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players 1 and 2 queue `gap` apart, are a team when 1's wait ends, accept `late` after it
  // and both leave the finished match, so that neither is barred.
  let match = fn(scene, gap, late) {
    scene
    |> queued_for(1, [11], 4)
    |> scenes.after(gap)
    |> queued_for(2, [11], 4)
    |> scenes.after(wait_ms - gap)
    |> scenes.after(late)
    |> scenes.accept_all([1, 2])
    |> scenes.finishes(1)
    |> scenes.press(1, scenes.leave_match())
  }
  // The average player 3 is told as it queues.
  let told = fn(why, scene, average) {
    let asked = scene |> scenes.cleared |> queued_for(3, [10], 4)
    assert #(why, scenes.finds(asked, 3))
      == #(why, [
        scenes.joined_queue_frame(
          maps: [10],
          roles: 4,
          random: 0,
          as_group: 0,
          average:,
        ),
        scenes.waiting_state(),
      ])
  }
  let fresh = scenes.new(3)
  told("none yet", fresh, 45_000)

  let alone =
    fresh
    |> queued_for(1, [11], 4)
    |> scenes.after(wait_ms)
    |> scenes.after(5000)
    |> scenes.accept_all([1])
  told("a match of one entry is not counted", alone, 45_000)
  let one_party =
    fresh
    |> party_queued([11], [#(1, 4), #(2, 4)])
    |> scenes.after(wait_ms)
    |> scenes.after(5000)
    |> scenes.accept_all([1, 2])
  told("nor a party alone", one_party, 45_000)

  let first = match(fresh, 40_000, 0)
  told("each entry of a match gives a wait", first, 25_000)
  let more =
    list.fold([1, 2, 3, 4, 5], first, fn(scene, _) { match(scene, 0, 10_000) })
  told("the last 10", more, 55_000)
}
