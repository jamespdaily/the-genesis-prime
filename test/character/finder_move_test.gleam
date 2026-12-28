//// What the character's rule does with the moves of a group finder's match: into the match's
//// copy when it starts, by the match panel's buttons, and out of it. Expected values come from
//// these places.
//// - `World 1336`: the Ruins of Kel Voreth, MatchingGameMap 11. `WorldLocation2 40297`: its
////   start (a marked guess). `WorldLocation2 24997`: its return place, in World 22.
//// - `opcode.0x5da`, `0x606`: the match panel's Leave Group and Teleport to Instance.
////   `opcode.0x5bf`: the player is inside its match. `opcode.0x5e1`: result 21, not queued.
//// - `opcode.0x689`, `0x688`: the removal window of a player in a copy that is not its group's.
////   `LocalizedText.672408`: the ways out of a dungeon.
//// - `Creature2.40771`: Kel Voreth's exit. `opcode.0x15a`: 32 is Exit Instance.
//// - That a player its match moved in comes out where it stood, when that was in the open
////   world, is this project's own choice: no client row names the place.
//// - That a player alone gets a fresh copy at its match's start, and that a dead player is not
////   moved, are this project's guesses.

import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, AskCopy, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/data/message/client_request
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/finder_disband_vote
import genesis_prime/data/message/finder_disband_vote_start
import genesis_prime/data/message/finder_kick_vote
import genesis_prime/data/message/finder_kick_vote_start
import genesis_prime/data/message/finder_match_exited
import genesis_prime/data/message/group_instance_goto.{GroupInstanceGoto}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/instance_asked
import genesis_prime/data/message/pending_removal_cancel
import genesis_prime/data/message/pending_removal_start
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{GroupId}
import genesis_prime/platform/step/step
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/departures
import gleam/list
import gleam/option.{type Option, None, Some}
import map/map_support
import support/character_rule_driver_support as driver
import support/connection_rule_support
import support/dungeon_scene_support.{type Scene, Scene}
import support/finder_scene_support as scenes
import support/map_spawn_support as spawns
import support/place_support
import tools/owned_test

const open_world = MapId(world_id: 22, instance: 0)

fn finder(
  scene: Scene,
  notice: finder_rule.Notice(groups_rule.Identity),
) -> character_message.Message {
  dungeon_scene_support.delivery(scene, groups_rule.Finder(notice:))
}

fn left_group(scene: Scene, number: Int) -> character_message.Message {
  dungeon_scene_support.delivery(
    scene,
    groups_rule.Left(group: GroupId(number), reason: group_remove_reason.Left),
  )
}

/// The client's press of a button of the finder, forwarded by the unit.
fn presses(asked: FinderAsked, dead dead: Bool) -> character_message.Message {
  character_message.Forwarded(
    seq: 7,
    intent: intent_character.AfterUnit(client_request.Finder(asked:)),
    facts: dungeon_scene_support.facts(dead:),
  )
}

fn probes(outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Probe(probe:, ..)) -> Ok(probe)
      _ -> Error(Nil)
    }
  })
}

/// The unit answers every probe among `outs`: what is decided then.
fn answered(
  scene: Scene,
  outs: List(Out),
  dead dead: Bool,
) -> #(Scene, List(Out)) {
  answered_with(scene, outs, dungeon_scene_support.facts(dead:))
}

/// The unit answers every probe among `outs` with `facts`.
fn answered_with(
  scene: Scene,
  outs: List(Out),
  facts: unit_facts.Facts,
) -> #(Scene, List(Out)) {
  dungeon_scene_support.steps(
    scene,
    list.map(probes(outs), fn(probe) {
      character_message.Faced(from: scene.state.unit, probe:, facts:)
    }),
  )
}

/// The match of Kel Voreth started for a player alone or of the party that queued.
const fresh_copy_asked = Some(1000)

fn match_started(
  since: Option(Int),
) -> finder_rule.Notice(groups_rule.Identity) {
  finder_rule.MatchStarted(11, reset_since: since)
}

/// The resets asked among `outs`: each copy, and the time a copy made new since is left.
fn reset_asks(outs: List(Out)) -> List(#(MapId, Option(Int))) {
  list.filter_map(outs, fn(out) {
    case out {
      AskCopy(
        map:,
        message: map_message.ResetCopy(unless_made_since_unix_ms:),
        ..,
      ) -> Ok(#(map, unless_made_since_unix_ms))
      _ -> Error(Nil)
    }
  })
}

/// A copy of the player's is asked to reset, and answers that it did.
fn resets(outs: List(Out)) -> List(MapId) {
  list.map(reset_asks(outs), fn(asked) { asked.0 })
}

/// The times the resets asked among `outs` leave a copy made new since.
fn reset_sinces(outs: List(Out)) -> List(Option(Int)) {
  list.map(reset_asks(outs), fn(asked) { asked.1 })
}

fn reset_done(scene: Scene, outs: List(Out)) -> #(Scene, List(Out)) {
  dungeon_scene_support.steps(
    scene,
    list.map(resets(outs), fn(_) {
      character_message.Answered(
        outcome: character_ask.Mapped(answer: map_message.CopyReset(reset: True)),
      )
    }),
  )
}

