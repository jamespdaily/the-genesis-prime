//// The queue, the ready check and the match of the group finder, through the groups service's
//// rule and each player's group feature (`support/finder_scene_support`), the service's timers
//// driven by the test. Expected values come from these places.
//// - `opcode.0x5ca`, `0x5cc`, `0x5bc`, `0x5e1`, `0x5e3`: the frames of a ready check.
//// - `GameFormula.618`: the ready window, 60,000 ms.
//// - The wait of 45,000 ms for a full team, after which a team starts with whoever is queued,
////   even one, is bezgelor's value and Jim's decision: a guess.
//// - That the number of 0x5ca counts its receiver is a guess.
//// - `groups_rule` `remove_member`, `drop_group`: the ways out of a party.
//// - That a player who joins a party leaves the finder is this project's guess.

import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/data/message/group_join
import genesis_prime/data/message/match_type
import genesis_prime/platform/groups/finder_rule.{
  Added, Alone, InCheck, InQueue, Matched, Nowhere,
}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/dungeon_scene_support
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

const wait_ms = 45_000

const ready_ms = 60_000

fn queued(scene: Scene, numbers: List(Int)) -> Scene {
  list.fold(numbers, scene, scenes.queue)
}

/// Whether each of the players is in a ready check.
fn checked(scene: Scene, numbers: List(Int)) -> Bool {
  scenes.all_held(scene, numbers, InCheck)
}

fn waiting(scene: Scene, numbers: List(Int)) -> Bool {
  scenes.all_held(scene, numbers, InQueue)
}

fn last(frames: List(Frame), count: Int) -> List(Frame) {
  list.drop(frames, list.length(frames) - count)
}

pub fn a_team_is_ready_when_full_or_when_the_wait_is_over_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = scenes.new(5)
  let all = [1, 2, 3, 4, 5]
  let full =
    fresh
    |> scenes.queue_as(1, 1)
    |> scenes.queue_as(2, 2)
    |> queued([3, 4, 5])
  assert checked(full, all) as "a tank, a healer and three damage: at once"
  list.each(all, fn(number) {
    assert last(scenes.finds(full, number), 2) == scenes.found_frames(5)
  })

  let short = fn(why, scene, numbers) {
    let before = scenes.after(scene, wait_ms - 1)
    assert #(why, waiting(before, numbers)) == #(why, True)
    let due = scenes.after(before, 1)
    assert #(why, checked(due, numbers)) == #(why, True)
    list.each(numbers, fn(number) {
      assert #(why, last(scenes.finds(due, number), 2))
        == #(why, scenes.found_frames(list.length(numbers)))
    })
  }
  short(
    "five without a tank",
    fresh |> scenes.queue(1) |> scenes.queue_as(2, 2) |> queued([3, 4, 5]),
    all,
  )
  short("two", queued(fresh, [1, 2]), [1, 2])
  short("one", queued(fresh, [1]), [1])

  let cancelled =
    queued(fresh, [1, 2]) |> scenes.after(wait_ms) |> scenes.refuse(2)
  short("just after a cancelled check", cancelled, [1])
  let refilled =
    cancelled
    |> scenes.queue_as(2, 2)
    |> scenes.queue_as(3, 1)
    |> queued([4, 5])
  assert checked(refilled, all) as "a full team does not wait"
}

pub fn every_accept_is_told_to_all_and_the_last_starts_the_match_test() -> Nil {
  use <- owned_test.run(60_000)
  let check =
    scenes.new(2)
    |> queued([1, 2])
    |> scenes.after(wait_ms)
    |> scenes.cleared
  let first = scenes.accept(check, 1)
  list.each([1, 2], fn(number) {
    assert scenes.frames(first, number) == [scenes.accepted_frame()]
  })
  let both = scenes.accept(first, 2)
  let group = scenes.group_id(both, 1)
  assert group != 0 && scenes.group_id(both, 2) == group as "one party"
  list.each([1, 2], fn(number) {
    assert scenes.finds(both, number)
      == [
        scenes.accepted_frame(),
        scenes.accepted_frame(),
        ..scenes.joined_frames()
      ]
    let ids = scenes.frame_ids(both, number)
    let before_the_match = list.take_while(ids, fn(id) { id != 0x5c6 })
    assert list.count(ids, fn(id) { id == group_join.message_id }) == 1
      && list.contains(before_the_match, group_join.message_id)
      as "one roster, before the match"
    assert scenes.held(both, number) == Matched(Added)
    assert scenes.moves(both, number)
      == [
        group.Enters(
          copy: dungeon_scene_support.group_copy(group),
          entering: finder.AsItIs,
        ),
      ]
  })

  let alone =
    scenes.new(1)
    |> queued([1])
    |> scenes.after(wait_ms)
    |> scenes.cleared
    |> scenes.accept(1)
  assert scenes.finds(alone, 1)
    == [scenes.accepted_frame(), ..scenes.joined_frames()]
  assert scenes.group_id(alone, 1) == 0 as "one player alone gets no party"
  assert !list.any(scenes.frames(alone, 1), fn(frame) {
    frame.message_id == group_join.message_id
  })
  assert scenes.held(alone, 1) == Matched(Alone)
  assert scenes.moves(alone, 1)
    == [
      group.Enters(
        copy: scenes.own_copy(1),
        entering: finder.ResetFirst(started_unix_ms: 45_000),
      ),
    ]
}

