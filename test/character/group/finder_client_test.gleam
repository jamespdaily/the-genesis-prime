//// What a player's client is sent of the finder for the state the player is in, through the
//// group feature and the groups service's rule together (`support/finder_scene_support`).
//// Expected values come from these places.
//// - `0x1405c48e0`: the client's check of a queue request: 1 when the player is in a match or
////   has one ready, 14 when its match type is queued. `0x1405c42c0`: the results' texts.
//// - `opcode.0x5b4`, `0x5b5`: the leave of every queue and of one match type's.
//// - `opcode.0x5df`, `0x5e1`, `0x5e3`, `0x5c6`, `0x5bf`: the frames.
//// - `ui.matchmaker_panel`: the match panel shows only while the client holds the match's map,
////   which 0x5c6 and 0x5bf set.

import genesis_prime/data/message/match_type
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule
import gleam/list
import support/dungeon_scene_support
import support/finder_scene_support as scenes
import support/groups_rule_support as groups
import tools/owned_test

const wait_ms = 45_000

pub fn a_queue_is_refused_by_the_state_the_player_is_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = scenes.new(2)
  let in_party = scenes.invite(fresh, 1, 2) |> scenes.cleared
  let queued = scenes.queue(fresh, 1) |> scenes.cleared
  let checked =
    fresh |> scenes.queue(1) |> scenes.after(wait_ms) |> scenes.cleared
  let matched =
    fresh
    |> scenes.queue(1)
    |> scenes.after(wait_ms)
    |> scenes.accept(1)
    |> scenes.cleared
  let away = scenes.lose_service(fresh) |> scenes.cleared
  let queues = fn(scene) { scenes.queue(scene, 1) }
  let queues_as_group = fn(scene) {
    scenes.press(scene, 1, scenes.queue_as_group_asked())
  }

  assert scenes.finds(scenes.queue(fresh |> scenes.cleared, 1), 1)
    == scenes.queued_frames(4)
    as "a player with nothing against it is queued"
  assert scenes.finds(queues_as_group(in_party), 1)
    == scenes.role_check_frames(leads: True)
    as "a leader's queue as a group asks for roles"

  let refused = fn(
    why,
    scene,
    press: fn(scenes.Scene) -> scenes.Scene,
    result,
    status,
  ) {
    assert #(why, scenes.finds(press(scene), 1))
      == #(why, [scenes.result_frame(result:, status:)])
  }
  refused("in a party", in_party, queues, 14, 0)
  refused("queued already", queued, queues, 14, 1)
  refused("in a ready check", checked, queues, 1, 5)
  refused("in a match", matched, queues, 1, 6)
  refused("the service away", away, queues, 14, 0)
}

pub fn a_queue_is_left_by_either_of_the_clients_buttons_test() -> Nil {
  use <- owned_test.run(60_000)
  let queued = scenes.new(1) |> scenes.queue(1) |> scenes.cleared
  let presses = fn(why, asked, frames, held) {
    let after = scenes.press(queued, 1, asked)
    assert #(why, scenes.finds(after, 1), scenes.held(after, 1))
      == #(why, frames, held)
  }
  let left = [scenes.result_frame(result: 11, status: 0), scenes.idle_state()]
  presses("all queues", scenes.leave_queues(), left, finder_rule.Nowhere)
  presses(
    "the dungeons' queue",
    scenes.leave_queue(match_type.Dungeon),
    left,
    finder_rule.Nowhere,
  )
  presses(
    "another match type's queue",
    scenes.leave_queue(match_type.Arena),
    [],
    finder_rule.InQueue,
  )
}

pub fn a_login_into_a_running_match_is_shown_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players 1 and 2 matched, 2 in the group's copy and 1 not yet.
  let matched =
    scenes.new(2)
    |> scenes.queue(1)
    |> scenes.queue(2)
    |> scenes.after(wait_ms)
    |> scenes.accept(1)
    |> scenes.accept(2)
  let copy = dungeon_scene_support.group_copy(scenes.group_id(matched, 1))
  let matched = scenes.arrive(matched, 2, copy) |> scenes.cleared
  let inside = list.append(scenes.joined_frames(), [scenes.entered_frame()])
  let shown = fn(why, scene, number, frames) {
    assert #(why, scenes.finds(scene, number)) == #(why, frames)
  }

  shown(
    "after a crash, inside",
    matched |> scenes.disconnect(2) |> scenes.cleared |> scenes.log_in(2),
    2,
    inside,
  )
  shown("a second login over a live one", scenes.log_in(matched, 2), 2, inside)
  shown(
    "outside the copy",
    matched |> scenes.disconnect(1) |> scenes.cleared |> scenes.log_in(1),
    1,
    scenes.joined_frames(),
  )
  let ended =
    matched
    |> scenes.disconnect(2)
    |> scenes.tell(
      1,
      groups_rule.Leave(
        from: groups.id(1),
        group: groups_rule.GroupId(scenes.group_id(matched, 1)),
      ),
    )
  assert scenes.held(ended, 1) == finder_rule.Nowhere
  shown(
    "after the match ended",
    ended |> scenes.cleared |> scenes.log_in(2),
    2,
    [],
  )
}
