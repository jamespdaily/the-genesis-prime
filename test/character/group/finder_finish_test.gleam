//// A group finder match that is finished: the character's ask as its dungeon's event ends,
//// through its rule, and what the groups service tells the match, through each player's group
//// feature (`support/finder_scene_support`). Expected values come from these places.
//// - `opcode.0x5be`: the match is finished, after which the client offers no vote.
//// - `0x1405c0760`: the client keeps the mark until the match it holds ends, so a player who
////   enters the world is told it again.
//// - That a match is finished when its dungeon's event ends, and that the character asks while
////   it stands in its match's copy, are this project's guesses.

import genesis_prime/character/character_out
import genesis_prime/character/group/group
import genesis_prime/character/message as character_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/groups/finder_rule.{InQueue, Nowhere}
import genesis_prime/platform/groups/groups_rule
import gleam/list
import support/dungeon_scene_support
import support/finder_scene_support as scenes
import tools/owned_test

/// Whether the character, told its dungeon's event ended, tells the groups service so.
fn asks_finished(scene: dungeon_scene_support.Scene) -> Bool {
  let #(_, outs) =
    dungeon_scene_support.steps(scene, [
      character_message.Event(
        from: scene.state.unit,
        facts: dungeon_scene_support.facts(dead: False),
        event: character_message.DungeonEnded,
      ),
    ])
  list.any(outs, fn(out) {
    case out {
      character_out.Grouped(effect: group.TellGroups(
        message: groups_rule.Message(
          command: groups_rule.Finds(ask: finder_rule.Finished, ..),
          ..,
        ),
        ..,
      )) -> True
      _ -> False
    }
  })
}

/// A character in the group 9 standing in `map`, matched for Kel Voreth or not.
fn standing(map: MapId, matched: Bool) -> dungeon_scene_support.Scene {
  let fresh = dungeon_scene_support.new_scene()
  let scene =
    dungeon_scene_support.arrives(fresh, map)
    |> dungeon_scene_support.in_group(9, fresh.me)
  case matched {
    False -> scene
    True ->
      dungeon_scene_support.steps(scene, [
        dungeon_scene_support.delivery(
          scene,
          groups_rule.Finder(notice: finder_rule.MatchShown(11)),
        ),
      ]).0
  }
}

pub fn a_finished_match_is_told_to_each_of_its_players_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let copy = dungeon_scene_support.group_copy(9)
  list.each(
    [
      #("inside its match's copy", standing(copy, True), True),
      #("outside it", standing(scenes.open_world, True), False),
      #("in a copy without a match", standing(copy, False), False),
    ],
    fn(row) {
      let #(why, scene, asks) = row
      assert #(why, asks_finished(scene)) == #(why, asks)
    },
  )

  let told = [scenes.match_finished_frame()]
  // The third player stands outside the copy.
  let three =
    scenes.matched(seats: 3, players: 3)
    |> scenes.arrive(3, scenes.open_world)
    |> scenes.cleared
  let finished = scenes.dungeon_ended(three, 1)
  list.each([1, 2, 3], fn(number) {
    assert #(number, scenes.finds(finished, number)) == #(number, told)
  })
  let again = finished |> scenes.cleared |> scenes.dungeon_ended(2)
  list.each([1, 2, 3], fn(number) {
    assert scenes.finds(again, number) == [] as "a second report"
  })

  let back = finished |> scenes.camp(3) |> scenes.cleared |> scenes.log_in(3)
  assert scenes.finds(back, 3) == list.append(scenes.joined_frames(), told)
    as "a login into a finished match"

  // A match that starts in a copy whose event is done is marked at the first arrival.
  let first = scenes.matched(seats: 3, players: 3) |> scenes.dungeon_ended(1)
  list.each([1, 2, 3], fn(number) {
    assert scenes.finds(first, number) == told
  })
  let left = first |> scenes.cleared |> scenes.press(1, scenes.leave_match())
  assert scenes.held(left, 1) == Nowhere && scenes.held(left, 2) != Nowhere
  assert scenes.ids_of(left, 1, [0x5d9]) == [] as "leaving is then free"
  assert scenes.held(scenes.queue(left, 1), 1) == InQueue
}