/// The probe, the leave and the join of a move into a match's copy: the maps the move leads to.
fn moved(scene: Scene, outs: List(Out)) -> List(Place) {
  assert dungeon_scene_support.leaves(outs) == 1 as "one leave of the map"
  dungeon_scene_support.ended(scene).1
}

/// The copy the join after the leave takes the player into.
fn joins_copy(scene: Scene) -> MapId {
  let #(scene, _) = dungeon_scene_support.ended(scene)
  let assert Some(map) = scene.state.group.stands as "the copy is named"
  map
}

fn frames(outs: List(Out), id: Int) -> Int {
  list.count(driver.all_frames(outs), fn(frame) { frame.message_id == id })
}

/// The match starts, the unit answers each probe and the copy a reset asked of it: all that
/// was decided.
fn started(
  scene: Scene,
  dead dead: Bool,
  since since: Option(Int),
) -> #(Scene, List(Out)) {
  let #(scene, start) =
    dungeon_scene_support.steps(scene, [finder(scene, match_started(since))])
  let #(scene, faced) = answered(scene, start, dead:)
  let #(scene, reset) = reset_done(scene, faced)
  let #(scene, last) = answered(scene, reset, dead:)
  #(scene, list.flatten([start, faced, reset, last]))
}

/// The leave that is out ends and the player arrives in `map`: what the arrival decides.
fn lands(scene: Scene, map: MapId) -> #(Scene, List(Out)) {
  let #(joining, _) = dungeon_scene_support.ended(scene)
  let #(state, _) = character_rule.attached(state: joining.state)
  dungeon_scene_support.steps(Scene(..joining, state:), [
    character_message.GroupEntered(own_realm: joining.me.realm_id, map:),
  ])
}

pub fn a_match_start_takes_the_player_to_the_matchs_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let outside = dungeon_scene_support.arrives(fresh, open_world)
  let to = fn(why, scene, since, copy) {
    let #(scene, outs) = started(scene, dead: False, since:)
    assert #(why, dungeon_scene_support.leaves(outs)) == #(why, 1)
    assert #(why, dungeon_scene_support.ended(scene).1)
      == #(why, [dungeon_scene_support.start_place()])
    assert #(why, joins_copy(scene)) == #(why, copy)
  }
  to("alone", outside, fresh_copy_asked, dungeon_scene_support.own_copy(fresh))
  to(
    "with others",
    dungeon_scene_support.in_group(outside, 9, fresh.me),
    None,
    dungeon_scene_support.group_copy(9),
  )
  to(
    "from its own copy, with others",
    dungeon_scene_support.arrives(fresh, dungeon_scene_support.own_copy(fresh))
      |> dungeon_scene_support.in_group(9, fresh.me),
    None,
    dungeon_scene_support.group_copy(9),
  )

  let #(_, outs) =
    started(
      dungeon_scene_support.arrives(
        fresh,
        dungeon_scene_support.own_copy(fresh),
      ),
      dead: False,
      since: fresh_copy_asked,
    )
  assert dungeon_scene_support.leaves(outs) == 0
    && resets(outs) == []
    && frames(outs, 0x5bf) == 1
    as "a player alone in its own copy stays"

  // In the copy of a group it has left, the countdown running.
  let old =
    dungeon_scene_support.arrives(fresh, dungeon_scene_support.group_copy(5))
    |> dungeon_scene_support.in_group(5, fresh.me)
  let #(old, outs) = dungeon_scene_support.steps(old, [left_group(old, 5)])
  assert frames(outs, pending_removal_start.message_id) == 1
  let #(old, outs) =
    started(
      dungeon_scene_support.in_group(old, 9, fresh.me),
      dead: False,
      since: None,
    )
  assert dungeon_scene_support.leaves(outs) == 1
    && frames(outs, pending_removal_cancel.message_id) == 1
    as "the countdown ends and the player is moved"
  assert joins_copy(old) == dungeon_scene_support.group_copy(9)

  let #(_, outs) =
    started(
      dungeon_scene_support.in_group(outside, 9, fresh.me),
      dead: True,
      since: None,
    )
  assert probes(outs) != [] && dungeon_scene_support.leaves(outs) == 0
    as "a dead player is not moved"
}

