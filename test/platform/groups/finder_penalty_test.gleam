//// The queue penalty of a player who walks out of an unfinished dungeon of the group finder,
//// through the groups service's rule and each player's group feature
//// (`support/finder_scene_support`), the service's timers driven by the test. Expected values
//// come from these places.
//// - `opcode.0x5d9`: sixteen times in milliseconds by match type; 0 is no penalty.
//// - `Spell4.pve_deserter`: 900,000 ms.
//// - `MatchMakingLib.MatchQueueResult`: 14 unable to queue.
//// - Who is barred: a player who leaves or is voted out of an unfinished match while another
////   player of it is in the world. Jim's decision for a player alone, the rest this project's
////   guess.

import genesis_prime/platform/groups/finder_rule.{InQueue, Matched, Nowhere}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

const penalty_ms = 900_000

/// The penalty frames the player was sent.
fn penalties(scene: Scene, number: Int) -> List(Frame) {
  list.filter(scenes.frames(scene, number), fn(frame) {
    frame.message_id == 0x5d9
  })
}

/// Player `number` queues again, and is refused as barred with `left_ms` to go.
fn refused(why: String, scene: Scene, number: Int, left_ms: Int) -> Nil {
  let again = scenes.queue(scenes.cleared(scene), number)
  assert #(why, scenes.finds(again, number))
    == #(why, [
      scenes.result_frame(result: 14, status: 0),
      scenes.penalty_frame(left_ms),
    ])
  assert #(why, scenes.held(again, number)) == #(why, Nowhere)
}

/// Player `number` queues again and is taken.
fn queues(why: String, scene: Scene, number: Int) -> Nil {
  let again = scenes.queue(scenes.cleared(scene), number)
  assert #(why, number, scenes.held(again, number)) == #(why, number, InQueue)
}

pub fn walking_out_of_an_unfinished_dungeon_bars_the_queue_test() -> Nil {
  use <- owned_test.run(60_000)
  let three = scenes.matched(seats: 4, players: 3)
  let party = scenes.matched_with_party()
  let group = fn(scene) { groups_rule.GroupId(scenes.group_id(scene, 1)) }
  let leaves = fn(scene, number) {
    scenes.tell(
      scene,
      number,
      groups_rule.Leave(from: groups.id(number), group: group(scene)),
    )
  }
  // Each row: who walked out, and who is barred of the players 1 to 4.
  list.each(
    [
      #(
        "by the panel, a player the finder added",
        scenes.press(three, 3, scenes.leave_match()),
        [3],
        [1, 2],
      ),
      #(
        "by the panel, a player of the queued party",
        scenes.press(party, 2, scenes.leave_match()),
        [2],
        [1, 3, 4],
      ),
      #("leaving the party", leaves(three, 3), [3], [1, 2]),
      #("leaving the queued party", leaves(party, 2), [2], [1, 3, 4]),
      #(
        "disbanding it",
        scenes.tell(
          party,
          1,
          groups_rule.Disband(from: groups.id(1), group: group(party)),
        ),
        [1],
        [2, 3, 4],
      ),
      #(
        "voted out",
        three |> scenes.start_kick(1, 3) |> scenes.kick_vote(2, 3, True),
        [3],
        [1, 2],
      ),
    ],
    fn(row) {
      let #(why, after, barred, free) = row
      list.each(barred, fn(number) {
        assert #(why, number, penalties(after, number))
          == #(why, number, [scenes.penalty_frame(penalty_ms)])
        refused(why, after, number, penalty_ms)
      })
      list.each(free, fn(number) {
        assert #(why, number, penalties(after, number)) == #(why, number, [])
      })
    },
  )

  // Each row: the scene after, and the players who are not barred and may queue.
  let leave = fn(scene, number) {
    scenes.press(scene, number, scenes.leave_match())
  }
  let pair = scenes.matched(seats: 2, players: 2)
  let free = [
    #("from a finished match", leave(scenes.finishes(three, 1), 2), [2]),
    #("a match of one", leave(scenes.matched(seats: 1, players: 1), 1), [1]),
    #(
      "the others all gone",
      leave(three |> scenes.disconnect(2) |> scenes.disconnect(3), 1),
      [1],
    ),
    #("the party ended around it", leaves(pair, 2), [1]),
    #(
      "a passed vote to disband",
      three |> scenes.start_disband(1) |> scenes.disband_vote(2, True),
      [1, 2, 3],
    ),
    #(
      "invited to the party, not the match",
      leaves(scenes.invite(three, 1, 4), 4),
      [4],
    ),
    #(
      "a refused ready window",
      scenes.new(2)
        |> scenes.queue(1)
        |> scenes.queue(2)
        |> scenes.after(45_000)
        |> scenes.refuse(2),
      [2],
    ),
  ]
  list.each(free, fn(row) {
    let #(why, after, players) = row
    list.each(players, fn(number) {
      assert #(why, number, penalties(after, number)) == #(why, number, [])
      queues(why, after, number)
    })
  })

  // A disconnect and a camp keep the player's place.
  list.each(
    [
      #("disconnected", scenes.disconnect(three, 1)),
      #("camped", scenes.camp(three, 1)),
    ],
    fn(row) {
      let #(why, away) = row
      let back = scenes.log_in(scenes.cleared(away), 1)
      assert #(why, penalties(back, 1), scenes.held(back, 1))
        == #(why, [], Matched(finder_rule.Added))
    },
  )
}

