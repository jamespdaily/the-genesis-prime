//// The votes of a group finder match, through the groups service's rule and each player's group
//// feature (`support/finder_scene_support`), the service's timers driven by the test. Expected
//// values come from these places.
//// - `opcode.0x614`, `0x60d`, `0x612`, `0x61a`, `0x616`: a vote to kick, and its refusal.
//// - `opcode.0x621`, `0x61f`, `0x623`: a vote to disband, and its refusal.
//// - `opcode.0x42d`, `0x450`, `0x443`: a group left, a member removed, an action refused.
//// - `MatchMakingLib.MatchQueueResult`: 10 invalid team member, 18 cannot kick yourself, 19 a
////   kick vote runs, 20 and 30 the asker's wait, 24 the match's wait, 29 a disband vote runs,
////   33 disband not allowed, 40 the asker is not in the match, 46 vote kick disabled.
//// - `GroupFlags.kick_vote`: bit 3 of the group's flags lets a member start a vote to kick.
//// - bezgelor's values: a vote of 30,000 ms, more than half of the voters, 3 players for a
////   kick, the starter's wait of 300,000 ms and the match's of 60,000 ms.
//// - This project's guesses: one vote at a time in a match, a disband vote of those connected,
////   no wait after a cancelled vote, and no kick without a vote of a connected player of an
////   unfinished match.

import genesis_prime/character/group/group
import genesis_prime/data/message/group_action_result
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_remove_reason
import genesis_prime/platform/groups/finder_rule.{InQueue, Matched, Nowhere}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import gleam/list
import gleam/option.{Some}
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

/// The frames that end or start a vote, and what follows a player out of its match.
const kick_frames = [0x614, 0x60d, 0x612, 0x61a, 0x616]

const disband_frames = [0x621, 0x61f, 0x623]

/// The player's move out of its match and party: 0x5c0, 0x42d, 0x5dc, 0x5e3, and the countdown
/// 0x689.
const out_frames = [0x5c0, 0x42d, 0x5dc, 0x5e3, 0x689]

/// Each of the players was sent exactly `frames` of the finder.
fn all_sent(
  why: String,
  scene: Scene,
  numbers: List(Int),
  frames: List(Frame),
) -> Nil {
  list.each(numbers, fn(number) {
    assert #(why, number, scenes.finds(scene, number)) == #(why, number, frames)
  })
}