pub fn a_move_lost_between_two_maps_is_made_at_the_next_arrival_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  list.each([False, True], fn(dead) {
    let scene =
      dungeon_scene_support.arrives(fresh, MapId(world_id: 870, instance: 0))
      |> dungeon_scene_support.in_group(9, fresh.me)
    // The match starts while the player leaves one map for another.
    let #(leaving, _) =
      dungeon_scene_support.steps(scene, [
        dungeon_scene_support.map_change(
          scene,
          dungeon_scene_support.return_place(),
        ),
      ])
    let #(leaving, _) =
      dungeon_scene_support.steps(leaving, [
        character_message.Answered(outcome: character_ask.Mapped(
          answer: map_message.Left,
        )),
      ])
    let #(leaving, outs) =
      dungeon_scene_support.steps(leaving, [
        finder(leaving, match_started(None)),
      ])
    assert probes(outs) == [] && dungeon_scene_support.leaves(outs) == 0
    let #(joining, _) =
      dungeon_scene_support.steps(leaving, [
        driver.unit_ended(leaving.state.unit),
      ])
    let #(state, _) = character_rule.attached(state: joining.state)
    let joined = Scene(..joining, state:)
    let #(there, outs) =
      dungeon_scene_support.steps(joined, [
        character_message.GroupEntered(
          own_realm: joined.me.realm_id,
          map: open_world,
        ),
      ])
    assert #(dead, list.length(probes(outs))) == #(dead, 1)
    let #(there, outs) = answered(there, outs, dead:)
    let moves = case dead {
      True -> 0
      False -> 1
    }
    assert #(dead, dungeon_scene_support.leaves(outs)) == #(dead, moves)
    // The player arrives elsewhere once more: the move was owed once.
    let there = case dead {
      True -> there
      False -> {
        let #(joining, _) = dungeon_scene_support.ended(there)
        let #(state, _) = character_rule.attached(state: joining.state)
        Scene(..joining, state:)
      }
    }
    let #(_, outs) =
      dungeon_scene_support.steps(there, [
        character_message.GroupEntered(
          own_realm: there.me.realm_id,
          map: open_world,
        ),
      ])
    assert #(dead, probes(outs)) == #(dead, []) as "once"
  })
}

pub fn only_the_start_of_a_match_resets_the_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let outside = dungeon_scene_support.arrives(fresh, open_world)
  let pair = dungeon_scene_support.in_group(outside, 9, fresh.me)
  list.each([False, True], fn(dead) {
    let #(_, outs) = started(outside, dead:, since: fresh_copy_asked)
    assert #(dead, resets(outs), reset_sinces(outs))
      == #(dead, [dungeon_scene_support.own_copy(fresh)], [fresh_copy_asked])
      as "a match alone starts"
  })
  let #(_, outs) = started(pair, dead: False, since: fresh_copy_asked)
  assert #(resets(outs), reset_sinces(outs))
    == #([dungeon_scene_support.group_copy(9)], [fresh_copy_asked])
    as "a party that queued keeps its number, so its copy may hold an old run"

  let #(shown, outs) =
    dungeon_scene_support.steps(outside, [
      finder(outside, finder_rule.MatchShown(11)),
    ])
  assert resets(outs) == [] && probes(outs) == [] as "a login"
  let #(pressed, outs) =
    dungeon_scene_support.steps(shown, [presses(scenes.teleport(), dead: False)])
  let #(_, outs) = answered(pressed, outs, dead: False)
  assert resets(outs) == [] && dungeon_scene_support.leaves(outs) == 1
    as "Teleport to Instance"

  let #(_, outs) = started(pair, dead: False, since: None)
  assert resets(outs) == [] && dungeon_scene_support.leaves(outs) == 1
    as "a new party"

  // Teleport to Instance pressed before the unit answered the start.
  let #(starting, start) =
    dungeon_scene_support.steps(outside, [
      finder(outside, match_started(fresh_copy_asked)),
    ])
  let #(starting, outs) =
    dungeon_scene_support.steps(starting, [
      presses(scenes.teleport(), dead: False),
    ])
  assert probes(outs) == [] as "the probe that is out answers"
  let #(_, outs) = answered(starting, start, dead: False)
  assert resets(outs) == [dungeon_scene_support.own_copy(fresh)]
    as "the start still resets"

  // Which matches ask it, as the groups service decides: the matches start at 45,000 ms.
  let entering = fn(scene, number) {
    list.filter_map(scenes.moves(scene, number), fn(move) {
      case move {
        group.Enters(entering:, ..) -> Ok(entering)
        _ -> Error(Nil)
      }
    })
  }
  let reset = [finder.ResetFirst(started_unix_ms: 45_000)]
  let alone =
    scenes.new(1)
    |> scenes.queue(1)
    |> scenes.after(45_000)
    |> scenes.accept(1)
  assert entering(alone, 1) == reset as "a player alone"
  let strangers =
    scenes.new(2)
    |> scenes.queue(1)
    |> scenes.queue(2)
    |> scenes.after(45_000)
    |> scenes.accept(1)
    |> scenes.accept(2)
  assert entering(strangers, 1) == [finder.AsItIs]
    && entering(strangers, 2) == [finder.AsItIs]
    as "a new party's copy is always new"
  let kept =
    scenes.new(3)
    |> scenes.invite(1, 2)
    |> scenes.press(1, scenes.party_queue([11], 4))
    |> scenes.takes(1, 4)
    |> scenes.takes(2, 4)
    |> scenes.queue(3)
    |> scenes.after(45_000)
    |> scenes.accept(1)
    |> scenes.accept(2)
    |> scenes.accept(3)
  list.each([1, 2, 3], fn(number) {
    assert #(number, entering(kept, number)) == #(number, reset)
      as "a party that queued, and whoever joins it"
  })

  // A member who arrives after the others went in and came out: the copy was made new at
  // 5,000 ms, after a match that started before then.
  let copy = dungeon_scene_support.own_copy(fresh)
  let state = map_support.in_map(map: copy, spawns: [])
  let #(state, _) =
    spawns.feed(state:, at_ms: 5000, event: step.OwnEvent(step.Started))
  list.each(
    [
      #("made new after the match started", 4999, False),
      #("made new in the millisecond it started", 5000, False),
      #("before", 5001, True),
    ],
    fn(row) {
      let #(why, started_unix_ms, done) = row
      let message =
        map_message.ResetCopy(unless_made_since_unix_ms: Some(started_unix_ms))
      let #(_, taken) =
        spawns.feed(
          state:,
          at_ms: 6000,
          event: step.OwnEvent(step.Asked(caller: step.CallerId(99), message:)),
        )
      let assert [#(_, answer)] = connection_rule_support.replies(taken)
      assert #(why, answer) == #(why, map_message.CopyReset(reset: done))
    },
  )
}