pub fn whoever_leaves_a_ready_check_is_freed_and_the_rest_wait_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players 1 and 2 in a ready check, 3 in no queue.
  let check =
    scenes.new(3)
    |> queued([1, 2])
    |> scenes.after(wait_ms)
    |> scenes.cleared
  assert checked(check, [1, 2])
  let out = fn(why, scene: Scene, told_two, told_one) {
    assert #(why, scenes.finds(scene, 2)) == #(why, told_two)
    assert #(why, scenes.finds(scene, 1)) == #(why, told_one)
    assert #(why, scenes.held(scene, 2), scenes.held(scene, 1))
      == #(why, Nowhere, InQueue)
  }
  let one_cancelled = scenes.cancelled_frames()
  out(
    "refused",
    scenes.refuse(check, 2),
    scenes.dropped_frames(12),
    one_cancelled,
  )
  out(
    "silent for the whole window",
    check |> scenes.accept(1) |> scenes.after(ready_ms),
    [scenes.accepted_frame(), ..scenes.dropped_frames(12)],
    [scenes.accepted_frame(), ..one_cancelled],
  )
  out(
    "accepted, then left the queue",
    check |> scenes.accept(2) |> scenes.press(2, scenes.leave_queues()),
    [scenes.accepted_frame(), ..scenes.dropped_frames(11)],
    [scenes.accepted_frame(), ..one_cancelled],
  )
  out(
    "left the queue of the match type",
    scenes.press(check, 2, scenes.leave_queue(match_type.Dungeon)),
    scenes.dropped_frames(11),
    one_cancelled,
  )
  out(
    "joined a party",
    scenes.invite(check, 3, 2),
    scenes.dropped_frames(11),
    one_cancelled,
  )
  let gone = fn(why, scene: Scene) {
    assert #(why, scenes.finds(scene, 1)) == #(why, one_cancelled)
    assert #(why, scenes.held(scene, 2), scenes.held(scene, 1))
      == #(why, Nowhere, InQueue)
  }
  gone("disconnected", scenes.disconnect(check, 2))
  gone("camped", scenes.camp(check, 2))
  let again = scenes.log_in(check, 2)
  gone("a second login", again)
  assert scenes.finds(again, 2) == []

  // The answer and the window's end, in either order.
  let timed_out =
    check |> scenes.accept(1) |> scenes.after(ready_ms) |> scenes.cleared
  let late = scenes.accept(timed_out, 2)
  assert scenes.finds(late, 1) == [] && scenes.finds(late, 2) == []
    as "an accept after the window's end changes nothing"
  assert scenes.held(late, 2) == Nowhere && scenes.held(late, 1) == InQueue
  let in_time =
    check
    |> scenes.accept(1)
    |> scenes.after(ready_ms - 1)
    |> scenes.accept(2)
    |> scenes.cleared
    |> scenes.after(1)
  assert scenes.finds(in_time, 1) == [] && scenes.finds(in_time, 2) == []
    as "the window's timer of a started match does nothing"
  assert scenes.held(in_time, 1) == Matched(Added)
  let silent = scenes.after(check, ready_ms)
  assert scenes.held(silent, 1) == Nowhere && scenes.held(silent, 2) == Nowhere
    as "neither answered"

  // The rest keep their first queue time: the ones who queued first are taken first.
  let kept =
    scenes.new(7)
    |> scenes.queue_as(1, 1)
    |> scenes.queue_as(2, 2)
    |> queued([3, 4, 5])
    |> scenes.after(1000)
    |> queued([6, 7])
    |> scenes.refuse(3)
  assert checked(kept, [1, 2, 4, 5, 6]) && waiting(kept, [7])
}