pub fn a_vote_the_match_does_not_allow_is_refused_with_its_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let answered = fn(why, scene, by, press: fn(Scene, Int) -> Scene, frame) {
    let after = press(scenes.cleared(scene), by)
    assert #(why, scenes.finds(after, by)) == #(why, [frame])
  }
  let kick = fn(why, scene, by, target, frame) {
    answered(
      why,
      scene,
      by,
      fn(scene, by) { scenes.start_kick(scene, by, target) },
      frame,
    )
  }
  let disband = fn(why, scene, by, frame) {
    answered(why, scene, by, scenes.start_disband, frame)
  }
  let refused = fn(result) { scenes.kick_refused_frame(result:, wait: 0) }
  let barred = fn(result, wait) { scenes.kick_refused_frame(result:, wait:) }
  let no_disband = fn(result, wait) {
    scenes.disband_refused_frame(result:, wait:)
  }
  let started = fn(by, target) { scenes.kick_started_frame(by:, on: target) }

  let three = scenes.matched(seats: 4, players: 3)
  let two = scenes.matched(seats: 2, players: 2)
  kick("no match", scenes.new(2), 1, 2, refused(40))
  kick("a match of two", two, 1, 2, refused(46))
  kick("a match of three", three, 1, 2, started(1, 2))
  let finished = scenes.finishes(three, 1)
  kick("a finished match", finished, 1, 2, refused(46))
  disband("a finished match", finished, 1, no_disband(33, 0))
  kick("oneself", three, 1, 1, refused(18))
  kick("a player not in the match", three, 1, 4, refused(10))

  let kicking = scenes.start_kick(three, 1, 2)
  kick("a kick vote runs", kicking, 3, 1, refused(19))
  disband("a kick vote runs", kicking, 3, no_disband(29, 0))
  let disbanding = scenes.start_disband(three, 1)
  kick("a disband vote runs", disbanding, 3, 2, refused(19))
  disband("a disband vote runs", disbanding, 3, no_disband(29, 0))

  // A vote to kick that failed: its starter waits five minutes, the match one.
  let failed = kicking |> scenes.kick_vote(3, 2, False)
  kick("the starter's wait", failed, 1, 2, barred(20, 300_000))
  kick("the match's wait", failed, 3, 1, barred(24, 60_000))
  let waited = scenes.after(failed, 59_999)
  kick("a millisecond of the match's wait", waited, 3, 1, barred(24, 1))
  kick("the match's wait over", scenes.after(waited, 1), 3, 1, started(3, 1))
  let waited = scenes.after(failed, 299_999)
  kick("a millisecond of the starter's wait", waited, 1, 2, barred(20, 1))
  kick("the starter's wait over", scenes.after(waited, 1), 1, 2, started(1, 2))

  // A vote to kick that passed leaves the same waits.
  let passed =
    scenes.matched(seats: 5, players: 5)
    |> scenes.start_kick(1, 2)
    |> scenes.kick_vote(3, 2, True)
    |> scenes.kick_vote(4, 2, True)
  kick("the starter's wait after a pass", passed, 1, 3, barred(20, 300_000))
  kick("the match's wait after a pass", passed, 3, 4, barred(24, 60_000))

  let failed =
    disbanding
    |> scenes.disband_vote(2, False)
    |> scenes.disband_vote(3, False)
  disband("the starter's wait", failed, 1, no_disband(30, 300_000))
  disband("nobody else's wait", failed, 2, scenes.disband_started_frame())
  let waited = scenes.after(failed, 299_999)
  disband("a millisecond of it", waited, 1, no_disband(30, 1))
  disband("over", scenes.after(waited, 1), 1, scenes.disband_started_frame())

  // A cancelled vote leaves no wait.
  let four = scenes.matched(seats: 4, players: 4)
  let group = groups_rule.GroupId(scenes.group_id(four, 1))
  let leaves = groups_rule.Leave(from: groups.id(3), group:)
  kick(
    "after a cancelled vote to kick",
    four |> scenes.start_kick(1, 2) |> scenes.tell(3, leaves),
    1,
    2,
    started(1, 2),
  )
  disband(
    "after a cancelled vote to disband",
    four |> scenes.start_disband(1) |> scenes.tell(3, leaves),
    1,
    scenes.disband_started_frame(),
  )
}

pub fn a_kick_vote_passes_with_more_than_half_of_the_others_test() -> Nil {
  use <- owned_test.run(60_000)
  let joined = scenes.new(2) |> scenes.invite(1, 2)
  let assert [flags] =
    list.filter_map(scenes.frames(joined, 2), fn(frame) {
      case
        frame.message_id == group_join.message_id,
        group_join.decode(frame.body)
      {
        True, Ok(message) -> Ok(message.group.group_flags)
        _, _ -> Error(Nil)
      }
    })
    as "the party is joined once"
  assert flags == 9 as "every party lets a member start a vote to kick"

  let three = scenes.matched(seats: 3, players: 3) |> scenes.start_kick(1, 2)
  all_sent("the voters", three, [1, 3], [scenes.kick_started_frame(1, 2)])
  all_sent("not the target", three, [2], [])
  let passed = scenes.kick_vote(scenes.cleared(three), 3, 2, True)
  list.each([1, 3], fn(number) {
    assert scenes.ids_of(passed, number, kick_frames) == [0x61a]
  })
  assert scenes.held(passed, 2) == Nowhere

  let five =
    scenes.matched(seats: 6, players: 5)
    |> scenes.start_kick(1, 2)
  all_sent("the voters", five, [1, 3, 4, 5], [scenes.kick_started_frame(1, 2)])
  all_sent("not the target, nor a stranger", five, [2, 6], [])
  let two_of_four = five |> scenes.cleared |> scenes.kick_vote(3, 2, True)
  all_sent("two of four", two_of_four, [1, 3, 4, 5], [])
  // None of these counts, and any would pass the vote if it did.
  let ignored =
    two_of_four
    |> scenes.kick_vote(2, 2, True)
    |> scenes.kick_vote(1, 2, True)
    |> scenes.kick_vote(3, 2, True)
    |> scenes.kick_vote(4, 5, True)
    |> scenes.kick_vote(6, 2, True)
  all_sent("votes that count for nothing", ignored, [1, 2, 3, 4, 5, 6], [])
  assert scenes.held(ignored, 2) == Matched(finder_rule.Added)
  let meanwhile = scenes.start_disband(ignored, 3)
  all_sent("a disband asked meanwhile", meanwhile, [3], [
    scenes.disband_refused_frame(result: 29, wait: 0),
  ])
  let passed = scenes.kick_vote(scenes.cleared(ignored), 4, 2, True)
  list.each([1, 3, 4, 5], fn(number) {
    assert scenes.ids_of(passed, number, kick_frames) == [0x61a]
  })
  assert scenes.held(passed, 2) == Nowhere

  let noes =
    five
    |> scenes.cleared
    |> scenes.kick_vote(3, 2, False)
  all_sent("one no of four", noes, [1, 3, 4, 5], [])
  let noes = scenes.kick_vote(noes, 4, 2, False)
  all_sent("two noes of four", noes, [1, 3, 4, 5], [scenes.kick_failed_frame()])
  all_sent("not the target", noes, [2], [])
  assert scenes.held(noes, 2) == Matched(finder_rule.Added)
  all_sent(
    "a vote that is over has no timer",
    noes |> scenes.cleared |> scenes.after(30_000),
    [1, 2, 3, 4, 5],
    [],
  )

  let asked =
    scenes.matched(seats: 3, players: 3)
    |> scenes.start_kick(1, 2)
    |> scenes.cleared
  let early = scenes.after(asked, 29_999)
  all_sent("before the vote's end", early, [1, 3], [])
  let late = scenes.after(early, 1)
  all_sent("thirty seconds", late, [1, 3], [scenes.kick_failed_frame()])
  all_sent("not the target", late, [2], [])
}