pub fn a_barred_player_cannot_queue_until_the_time_is_over_test() -> Nil {
  use <- owned_test.run(60_000)
  let barred =
    scenes.matched(seats: 4, players: 3)
    |> scenes.press(3, scenes.leave_match())
    |> scenes.arrive(3, scenes.open_world)
    |> scenes.cleared
  let result = scenes.result_frame(result: 14, status: 0)
  let alone = scenes.queue(barred, 3)
  assert scenes.finds(alone, 3) == [result, scenes.penalty_frame(penalty_ms)]
  let random = scenes.press(barred, 3, scenes.random_queue(4))
  assert scenes.finds(random, 3) == [result, scenes.penalty_frame(penalty_ms)]
  assert scenes.held(random, 3) == Nowhere

  // A party waits with any barred member.
  let party = barred |> scenes.invite(4, 3) |> scenes.cleared
  let queued = scenes.press(party, 4, scenes.queue_as_group_asked())
  assert scenes.finds(queued, 4) == [result] as "the leader is told alone"
  assert scenes.finds(queued, 3) == [scenes.penalty_frame(penalty_ms)]
  assert scenes.held(queued, 4) == Nowhere

  // A target away when its vote passes finds the wait at its next login.
  let gone =
    scenes.matched(seats: 3, players: 3)
    |> scenes.start_kick(1, 2)
    |> scenes.disconnect(2)
    |> scenes.kick_vote(3, 2, True)
  assert scenes.held(gone, 2) == Nowhere
  let back = scenes.log_in(scenes.cleared(gone), 2)
  assert penalties(back, 2) == [scenes.penalty_frame(penalty_ms)]

  // The time runs through a camp and a new login.
  let waited = scenes.after(barred, 1000)
  list.each(
    [
      #("camped", scenes.camp(waited, 3)),
      #("disconnected", scenes.disconnect(waited, 3)),
    ],
    fn(row) {
      let #(why, away) = row
      let back = scenes.log_in(scenes.cleared(away), 3)
      assert #(why, penalties(back, 3))
        == #(why, [scenes.penalty_frame(penalty_ms - 1000)])
      refused(why, back, 3, penalty_ms - 1000)
    },
  )

  let nearly = scenes.after(barred, penalty_ms - 1)
  assert penalties(nearly, 3) == []
  refused("a millisecond to go", nearly, 3, 1)
  let over = scenes.after(scenes.cleared(nearly), 1)
  assert penalties(over, 3) == [scenes.penalty_frame(0)]
  queues("the time over", over, 3)
  let back = over |> scenes.camp(3) |> scenes.cleared |> scenes.log_in(3)
  assert penalties(back, 3) == [] as "a login with no penalty says nothing"
}