pub fn a_move_the_unit_is_asked_about_is_kept_until_it_is_made_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let field = MapId(world_id: 870, instance: 0)
  let alone = dungeon_scene_support.arrives(fresh, field)
  let pair = dungeon_scene_support.in_group(alone, 9, fresh.me)
  let start = fn(scene) { finder(scene, match_started(None)) }

  list.each([#("alone", alone), #("with others", pair)], fn(row) {
    let #(why, scene) = row
    // The unit's own map change comes before its answer, which is then the leaving unit's.
    let #(asked, outs) = dungeon_scene_support.steps(scene, [start(scene)])
    assert #(why, list.length(probes(outs))) == #(why, 1)
    list.each([character_message.Ordered, character_message.ToHome], fn(kind) {
      let #(place, map) = case kind {
        character_message.ToHome -> #(
          skyplot_property.skyplot(tables: scene.rules.tables).entry,
          MapId(world_id: residence_map.skyplot_world_id, instance: 5),
        )
        _ -> #(dungeon_scene_support.return_place(), open_world)
      }
      let #(leaving, _) =
        dungeon_scene_support.steps(asked, [
          character_message.MapChange(
            from: asked.state.unit,
            move: character_message.Move(
              place:,
              health: Some(100),
              told: None,
              kind:,
            ),
          ),
        ])
      let #(leaving, _) = answered(leaving, outs, dead: False)
      let #(_, outs) = lands(leaving, map)
      assert #(why, kind, list.length(probes(outs)), resets(outs))
        == #(why, kind, 1, [])
        as "the move is made at the arrival, whose step asks no map"
    })

    // The link claims the account again while the match starts.
    let #(paused, outs) =
      dungeon_scene_support.steps(scene, [
        character_message.Pause,
        start(scene),
      ])
    assert #(why, probes(outs)) == #(why, [])
    let #(resumed, outs) =
      dungeon_scene_support.steps(paused, [character_message.Resume])
    assert #(why, list.length(probes(outs)), resets(outs)) == #(why, 1, [])
      as "the move is made at the resume, whose step asks no map"
    let #(_, outs) =
      dungeon_scene_support.steps(resumed, [
        character_message.Pause,
        character_message.Resume,
      ])
    assert #(why, probes(outs)) == #(why, []) as "the probe that is out answers"
  })

  // Leave Group pressed before the unit answered.
  let #(asked, probe) = dungeon_scene_support.steps(pair, [start(pair)])
  let #(left, _) =
    dungeon_scene_support.steps(asked, [
      presses(scenes.leave_match(), dead: False),
    ])
  let #(_, outs) = answered(left, probe, dead: False)
  assert dungeon_scene_support.leaves(outs) == 0
    as "a player who left the match is not taken into its copy"

  // A camp begun before the unit answered, whose save outlasts a pause.
  let #(camping, _) =
    dungeon_scene_support.steps(asked, [
      character_message.Save(then: after_save.Camped),
    ])
  let #(camping, faced) = answered(camping, probe, dead: False)
  let #(_, resumed) =
    dungeon_scene_support.steps(camping, [
      character_message.Pause,
      character_message.Resume,
    ])
  assert dungeon_scene_support.leaves(faced) == 0 && probes(resumed) == []
    as "a player who camps is not taken into the copy"
}