pub fn a_voted_player_is_out_of_the_match_and_the_party_and_moved_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let party = scenes.matched_with_party()
  let group = scenes.group_id(party, 1)
  // Each row: the target, the starter and the voters whose yes passes the vote.
  list.each(
    [
      #("a player the finder added", 3, 1, [2]),
      #("a player of the queued party", 2, 1, [3, 4]),
      #("the leader", 1, 3, [2, 4]),
    ],
    fn(row) {
      let #(why, target, starter, voters) = row
      let out =
        list.fold(
          voters,
          scenes.start_kick(party, starter, target) |> scenes.cleared,
          fn(scene, voter) { scenes.kick_vote(scene, voter, target, True) },
        )
      assert #(why, scenes.ids_of(out, target, out_frames))
        == #(why, [0x5c0, 0x42d, 0x5dc, 0x5e3])
      assert list.contains(
        scenes.frames(out, target),
        scenes.group_left_frame(group, group_remove_reason.VoteKicked),
      )
      assert #(why, scenes.moves(out, target)) == #(why, [group.MovesOut])
      assert #(why, scenes.group_id(out, target), scenes.held(out, target))
        == #(why, 0, Nowhere)
      list.each(
        list.filter([1, 2, 3, 4], fn(number) { number != target }),
        fn(number) {
          assert list.contains(
            scenes.frames(out, number),
            scenes.member_removed_frame(
              group,
              target,
              group_remove_reason.VoteKicked,
            ),
          )
          assert #(why, number, scenes.moves(out, number)) == #(why, number, [])
        },
      )
    },
  )

  // A target on its way in is not inside: it gets the countdown, as with the match panel.
  let three = scenes.new(3)
  let loading =
    [1, 2, 3]
    |> list.fold(three, scenes.queue)
    |> scenes.after(45_000)
    |> scenes.accept_all([1, 2, 3])
    |> scenes.inside([1, 2])
  let loading =
    scenes.loading_into(loading, 3, scenes.match_copy(loading, 3))
    |> scenes.cleared
    |> scenes.start_kick(1, 3)
    |> scenes.kick_vote(2, 3, True)
  assert scenes.ids_of(loading, 3, out_frames) == [0x42d, 0x689, 0x5dc, 0x5e3]
  assert scenes.moves(loading, 3) == []
}

