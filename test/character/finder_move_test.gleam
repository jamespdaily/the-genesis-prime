//// What the character's rule does with the moves of a group finder's match: into the match's
//// copy when it starts, by the match panel's buttons, and out of it. Expected values come from
//// these places.
//// - `World 1336`: the Ruins of Kel Voreth, MatchingGameMap 11. `WorldLocation2 40297`: its
////   start (a marked guess). `WorldLocation2 24997`: its return place, in World 22.
//// - `opcode.0x5da`, `0x606`: the match panel's Leave Group and Teleport to Instance.
////   `opcode.0x5bf`: the player is inside its match. `opcode.0x5e1`: result 21, not queued.
//// - `opcode.0x689`, `0x688`: the removal window of a player in a copy that is not its group's.
////   `LocalizedText.672408`: the ways out of a dungeon.
//// - That a player alone gets a fresh copy at its match's start, and that a dead player is not
////   moved, are this project's guesses.

import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, AskCopy, AskMap, Grouped, Joins, ToUnit,
}
import genesis_prime/character/group/group
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/pending_removal_cancel
import genesis_prime/data/message/pending_removal_start
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{
  type Delivery, type Identity, Addressed, GroupId,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support.{type Player} as driver
import support/facts_support
import support/finder_scene_support as scenes
import support/friendship_support
import support/groups_rule_support as groups
import support/quest_plan_support
import tools/owned_test

/// The player of these tests in the world, with its identity to the groups.
type Scene {
  Scene(player: Player, rules: Rules, me: Identity, state: character.State)
}

fn new_scene() -> Scene {
  let #(player, rules) = driver.a_medic_at(level: 30)
  let me =
    groups_rule.Identity(
      realm_id: friendship_support.realm(),
      character_id: store.character_id_number(
        player.character.loaded.character_id,
      ),
    )
  Scene(player:, rules:, me:, state: player.character)
}

fn steps(
  scene: Scene,
  messages: List(character_message.Message),
) -> #(Scene, List(Out)) {
  let #(state, outs) =
    driver.steps(state: scene.state, rules: scene.rules, messages:)
  #(Scene(..scene, state:), outs)
}

fn own_copy(scene: Scene) -> MapId {
  MapId(world_id: 1336, instance: scene.me.character_id)
}

fn group_copy(number: Int) -> MapId {
  MapId(world_id: 1336, instance: -number)
}

const open_world = MapId(world_id: 22, instance: 0)

fn arrives(scene: Scene, map: MapId) -> Scene {
  steps(scene, [
    character_message.GroupEntered(own_realm: scene.me.realm_id, map:),
  ]).0
}

fn delivery(scene: Scene, delivery: Delivery) -> character_message.Message {
  character_message.GroupDelivered(Addressed(to: scene.me, delivery:))
}

fn finder(
  scene: Scene,
  notice: finder_rule.Notice,
) -> character_message.Message {
  delivery(scene, groups_rule.Finder(notice:))
}

fn in_group(scene: Scene, number: Int) -> Scene {
  let me =
    groups_rule.Member(
      ..groups.leader(1),
      card: groups_rule.Card(..groups.card(1), identity: scene.me),
    )
  steps(scene, [
    delivery(
      scene,
      groups.joined(number:, leader: scene.me, members: [me, groups.member(2)]),
    ),
  ]).0
}

fn left_group(scene: Scene, number: Int) -> character_message.Message {
  delivery(
    scene,
    groups_rule.Left(group: GroupId(number), reason: group_remove_reason.Left),
  )
}

fn facts(dead dead: Bool) -> Facts {
  let facts = facts_support.none()
  unit_facts.Facts(..facts, life: unit_facts.OwnLife(..facts.life, dead:))
}

/// The client's press of a button of the finder, forwarded by the unit.
fn presses(asked: FinderAsked, dead dead: Bool) -> character_message.Message {
  character_message.Forwarded(
    seq: 7,
    intent: intent_character.Finder(asked:),
    facts: facts(dead:),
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

/// The unit answers every probe among `outs`: what was decided before and after.
fn answered(
  scene: Scene,
  outs: List(Out),
  dead dead: Bool,
) -> #(Scene, List(Out)) {
  let #(scene, after) =
    steps(
      scene,
      list.map(probes(outs), fn(probe) {
        character_message.Faced(
          from: scene.state.unit,
          probe:,
          facts: facts(dead:),
        )
      }),
    )
  #(scene, list.append(outs, after))
}

/// A copy of the player's is asked to reset, and answers that it did.
fn resets(outs: List(Out)) -> List(MapId) {
  list.filter_map(outs, fn(out) {
    case out {
      AskCopy(map:, message: map_message.ResetCopy, ..) -> Ok(map)
      _ -> Error(Nil)
    }
  })
}

fn reset_done(scene: Scene, outs: List(Out)) -> #(Scene, List(Out)) {
  let #(scene, after) =
    steps(
      scene,
      list.map(resets(outs), fn(_) {
        character_message.Answered(
          outcome: character_ask.Mapped(answer: map_message.CopyReset(
            reset: True,
          )),
        )
      }),
    )
  #(scene, list.append(outs, after))
}