pub fn teleport_to_instance_takes_a_living_member_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let shown = fn(scene: Scene) {
    dungeon_scene_support.steps(scene, [
      finder(scene, finder_rule.MatchShown(11)),
    ]).0
  }
  let outside = shown(dungeon_scene_support.arrives(fresh, open_world))
  let #(scene, outs) =
    dungeon_scene_support.steps(outside, [
      presses(scenes.teleport(), dead: False),
    ])
  let #(scene, outs) = answered(scene, outs, dead: False)
  assert moved(scene, outs) == [dungeon_scene_support.start_place()]
  assert joins_copy(scene) == dungeon_scene_support.own_copy(fresh)

  let refused = fn(why, scene, dead) {
    let #(_, outs) =
      dungeon_scene_support.steps(scene, [presses(scenes.teleport(), dead:)])
    assert #(why, probes(outs), dungeon_scene_support.leaves(outs))
      == #(why, [], 0)
    assert #(why, driver.logs(outs) != []) == #(why, True)
  }
  refused("dead", outside, True)
  refused(
    "inside already",
    shown(dungeon_scene_support.arrives(
      fresh,
      dungeon_scene_support.own_copy(fresh),
    )),
    False,
  )

  let #(_, outs) =
    dungeon_scene_support.steps(
      dungeon_scene_support.arrives(fresh, open_world),
      [
        presses(scenes.teleport(), dead: False),
      ],
    )
  assert driver.settled_frames(outs)
    == [scenes.result_frame(result: 21, status: 0)]
    as "no match"
}

fn tells_leave(outs: List(Out)) -> Bool {
  list.contains(
    dungeon_scene_support.asked_of_the_finder(outs),
    finder_rule.LeaveMatch,
  )
}

pub fn leaving_the_match_moves_out_only_a_player_inside_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let matched = dungeon_scene_support.matched(fresh, _)
  let inside = matched(dungeon_scene_support.group_copy(9))
  // The party ends for the player, as the service sends it.
  let ended_party = fn(scene) {
    let #(scene, left) =
      dungeon_scene_support.steps(scene, [left_group(scene, 9)])
    let #(scene, told) =
      dungeon_scene_support.steps(scene, [finder(scene, finder_rule.MatchLeft)])
    #(scene, list.append(left, told))
  }
  list.each([False, True], fn(dead) {
    let #(scene, outs) =
      dungeon_scene_support.steps(inside, [presses(scenes.leave_match(), dead:)])
    assert #(
        dead,
        tells_leave(outs),
        dungeon_scene_support.orders_move_out(scene, outs),
      )
      == #(dead, True, True)
    assert #(dead, frames(outs, finder_match_exited.message_id)) == #(dead, 1)
      as "0x05C0: the player is out of the dungeon"
    let #(_, outs) = ended_party(scene)
    assert #(dead, frames(outs, pending_removal_start.message_id)) == #(dead, 0)
      as "no countdown for a player on its way out"
  })

  // Told to leave twice: by a second press, or by a vote that passes meanwhile.
  list.each(
    [
      presses(scenes.leave_match(), dead: False),
      finder(inside, finder_rule.Voting(finder_rule.PutOut)),
    ],
    fn(second) {
      let #(scene, _) =
        dungeon_scene_support.steps(inside, [
          presses(scenes.leave_match(), dead: False),
          second,
        ])
      let #(_, outs) = ended_party(scene)
      assert frames(outs, pending_removal_start.message_id) == 0
        as "told to leave twice: still on its way out"
    },
  )

  let outside = matched(open_world)
  let #(scene, outs) =
    dungeon_scene_support.steps(outside, [
      presses(scenes.leave_match(), dead: False),
    ])
  assert tells_leave(outs)
    && !dungeon_scene_support.orders_move_out(scene, outs)
    && frames(outs, finder_match_exited.message_id) == 0
    as "outside: not moved"

  let #(scene, outs) = ended_party(inside)
  assert frames(outs, pending_removal_start.message_id) == 1
    && !dungeon_scene_support.orders_move_out(scene, outs)
    as "by the party's own menu: the 30 seconds"

  // Pressed on the way in: the player arrives in the copy of a party it has left.
  let #(scene, outs) =
    dungeon_scene_support.steps(outside, [
      presses(scenes.teleport(), dead: False),
    ])
  let #(scene, _) = answered(scene, outs, dead: False)
  let #(scene, outs) =
    dungeon_scene_support.steps(scene, [
      presses(scenes.leave_match(), dead: False),
    ])
  assert tells_leave(outs)
    && !dungeon_scene_support.orders_move_out(scene, outs)
    as "on the way in: there is no one inside to move out"
  let #(scene, _) = ended_party(scene)
  let #(_, outs) = lands(scene, dungeon_scene_support.group_copy(9))
  assert frames(outs, pending_removal_start.message_id) == 1
    as "on the way in: the 30 seconds run from the arrival"
}