pub fn a_disband_vote_ends_the_match_for_everyone_test() -> Nil {
  use <- owned_test.run(60_000)
  let out = fn(why, scene, numbers) {
    list.each(numbers, fn(number) {
      assert #(
          why,
          number,
          scenes.ids_of(scene, number, [0x5c0, 0x5dc, 0x5e3, 0x689]),
        )
        == #(why, number, [0x5c0, 0x5dc, 0x5e3])
      assert #(why, number, scenes.moves(scene, number))
        == #(why, number, [group.MovesOut])
      assert #(why, number, scenes.held(scene, number))
        == #(why, number, Nowhere)
    })
  }
  let three = scenes.matched(seats: 3, players: 3)
  let group = scenes.group_id(three, 1)
  let asked = scenes.start_disband(three, 1)
  all_sent("every player is asked", asked, [1, 2, 3], [
    scenes.disband_started_frame(),
  ])
  let assert Some(connection) = scenes.seat(asked, 1).connection
  let #(_, done) =
    groups.told(
      state: asked.service,
      connection:,
      command: groups_rule.Finds(
        card: groups.card(1),
        ask: finder_rule.CastDisband(yes: True),
      ),
    )
  assert done == step.Effects([])
    as "the starter's own vote is ignored without a word"
  let kick = scenes.start_kick(scenes.cleared(asked), 2, 3)
  all_sent("a kick asked meanwhile", kick, [2], [
    scenes.kick_refused_frame(result: 19, wait: 0),
  ])

  let passed = asked |> scenes.cleared |> scenes.disband_vote(2, True)
  out("passed", passed, [1, 2, 3])
  list.each([1, 2, 3], fn(number) {
    assert list.contains(
      scenes.frames(passed, number),
      scenes.group_left_frame(group, group_remove_reason.Disband),
    )
    assert scenes.group_id(passed, number) == 0
    assert scenes.held(scenes.queue(passed, number), number) == InQueue
      as "nobody is barred"
  })
  let pair =
    scenes.matched(seats: 2, players: 2)
    |> scenes.start_disband(1)
    |> scenes.disband_vote(2, True)
  out("two strangers", pair, [1, 2])

  let noes = asked |> scenes.cleared |> scenes.disband_vote(2, False)
  all_sent("one no of three", noes, [1, 2, 3], [])
  let noes = scenes.disband_vote(noes, 3, False)
  all_sent("two noes of three", noes, [1, 2, 3], [scenes.disband_failed_frame()])
  assert scenes.held(noes, 1) == Matched(finder_rule.Added)
  let late = asked |> scenes.cleared |> scenes.after(30_000)
  all_sent("thirty seconds", late, [1, 2, 3], [scenes.disband_failed_frame()])

  let alone = scenes.matched(seats: 1, players: 1) |> scenes.start_disband(1)
  out("a match of one passes at once", alone, [1])
  assert scenes.ids_of(alone, 1, disband_frames) == []

  let offline =
    list.fold(
      [3, 4, 5],
      scenes.matched(seats: 5, players: 5),
      scenes.disconnect,
    )
    |> scenes.start_disband(1)
    |> scenes.cleared
    |> scenes.disband_vote(2, True)
  out("those connected decide", offline, [1, 2])
  list.each([3, 4, 5], fn(number) {
    assert scenes.held(offline, number) == Nowhere
  })

  let party = scenes.matched_with_party()
  let group = scenes.group_id(party, 1)
  let apart =
    party
    |> scenes.start_disband(1)
    |> scenes.cleared
    |> scenes.disband_vote(3, True)
    |> scenes.disband_vote(4, True)
  out("a queued party's match", apart, [1, 2, 3, 4])
  list.each([1, 2], fn(number) {
    assert scenes.group_id(apart, number) == group as "the queued party stays"
    assert scenes.ids_of(apart, number, [0x42d]) == []
  })
  list.each([3, 4], fn(number) {
    assert scenes.group_id(apart, number) == 0 as "the added players leave"
  })
}