fn leaves(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      AskMap(message: map_message.Leave(..), ..) -> True
      _ -> False
    }
  })
}

fn map_change(scene: Scene, place: Place) -> character_message.Message {
  character_message.MapChange(
    from: scene.state.unit,
    move: character_message.Move(
      place:,
      health: Some(100),
      told: None,
      kind: character_message.Ordered,
    ),
  )
}

/// The leave's answer and the old unit's end: where the player joins.
fn ended(scene: Scene) -> #(Scene, List(Place)) {
  let unit = scene.state.unit
  let #(scene, outs) =
    steps(scene, [
      character_message.Answered(outcome: character_ask.Mapped(
        answer: map_message.Left,
      )),
      driver.unit_ended(unit),
    ])
  #(
    scene,
    list.filter_map(outs, fn(out) {
      case out {
        Joins(place:, ..) -> Ok(place)
        _ -> Error(Nil)
      }
    }),
  )
}

/// The probe, the leave and the join of a move into a match's copy: the maps the move leads to.
fn moved(scene: Scene, outs: List(Out)) -> List(Place) {
  assert leaves(outs) == 1 as "one leave of the map"
  ended(scene).1
}

fn start_place() -> Place {
  quest_plan_support.place_of(location_id: 40_297)
}

/// The copy the join after the leave takes the player into.
fn joins_copy(scene: Scene) -> List(MapId) {
  let #(scene, _) = ended(scene)
  let assert Some(map) = scene.state.group.stands as "the copy is named"
  [map]
}

fn frames(outs: List(Out), id: Int) -> Int {
  list.count(driver.all_frames(outs), fn(frame) { frame.message_id == id })
}

/// The match starts, the copy answers a reset asked of it and the unit answers the probe.
fn started(scene: Scene, dead dead: Bool) -> #(Scene, List(Out)) {
  let #(scene, outs) =
    steps(scene, [finder(scene, finder_rule.MatchStarted(11))])
  let #(scene, outs) = reset_done(scene, outs)
  answered(scene, outs, dead:)
}

pub fn a_match_start_takes_the_player_to_the_matchs_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = new_scene()
  let outside = arrives(fresh, open_world)
  let to = fn(why, scene, copy) {
    let #(scene, outs) = started(scene, dead: False)
    assert #(why, leaves(outs)) == #(why, 1)
    assert #(why, ended(scene).1) == #(why, [start_place()])
    assert #(why, joins_copy(scene)) == #(why, [copy])
  }
  to("alone", outside, own_copy(fresh))
  to("with others", in_group(outside, 9), group_copy(9))
  to(
    "from its own copy, with others",
    arrives(fresh, own_copy(fresh)) |> in_group(9),
    group_copy(9),
  )

  let #(_, outs) = started(arrives(fresh, own_copy(fresh)), dead: False)
  assert leaves(outs) == 0 && resets(outs) == [] && frames(outs, 0x5bf) == 1
    as "a player alone in its own copy stays"

  // In the copy of a group it has left, the countdown running.
  let old = arrives(fresh, group_copy(5)) |> in_group(5)
  let #(old, outs) = steps(old, [left_group(old, 5)])
  assert frames(outs, pending_removal_start.message_id) == 1
  let #(old, outs) = started(in_group(old, 9), dead: False)
  assert leaves(outs) == 1
    && frames(outs, pending_removal_cancel.message_id) == 1
    as "the countdown ends and the player is moved"
  assert joins_copy(old) == [group_copy(9)]

  let #(_, outs) = started(in_group(outside, 9), dead: True)
  assert probes(outs) != [] && leaves(outs) == 0 as "a dead player is not moved"
}