// The client sends a vote's messages from anywhere its buttons and its `/votekick` are, so
// each is refused or asked here (`0x14063d070`, `ui.vote_windows`).
pub fn a_vote_from_outside_the_match_or_its_dungeon_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let matched = dungeon_scene_support.matched(fresh, _)
  let target = groups_rule.Identity(..fresh.me, character_id: 77)
  let kick_start =
    finder_asked.FinderKickVoteStart(
      message: finder_kick_vote_start.FinderKickVoteStart(
        realm_id: target.realm_id,
        character_id: target.character_id,
      ),
    )
  let disband_start =
    finder_asked.FinderDisbandVoteStart(
      message: finder_disband_vote_start.FinderDisbandVoteStart,
    )
  let pressed = fn(scene, asked) {
    let #(_, outs) =
      dungeon_scene_support.steps(scene, [presses(asked, dead: False)])
    #(
      driver.all_frames(outs),
      dungeon_scene_support.asked_of_the_finder(outs),
      driver.warnings(outs:),
    )
  }
  let in_no_match = dungeon_scene_support.arrives(fresh, open_world)
  list.each(
    [#("in no match", in_no_match), #("outside", matched(open_world))],
    fn(row) {
      let #(why, scene) = row
      assert #(why, pressed(scene, kick_start))
        == #(why, #([scenes.kick_refused_frame(result: 40, wait: 0)], [], []))
      assert #(why, pressed(scene, disband_start))
        == #(
          why,
          #([scenes.disband_refused_frame(result: 42, wait: 0)], [], []),
        )
    },
  )

  let inside = matched(dungeon_scene_support.group_copy(9))
  assert pressed(inside, kick_start)
    == #([], [finder_rule.StartKick(target)], [])
  assert pressed(inside, disband_start) == #([], [finder_rule.StartDisband], [])
  // A vote is cast from anywhere: the service knows who may.
  let kick_yes =
    finder_asked.FinderKickVote(message: finder_kick_vote.FinderKickVote(
      realm_id: target.realm_id,
      character_id: target.character_id,
      vote: 1,
    ))
  let disband_no =
    finder_asked.FinderDisbandVote(
      message: finder_disband_vote.FinderDisbandVote(vote: 0),
    )
  list.each([inside, matched(open_world)], fn(scene) {
    assert pressed(scene, kick_yes)
      == #([], [finder_rule.CastKick(target:, yes: True)], [])
    assert pressed(scene, disband_no)
      == #([], [finder_rule.CastDisband(yes: False)], [])
  })

  // A vote passed: the player is put out, and only one inside is told and moved.
  list.each([#(inside, 1, True), #(matched(open_world), 0, False)], fn(row) {
    let #(scene, exits, moves) = row
    let #(scene, outs) =
      dungeon_scene_support.steps(scene, [
        finder(scene, finder_rule.Voting(finder_rule.PutOut)),
      ])
    assert #(
        frames(outs, finder_match_exited.message_id),
        dungeon_scene_support.orders_move_out(scene, outs),
      )
      == #(exits, moves)
  })
}

// A dead player's respawn in a dungeon is a move within the copy (the Holocrypt): the unit that
// is leaving drops the move out a passed vote orders, so the arrival has to count the player out.
pub fn a_move_out_lost_to_a_respawn_ends_in_the_countdown_test() -> Nil {
  use <- owned_test.run(60_000)
  let copy = dungeon_scene_support.group_copy(9)
  let inside =
    dungeon_scene_support.matched(dungeon_scene_support.new_scene(), copy)
  let #(respawning, _) =
    dungeon_scene_support.steps(inside, [
      dungeon_scene_support.map_change(
        inside,
        dungeon_scene_support.start_place(),
      ),
      character_message.Answered(outcome: character_ask.Mapped(
        answer: map_message.Left,
      )),
    ])
  let put_out = finder(inside, finder_rule.Voting(finder_rule.PutOut))
  let party_left = left_group(inside, 9)
  let match_left = finder(inside, finder_rule.MatchLeft)
  // The countdowns begun over all the messages.
  let begun = fn(scene, messages) {
    list.fold(messages, #(scene, 0), fn(so_far, message) {
      let #(scene, outs) = dungeon_scene_support.steps(so_far.0, [message])
      #(scene, so_far.1 + frames(outs, pending_removal_start.message_id))
    })
  }
  // Each row: what the service says before the player arrives, and after.
  list.each(
    [
      #("all before", [put_out, party_left, match_left], []),
      #("the match's end after", [put_out, party_left], [match_left]),
      #("the party's end after", [put_out], [party_left, match_left]),
    ],
    fn(row) {
      let #(why, before, after) = row
      let #(scene, on_the_way) = begun(respawning, before)
      assert #(why, on_the_way) == #(why, 0)
      let #(joining, _) =
        dungeon_scene_support.steps(scene, [
          driver.unit_ended(scene.state.unit),
        ])
      let #(state, _) = character_rule.attached(state: joining.state)
      let #(_, there) =
        begun(Scene(..joining, state:), [
          character_message.GroupEntered(
            own_realm: joining.me.realm_id,
            map: copy,
          ),
          ..after
        ])
      assert #(why, there) == #(why, 1)
    },
  )
}