pub fn a_queued_player_who_joins_a_party_leaves_the_queue_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = scenes.new(3)
  let dropped = [
    scenes.result_frame(result: 11, status: 0),
    scenes.idle_state(),
  ]
  let left = fn(why, scene: Scene, number, frames) {
    assert #(why, scenes.finds(scene, number), scenes.held(scene, number))
      == #(why, frames, Nowhere)
  }
  left(
    "invited",
    fresh |> queued([2]) |> scenes.cleared |> scenes.invite(3, 2),
    2,
    dropped,
  )
  left(
    "inviting",
    fresh |> queued([1]) |> scenes.cleared |> scenes.invite(1, 3),
    1,
    dropped,
  )
  let alone =
    fresh
    |> queued([1])
    |> scenes.after(wait_ms)
    |> scenes.accept_all([1])
    |> scenes.arrive(1, scenes.own_copy(1))
    |> scenes.cleared
  assert scenes.held(alone, 1) == Matched(Alone)
  list.each(
    [
      #("alone, invited", scenes.invite(alone, 2, 1)),
      #("alone, inviting", scenes.invite(alone, 1, 2)),
    ],
    fn(row) {
      let #(why, joined) = row
      left(why, joined, 1, scenes.left_frames())
      assert #(why, scenes.moves(joined, 1)) == #(why, [])
    },
  )

  let pair =
    fresh
    |> queued([1, 2])
    |> scenes.after(wait_ms)
    |> scenes.accept_all([1, 2])
    |> scenes.cleared
  let joined = scenes.invite(pair, 1, 3)
  assert scenes.group_id(joined, 3) == scenes.group_id(joined, 1)
    as "the third player is in the party"
  assert scenes.finds(joined, 3) == [] && scenes.held(joined, 3) == Nowhere
    as "and not in the match"
  assert scenes.held(joined, 1) == Matched(Added)
}

pub fn every_way_out_of_a_party_ends_the_match_for_that_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = scenes.new(3)
  let three =
    fresh
    |> queued([1, 2, 3])
    |> scenes.after(wait_ms)
    |> scenes.accept_all([1, 2, 3])
    |> scenes.cleared
  let group = groups_rule.GroupId(scenes.group_id(three, 1))
  list.each([1, 2, 3], fn(number) {
    assert scenes.held(three, number) == Matched(Added)
  })
  // A player of `barred` walked out of an unfinished match while another was
  // connected, so it is told of its wait first.
  let out = fn(why, scene: Scene, gone, barred, kept) {
    list.each(gone, fn(number) {
      let told = case list.contains(barred, number) {
        True -> [
          scenes.penalty_frame(finder_rule.penalty_ms),
          ..scenes.left_frames()
        ]
        False -> scenes.left_frames()
      }
      assert #(
          why,
          number,
          scenes.finds(scene, number),
          scenes.held(scene, number),
        )
        == #(why, number, told, Nowhere)
    })
    list.each(kept, fn(number) {
      assert #(
          why,
          number,
          scenes.finds(scene, number),
          scenes.held(scene, number),
        )
        == #(why, number, [], Matched(Added))
    })
  }
  out(
    "leaves",
    scenes.tell(three, 2, groups_rule.Leave(from: groups.id(2), group:)),
    [2],
    [2],
    [1, 3],
  )
  // A connected player of an unfinished match is kicked by a vote alone.
  let finished = scenes.finishes(three, 1) |> scenes.cleared
  out(
    "is kicked",
    scenes.tell(
      finished,
      1,
      groups_rule.Kick(from: groups.id(1), group:, member: groups.id(2)),
    ),
    [2],
    [],
    [1, 3],
  )
  out(
    "disbanded",
    scenes.tell(three, 1, groups_rule.Disband(from: groups.id(1), group:)),
    [1, 2, 3],
    [1],
    [],
  )
  let pair =
    fresh
    |> queued([1, 2])
    |> scenes.after(wait_ms)
    |> scenes.accept_all([1, 2])
    |> scenes.cleared
  let small = groups_rule.GroupId(scenes.group_id(pair, 1))
  out(
    "the last one left",
    scenes.tell(pair, 2, groups_rule.Leave(from: groups.id(2), group: small)),
    [1, 2],
    [2],
    [],
  )
  let empty = pair |> scenes.disconnect(1) |> scenes.disconnect(2)
  assert scenes.held(empty, 1) == Nowhere && scenes.held(empty, 2) == Nowhere
    as "a party with nobody online is dropped, and its match with it"
  let back = empty |> scenes.log_in(1)
  assert scenes.finds(back, 1) == []
}