pub fn a_move_lost_between_two_maps_is_made_at_the_next_arrival_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = new_scene()
  let return_place = quest_plan_support.place_of(location_id: 24_997)
  list.each([False, True], fn(dead) {
    let scene = arrives(fresh, MapId(world_id: 870, instance: 0)) |> in_group(9)
    // The match starts while the player leaves one map for another.
    let #(leaving, _) = steps(scene, [map_change(scene, return_place)])
    let #(leaving, _) =
      steps(leaving, [
        character_message.Answered(outcome: character_ask.Mapped(
          answer: map_message.Left,
        )),
      ])
    let #(leaving, outs) =
      steps(leaving, [finder(leaving, finder_rule.MatchStarted(11))])
    assert probes(outs) == [] && leaves(outs) == 0
    let #(joining, _) = steps(leaving, [driver.unit_ended(leaving.state.unit)])
    let #(state, _) = character_rule.attached(state: joining.state)
    let joined = Scene(..joining, state:)
    let #(there, outs) =
      steps(joined, [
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
    assert #(dead, leaves(outs)) == #(dead, moves)
    // The player arrives elsewhere once more: the move was owed once.
    let there = case dead {
      True -> there
      False -> {
        let #(joining, _) = ended(there)
        let #(state, _) = character_rule.attached(state: joining.state)
        Scene(..joining, state:)
      }
    }
    let #(_, outs) =
      steps(there, [
        character_message.GroupEntered(
          own_realm: there.me.realm_id,
          map: open_world,
        ),
      ])
    assert #(dead, probes(outs)) == #(dead, []) as "once"
  })
}

pub fn only_the_start_of_a_match_alone_resets_the_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = new_scene()
  let outside = arrives(fresh, open_world)
  let #(_, outs) =
    steps(outside, [finder(outside, finder_rule.MatchStarted(11))])
  assert resets(outs) == [own_copy(fresh)] as "a match alone starts"

  let #(shown, outs) =
    steps(outside, [finder(outside, finder_rule.MatchShown(11))])
  assert resets(outs) == [] && probes(outs) == [] as "a login"
  let #(_, outs) = steps(shown, [presses(scenes.teleport(), dead: False)])
  assert resets(outs) == [] && probes(outs) != [] as "Teleport to Instance"

  let pair = in_group(outside, 9)
  let #(_, outs) = steps(pair, [finder(pair, finder_rule.MatchStarted(11))])
  assert resets(outs) == [] && probes(outs) != [] as "a match of two"
}

pub fn teleport_to_instance_takes_a_living_member_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = new_scene()
  let shown = fn(scene: Scene) {
    steps(scene, [finder(scene, finder_rule.MatchShown(11))]).0
  }
  let outside = shown(arrives(fresh, open_world))
  let #(scene, outs) = steps(outside, [presses(scenes.teleport(), dead: False)])
  let #(scene, outs) = answered(scene, outs, dead: False)
  assert moved(scene, outs) == [start_place()]
  assert joins_copy(scene) == [own_copy(fresh)]

  let refused = fn(why, scene, dead) {
    let #(_, outs) = steps(scene, [presses(scenes.teleport(), dead:)])
    assert #(why, probes(outs), leaves(outs)) == #(why, [], 0)
    assert #(why, driver.logs(outs) != []) == #(why, True)
  }
  refused("dead", outside, True)
  refused("inside already", shown(arrives(fresh, own_copy(fresh))), False)

  let #(_, outs) =
    steps(arrives(fresh, open_world), [
      presses(scenes.teleport(), dead: False),
    ])
  assert driver.settled_frames(outs)
    == [scenes.result_frame(result: 21, status: 0)]
    as "no match"
}

fn moves_out(scene: Scene, outs: List(Out)) -> Bool {
  list.contains(outs, ToUnit(unit_message.MovedOut(from: scene.state.address)))
}

fn tells_leave(outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Grouped(effect: group.TellGroups(
        message: groups_rule.Message(
          command: groups_rule.Finds(ask: finder_rule.LeaveMatch, ..),
          ..,
        ),
        ..,
      )) -> True
      _ -> False
    }
  })
}

pub fn leaving_the_match_moves_out_only_a_player_inside_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = new_scene()
  let matched = fn(map) {
    let scene = arrives(fresh, map) |> in_group(9)
    steps(scene, [finder(scene, finder_rule.MatchShown(11))]).0
  }
  let inside = matched(group_copy(9))
  // The party ends for the player, as the service sends it.
  let ended_party = fn(scene) {
    let #(scene, left) = steps(scene, [left_group(scene, 9)])
    let #(scene, told) = steps(scene, [finder(scene, finder_rule.MatchLeft)])
    #(scene, list.append(left, told))
  }
  list.each([False, True], fn(dead) {
    let #(scene, outs) = steps(inside, [presses(scenes.leave_match(), dead:)])
    assert #(dead, tells_leave(outs), moves_out(scene, outs))
      == #(dead, True, True)
    let #(_, outs) = ended_party(scene)
    assert #(dead, frames(outs, pending_removal_start.message_id)) == #(dead, 0)
      as "no countdown for a player on its way out"
  })

  let outside = matched(open_world)
  let #(scene, outs) =
    steps(outside, [presses(scenes.leave_match(), dead: False)])
  assert tells_leave(outs) && !moves_out(scene, outs) as "outside: not moved"

  let #(scene, outs) = ended_party(inside)
  assert frames(outs, pending_removal_start.message_id) == 1
    && !moves_out(scene, outs)
    as "by the party's own menu: the 30 seconds"
}