/// How the player is moved into the copy.
type Entry {
  MatchStart
  TeleportToInstance
  /// Sync to Group of the group 9.
  SyncToGroup
}

type WayOut {
  LeavePanel
  RemovalCountdown
  ExitPortal
  ExitInstance
}

/// The player, standing at `stood` in `map`, is moved into the copy `copy` and arrives there.
fn matched_in(
  scene: Scene,
  map: MapId,
  stood: Place,
  entry: Entry,
  copy: MapId,
) -> Scene {
  let scene = dungeon_scene_support.arrives(scene, map)
  let facts =
    unit_facts.Facts(..dungeon_scene_support.facts(dead: False), place: stood)
  let #(scene, outs) = case entry {
    MatchStart ->
      dungeon_scene_support.steps(scene, [
        finder(scene, match_started(None)),
      ])
    TeleportToInstance -> {
      let #(scene, _) =
        dungeon_scene_support.steps(scene, [
          finder(scene, finder_rule.MatchShown(11)),
        ])
      dungeon_scene_support.steps(scene, [
        presses(scenes.teleport(), dead: False),
      ])
    }
    SyncToGroup ->
      dungeon_scene_support.steps(scene, [
        character_message.Forwarded(
          seq: 7,
          intent: intent_character.AfterUnit(
            client_request.Instance(
              asked: instance_asked.GroupInstanceGoto(
                message: GroupInstanceGoto(group_id: 9),
              ),
            ),
          ),
          facts:,
        ),
      ])
  }
  let #(scene, answered) = answered_with(scene, outs, facts)
  assert dungeon_scene_support.leaves(list.append(outs, answered)) == 1
    as "moved in"
  assert joins_copy(scene) == copy as "into the match's copy"
  lands(scene, copy).0
}

/// The move the unit asks for as the player leaves the copy by `way`.
fn way_out(scene: Scene, way: WayOut) -> #(Scene, character_message.Move) {
  let moved_out = fn(scene: Scene, outs) {
    assert dungeon_scene_support.orders_move_out(scene, outs)
    let unit =
      dungeon_scene_support.unit_at(
        place: dungeon_scene_support.deep_inside(),
        dead: False,
      )
    #(scene, dungeon_scene_support.moved_out(unit).1)
  }
  let #(scene, outs) = case way {
    LeavePanel -> {
      let #(scene, outs) =
        dungeon_scene_support.steps(scene, [
          presses(scenes.leave_match(), dead: False),
        ])
      moved_out(scene, outs)
    }
    RemovalCountdown -> {
      let #(scene, _) =
        dungeon_scene_support.steps(scene, [left_group(scene, 9)])
      let #(scene, _) =
        dungeon_scene_support.steps(scene, [
          finder(scene, finder_rule.MatchLeft),
        ])
      let #(scene, outs) =
        dungeon_scene_support.steps(scene, [
          character_message.Timer(timer: character_message.RemovalTimer(
            number: 1,
          )),
        ])
      moved_out(scene, outs)
    }
    ExitPortal -> {
      let #(leaving, _) =
        dungeon_scene_support.used_object(
          unit: dungeon_scene_support.unit_at(
            place: dungeon_scene_support.deep_inside(),
            dead: False,
          ),
          creature_id: 40_771,
        )
      #(scene, departures.due(entered: leaving).1)
    }
    ExitInstance -> {
      let unit =
        dungeon_scene_support.unit_at(
          place: dungeon_scene_support.deep_inside(),
          dead: True,
        )
      #(scene, dungeon_scene_support.chose(unit:, choice: 32).1)
    }
  }
  let assert [move] = dungeon_scene_support.moves_asked(outs:)
    as "one change of map"
  #(scene, move)
}