pub fn a_change_of_the_match_ends_its_votes_test() -> Nil {
  use <- owned_test.run(60_000)
  let four = scenes.matched(seats: 4, players: 4)
  let group = groups_rule.GroupId(scenes.group_id(four, 1))
  let leave = fn(number) { groups_rule.Leave(from: groups.id(number), group:) }
  // Each row: a change of the match, and the voters of a vote to kick the player 2 who are
  // still in the world.
  let changes = [
    #("a voter leaves by the panel", fn(scene) {
      scenes.say(scene, 3, finder_rule.LeaveMatch)
    }),
    #("a voter leaves the party", fn(scene) { scenes.tell(scene, 3, leave(3)) }),
    #("the target leaves", fn(scene) { scenes.tell(scene, 2, leave(2)) }),
    #("the starter leaves", fn(scene) { scenes.tell(scene, 1, leave(1)) }),
    #("the leader disbands the party", fn(scene) {
      scenes.tell(scene, 1, groups_rule.Disband(from: groups.id(1), group:))
    }),
    #("a member offline is kicked", fn(scene) {
      scene
      |> scenes.disconnect(3)
      |> scenes.tell(
        1,
        groups_rule.Kick(from: groups.id(1), group:, member: groups.id(3)),
      )
    }),
    #("the match finishes", fn(scene) { scenes.finishes(scene, 4) }),
  ]
  list.each(changes, fn(row) {
    let #(why, change) = row
    // Each row: the vote, the voters and the frame that cancels it.
    list.each(
      [
        #(fn(scene) { scenes.start_kick(scene, 1, 2) }, [1, 4], 0x60d),
        #(fn(scene) { scenes.start_disband(scene, 1) }, [1, 4], 0x61f),
      ],
      fn(vote) {
        let #(start, voters, cancel) = vote
        let changed = four |> start |> scenes.cleared |> change
        list.each(voters, fn(number) {
          let assert [first, ..] =
            scenes.ids_of(changed, number, [cancel, 0x5dc, 0x5be])
          assert #(why, number, first) == #(why, number, cancel)
        })
        let over = changed |> scenes.cleared |> scenes.after(30_000)
        list.each([1, 2, 3, 4], fn(number) {
          assert #(why, number, scenes.ids_of(over, number, [0x612, 0x61f]))
            == #(why, number, [])
        })
      },
    )
  })

  let away = four |> scenes.start_kick(1, 2) |> scenes.cleared
  let away = scenes.disconnect(away, 3)
  list.each([1, 2, 4], fn(number) {
    assert scenes.ids_of(away, number, kick_frames) == []
  })
  let passed = scenes.kick_vote(away, 4, 2, True)
  assert scenes.ids_of(passed, 4, kick_frames) == [0x61a]
}

pub fn a_connected_player_of_the_match_is_not_kicked_without_a_vote_test() -> Nil {
  use <- owned_test.run(60_000)
  let three = scenes.matched(seats: 4, players: 3)
  let kick = fn(scene, by, target) {
    scenes.tell(
      scenes.cleared(scene),
      by,
      groups_rule.Kick(
        from: groups.id(by),
        group: groups_rule.GroupId(scenes.group_id(scene, by)),
        member: groups.id(target),
      ),
    )
  }
  let refused = fn(why, scene, by, target) {
    let after = kick(scene, by, target)
    assert #(why, scenes.frames(after, by))
      == #(why, [
        group.operation_result(
          group_id: scenes.group_id(scene, by),
          member: groups.id(target),
          result: group_action_result.KickFailed,
        ),
      ])
    assert #(why, scenes.group_id(after, target))
      == #(why, scenes.group_id(scene, target))
  }
  let kicked = fn(why, scene, by, target) {
    let after = kick(scene, by, target)
    assert #(why, scenes.group_id(after, target), scenes.held(after, target))
      == #(why, 0, Nowhere)
  }
  refused("a connected player of the match", three, 1, 2)

  // The leader came with its party and left the match by the panel: it stays the leader.
  let gone = scenes.say(scenes.matched_with_party(), 1, finder_rule.LeaveMatch)
  assert scenes.held(gone, 1) == Nowhere && scenes.group_id(gone, 1) != 0
  refused("from a leader who is not in the match", gone, 1, 3)

  let offline = scenes.disconnect(three, 2)
  let after = kick(offline, 1, 2)
  assert scenes.held(after, 2) == Nowhere
  let back = scenes.queue(scenes.log_in(after, 2), 2)
  assert scenes.held(back, 2) == InQueue as "an offline player is not barred"
  kicked("an invited member of no match", scenes.invite(three, 1, 4), 1, 4)
  kicked("after the match is finished", scenes.finishes(three, 1), 1, 2)
}