/// Where the join after the character's taking of `move` puts the player.
fn joins_place(scene: Scene, move: character_message.Move) -> List(Place) {
  let #(scene, outs) =
    dungeon_scene_support.steps(scene, [
      character_message.MapChange(from: scene.state.unit, move:),
    ])
  moved(scene, outs)
}

pub fn a_way_out_of_a_matchs_copy_leads_back_to_where_the_player_stood_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = dungeon_scene_support.new_scene()
  let own = dungeon_scene_support.own_copy(fresh)
  let entrance = dungeon_scene_support.return_place()
  let stood =
    place_support.at(
      world_id: 51,
      world_zone_id: 0,
      x: 4000.0,
      y: -900.0,
      z: -4000.0,
    )
  let city = MapId(world_id: 51, instance: 0)
  let in_stormtalon =
    place_support.at(
      world_id: 382,
      world_zone_id: 0,
      x: 100.0,
      y: -900.0,
      z: 100.0,
    )
  let stormtalon = MapId(world_id: 382, instance: fresh.me.character_id)
  let plot = skyplot_property.skyplot(tables: fresh.rules.tables).entry
  let on_plot = MapId(world_id: residence_map.skyplot_world_id, instance: 5)
  let grouped =
    dungeon_scene_support.arrives(fresh, city)
    |> dungeon_scene_support.in_group(9, fresh.me)
  let shared = dungeon_scene_support.group_copy(9)
  let inside = matched_in(fresh, city, stood, MatchStart, own)
  let inside_grouped = dungeon_scene_support.in_group(inside, 9, fresh.me)
  let deep = dungeon_scene_support.deep_inside()

  // Each row: the case, how the player went in, its way out and where it comes out.
  [
    #("leave panel", fresh, city, stood, MatchStart, own, LeavePanel, stood),
    #(
      "30 s removal",
      grouped,
      city,
      stood,
      MatchStart,
      shared,
      RemovalCountdown,
      stood,
    ),
    #("exit portal", fresh, city, stood, MatchStart, own, ExitPortal, stood),
    #("Exit Instance", fresh, city, stood, MatchStart, own, ExitInstance, stood),
    #(
      "Teleport to Instance",
      fresh,
      city,
      stood,
      TeleportToInstance,
      own,
      ExitPortal,
      stood,
    ),
    #(
      "a second match, from inside the first one's copy",
      inside_grouped,
      own,
      deep,
      MatchStart,
      shared,
      ExitPortal,
      stood,
    ),
    #(
      "Sync to Group, from inside its match's copy",
      inside_grouped,
      own,
      deep,
      SyncToGroup,
      shared,
      ExitPortal,
      stood,
    ),
    #(
      "moved from another dungeon",
      fresh,
      stormtalon,
      in_stormtalon,
      MatchStart,
      own,
      ExitPortal,
      entrance,
    ),
    #(
      "moved from a plot",
      fresh,
      on_plot,
      plot,
      MatchStart,
      own,
      ExitPortal,
      entrance,
    ),
  ]
  |> list.each(fn(row) {
    let #(why, scene, map, place, entry, copy, way, back) = row
    let inside = matched_in(scene, map, place, entry, copy)
    let #(inside, move) = way_out(inside, way)
    assert #(why, joins_place(inside, move)) == #(why, [back])
  })

  // An arrival in the same copy again, as after a crash of its map, keeps the place.
  let again = dungeon_scene_support.arrives(inside, own)
  let #(again, move) = way_out(again, ExitPortal)
  assert joins_place(again, move) == [stood] as "the same copy again"

  // In by the entrance on foot, with no match, and in after a new login, whose character
  // holds no place: the entrance.
  let on_foot =
    dungeon_scene_support.arrives(fresh, city)
    |> dungeon_scene_support.arrives(own)
  let #(on_foot, move) = way_out(on_foot, ExitPortal)
  assert joins_place(on_foot, move) == [entrance] as "on foot"
  let login = dungeon_scene_support.arrives(fresh, own)
  let #(login, _) =
    dungeon_scene_support.steps(login, [
      finder(login, finder_rule.MatchShown(11)),
    ])
  let #(login, move) = way_out(login, ExitPortal)
  assert joins_place(login, move) == [entrance] as "after a new login"

  // An arrival anywhere else forgets the place: back in on foot, the entrance.
  let elsewhere =
    matched_in(fresh, city, stood, MatchStart, own)
    |> dungeon_scene_support.arrives(city)
    |> dungeon_scene_support.arrives(own)
  let #(elsewhere, move) = way_out(elsewhere, ExitPortal)
  assert joins_place(elsewhere, move) == [entrance] as "forgotten"

  // A move from the copy to another place than its entrance goes where it asks.
  let recalled =
    character_message.Move(
      place: plot,
      health: Some(100),
      told: None,
      kind: character_message.Ordered,
    )
  assert joins_place(inside, recalled) == [plot] as "a recall"
}
