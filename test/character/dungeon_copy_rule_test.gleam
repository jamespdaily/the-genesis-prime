//// What the character's rule does about the copy of a dungeon the player is in or asks about:
//// the move out, the entrance's question, the reset, Sync to Group and the list of saved
//// instances. Expected values come from these places.
//// - `World 1336`: the Ruins of Kel Voreth. `WorldLocation2 40297`: its start (a marked
////   guess). `WorldLocation2 24997`: its return place, in World 22.
//// - `opcode.0x689`, `0x688`: the removal window opens and closes. `opcode.0x57c`: its leave
////   button.
//// - `opcode.0x411`: Sync to Group. `opcode.0x443` with `lua.GroupLib.ActionResult`: 13 not in
////   the group, 27 already in its instance.
//// - `opcode.0x719`, `0x71a`: /raidinfo and its list, empty, since a dungeon has no lockout.
////   `opcode.0x7b4`: /resetinstances, answered by a system line of the server's own words (a
////   marked guess) and by no `0x154` or `0x155`, which answer the dialog.
//// - The issue's decisions: the first accepted move out wins, and the window closes before the
////   world changes; only the group's leader, or a player alone, resets a copy, and only an
////   empty one; a dead player does not sync.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, AskCopy, AskMap, Joins, ToUnit,
}
import genesis_prime/character/group/group
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/group_action_result.{
  AlreadyInGroupInstance, NotInGroup,
}
import genesis_prime/data/message/group_instance_goto.{GroupInstanceGoto}
import genesis_prime/data/message/group_operation_result
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/message/pending_removal_cancel
import genesis_prime/data/message/pending_removal_leave.{PendingRemovalLeave}
import genesis_prime/data/message/saved_instances.{SavedInstances}
import genesis_prime/data/message/saved_instances_request.{SavedInstancesRequest}
import genesis_prime/data/message/saved_instances_reset_request.{
  SavedInstancesResetRequest,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/groups/groups_rule.{
  type Delivery, type Identity, Addressed, GroupId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{type Option, None, Some}
import root/unit_take_support
import support/character_rule_driver_support.{type Player} as driver
import support/facts_support
import support/friendship_support
import support/groups_rule_support as groups
import support/place_support
import support/portal_support
import support/quest_plan_support
import tools/owned_test
import unit/life/player_life_support

/// The player of these tests in the world, with its identity to the groups.
type Scene {
  Scene(player: Player, rules: Rules, me: Identity, state: character.State)
}

fn new_scene() -> Scene {
  let #(player, rules) = driver.a_medic_at(level: 22)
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

/// The player arrives in `map`.
fn arrives(scene: Scene, map: MapId) -> Scene {
  steps(scene, [
    character_message.GroupEntered(own_realm: scene.me.realm_id, map:),
  ]).0
}

fn delivery(scene: Scene, delivery: Delivery) -> character_message.Message {
  character_message.GroupDelivered(Addressed(to: scene.me, delivery:))
}

/// The service's word that the player is in the group `number` that `leader` leads.
fn joined(scene: Scene, number: Int, leader: Identity) -> Delivery {
  let me =
    groups_rule.Member(
      ..groups.leader(1),
      card: groups_rule.Card(..groups.card(1), identity: scene.me),
    )
  groups_rule.Joined(
    roster: groups_rule.Roster(
      group: GroupId(number),
      leader:,
      max_size: 5,
      members: [me, groups.member(2)],
    ),
  )
}

/// The other member of the groups of these tests.
fn other() -> Identity {
  groups.id(2)
}

fn in_group(scene: Scene, number: Int, leader: Identity) -> Scene {
  steps(scene, [delivery(scene, joined(scene, number, leader))]).0
}

/// A player in the copy of the group 9 that has left it: the countdown number 1 runs.
fn counted_out() -> #(Scene, List(Out)) {
  let scene = arrives(new_scene(), group_copy(9))
  let scene = in_group(scene, 9, scene.me)
  steps(scene, [
    delivery(
      scene,
      groups_rule.Left(group: GroupId(9), reason: group_remove_reason.Left),
    ),
  ])
}

fn facts(dead dead: Bool) -> Facts {
  let facts = facts_support.none()
  unit_facts.Facts(..facts, life: unit_facts.OwnLife(..facts.life, dead:))
}

/// The client's message of the feature `instance`, forwarded by the unit.
fn says(asked: InstanceAsked, facts: Facts) -> character_message.Message {
  character_message.Forwarded(
    seq: 7,
    intent: intent_character.Instance(asked:),
    facts:,
  )
}

fn leave_button() -> InstanceAsked {
  instance_asked.PendingRemovalLeave(message: PendingRemovalLeave)
}

fn sync(group_id: Int) -> InstanceAsked {
  instance_asked.GroupInstanceGoto(message: GroupInstanceGoto(group_id:))
}

fn timer(number: Int) -> character_message.Message {
  character_message.Timer(timer: character_message.RemovalTimer(number:))
}

fn moved_out(scene: Scene) -> Out {
  ToUnit(unit_message.MovedOut(from: scene.state.address))
}

fn orders_move_out(scene: Scene, outs: List(Out)) -> Bool {
  list.contains(outs, moved_out(scene))
}

/// The move the unit asks its character for, to `place`.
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

fn return_place() -> Place {
  quest_plan_support.place_of(location_id: 24_997)
}

fn start_place() -> Place {
  quest_plan_support.place_of(location_id: 40_297)
}

fn leaves(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      AskMap(message: map_message.Leave(..), ..) -> True
      _ -> False
    }
  })
}

/// The leave's answer and the old unit's end: the places the outs join.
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

pub fn the_countdowns_end_or_the_leave_button_moves_the_player_outside_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, _) = counted_out()
  list.each([True, False], fn(dead) {
    let #(_, outs) = steps(scene, [says(leave_button(), facts(dead:))])
    assert orders_move_out(scene, outs) as "the window's leave button"
  })
  let #(_, outs) = steps(scene, [timer(1)])
  assert orders_move_out(scene, outs) as "the countdown's end"
  // The unit moves its player to the return place, alive with the health it has, and dead the
  // way Exit Instance does, alive again at full health.
  let assert #([#(place, Some(_))], player_life.Alive) =
    unit_moved_out(dead: False)
  assert place == return_place()
  assert unit_moved_out(dead: True)
    == #([#(return_place(), None)], player_life.Alive)

  // With no countdown the button moves nobody.
  let calm = arrives(new_scene(), group_copy(9))
  let calm = in_group(calm, 9, calm.me)
  let #(_, outs) = steps(calm, [says(leave_button(), facts(dead: False))])
  assert !orders_move_out(calm, outs)
  assert driver.logs(outs) != [] as "refused and logged"
}

pub fn the_first_move_out_wins_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, _) = counted_out()

  // Exit Instance, then the countdown's end.
  let #(leaving, outs) = steps(scene, [map_change(scene, return_place())])
  assert leaves(outs) == 1
  let #(late, outs) = steps(leaving, [timer(1)])
  assert !orders_move_out(leaving, outs) && leaves(outs) == 0
  assert ended(late).1 == [return_place()]

  // The countdown's end, then Exit Instance: the unit's two moves, the first one taken.
  let #(timed, outs) = steps(scene, [timer(1)])
  assert orders_move_out(scene, outs)
  let #(leaving, outs) = steps(timed, [map_change(timed, return_place())])
  assert leaves(outs) == 1
  let #(second, outs) = steps(leaving, [map_change(leaving, start_place())])
  assert leaves(outs) == 0 as "a player leaving its map starts no second move"
  assert ended(second).1 == [return_place()]

  // Sync to Group, then the countdown's end.
  let synced = in_group(scene, 3, other())
  let #(leaving, outs) = steps(synced, [says(sync(3), facts(dead: False))])
  assert leaves(outs) == 1
  let #(late, outs) = steps(leaving, [timer(1)])
  assert !orders_move_out(leaving, outs) && leaves(outs) == 0
  assert ended(late).1 == [start_place()]
}

fn closes(frame: Frame) -> Bool {
  frame.message_id == pending_removal_cancel.message_id
}

/// Where in the outs the window closes and where the unit is told to leave, -1 for neither.
fn order(outs: List(Out)) -> #(Int, Int) {
  let at = fn(wanted: fn(Out) -> Bool) {
    list.index_fold(outs, -1, fn(found, out, index) {
      case wanted(out) {
        True -> index
        False -> found
      }
    })
  }
  #(
    at(fn(out) { list.any(driver.all_frames([out]), closes) }),
    at(fn(out) {
      case out {
        ToUnit(unit_message.Leave(..)) -> True
        _ -> False
      }
    }),
  )
}

pub fn leaving_the_copy_closes_the_countdown_before_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, _) = counted_out()
  let #(_, outs) = steps(scene, [map_change(scene, return_place())])
  let #(window, world) = order(outs)
  assert window >= 0 && window < world as "the window closes first"
  assert list.contains(
    outs,
    character_rule.Grouped(group.CancelsRemoval(number: 1)),
  )
    as "and its timer ends"

  // A move that stays in the dungeon, the Holocrypt's, keeps the countdown.
  let #(_, outs) = steps(scene, [map_change(scene, start_place())])
  assert order(outs).0 == -1
}

/// The asks of the outs about a dungeon's copy.
fn copy_asks(outs: List(Out)) -> List(#(MapId, map_message.Message)) {
  list.filter_map(outs, fn(out) {
    case out {
      AskCopy(map:, message:, ..) -> Ok(#(map, message))
      _ -> Error(Nil)
    }
  })
}

fn copy_answers(outcome: character_ask.Outcome) -> character_message.Message {
  character_message.Answered(outcome:)
}

fn mapped(answer: map_message.Outgoing) -> character_message.Message {
  copy_answers(character_ask.Mapped(answer:))
}

/// What the outs tell the unit about the entrance and the reset.
fn told_unit(outs: List(Out)) -> List(unit_message.CharacterMessage) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.EntranceAnswered(..) as message)
      | ToUnit(unit_message.ResetAnswered(..) as message) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

fn entrance_asked(scene: Scene) -> character_message.Message {
  character_message.EntranceAsked(
    from: scene.state.unit,
    visit: 4,
    world_id: 1336,
  )
}

fn reset_asked(scene: Scene) -> character_message.Message {
  character_message.ResetAsked(from: scene.state.unit, visit: 4, world_id: 1336)
}

fn reset_told(scene: Scene, done: Bool) -> unit_message.CharacterMessage {
  unit_message.ResetAnswered(
    from: scene.state.address,
    visit: 4,
    world_id: 1336,
    done:,
  )
}

pub fn an_old_answer_opens_no_dialog_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = arrives(new_scene(), MapId(world_id: 22, instance: 0))
  let #(asking, outs) = steps(scene, [entrance_asked(scene)])
  assert copy_asks(outs) == [#(own_copy(scene), map_message.InUse)]
  let answer = mapped(map_message.CopyUse(in_use: True))
  let #(_, outs) = steps(asking, [answer])
  assert told_unit(outs)
    == [
      unit_message.EntranceAnswered(
        from: scene.state.address,
        visit: 4,
        in_use: True,
      ),
    ]
    as "the unit is told of the visit it asked about"

  // The group changed while the question was out: the copy asked about is no more the one.
  let #(changed, _) =
    steps(asking, [delivery(asking, joined(asking, 3, other()))])
  let #(_, outs) = steps(changed, [answer])
  assert told_unit(outs) == [] as "the group changed"

  // The unit that asked is gone.
  let moved =
    Scene(
      ..asking,
      state: character.State(
        ..asking.state,
        unit: unit_address.issue(
          map: MapId(world_id: 22, instance: 0),
          incarnation: 99,
          number: 9,
          rank: 1,
        ),
      ),
    )
  let #(_, outs) = steps(moved, [answer])
  assert told_unit(outs) == [] as "a new unit"

  // The unit's half: it shows the dialog only for the visit that is still going on.
  let start = portal_support.player(level: 22)
  let entrance = portal_support.along_x(unit: start, metres: 100.0)
  let unit =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: entrance,
    )
  let at = fn(unit: unit_state.State, metres: Float) {
    portal_support.walked(unit:, to: portal_support.along_x(start, metres))
  }
  let #(near, _) = at(unit, 90.0)
  let #(inside, outs) = at(near, 99.0)
  let assert Ok(first) = portal_support.visit(outs) as "the entrance asks"
  let shows = fn(unit: unit_state.State) {
    portal_support.shown_existing(
      portal_support.answered(unit:, visit: first, in_use: True).1,
    )
  }
  assert shows(inside) == Ok(0) as "the visit still going on"
  let #(off, _) = at(inside, 90.0)
  let #(back, outs) = at(off, 99.0)
  let assert Ok(second) = portal_support.visit(outs)
  assert second != first
  list.each(
    [
      #("walked off", off),
      #("walked off and back", back),
      #("died", unit_state.State(..inside, life: player_life_support.dead())),
      #("leaving", unit_state.State(..inside, departing: Some(start_place()))),
    ],
    fn(row) {
      let #(why, unit) = row
      assert #(why, shows(unit)) == #(why, Error(Nil))
    },
  )
}

pub fn only_an_empty_copy_is_reset_and_only_by_its_owner_or_leader_test() -> Nil {
  use <- owned_test.run(60_000)
  let alone = arrives(new_scene(), MapId(world_id: 22, instance: 0))
  let me = alone.me
  let leader = in_group(alone, 3, me)
  let member = in_group(alone, 3, other())
  let promoted = fn(scene: Scene, to: Identity) {
    steps(scene, [
      delivery(scene, groups_rule.Promoted(group: GroupId(3), leader: to)),
    ]).0
  }
  list.each(
    [
      #("alone", alone, own_copy(alone)),
      #("the leader", leader, group_copy(3)),
      #("made leader since", promoted(member, me), group_copy(3)),
    ],
    fn(row) {
      let #(why, scene, copy) = row
      let #(_, outs) = steps(scene, [reset_asked(scene)])
      assert #(why, copy_asks(outs)) == #(why, [#(copy, map_message.ResetCopy)])
    },
  )
  list.each(
    [#("a member", member), #("no longer leader", promoted(leader, other()))],
    fn(row) {
      let #(why, scene) = row
      let #(_, outs) = steps(scene, [reset_asked(scene)])
      assert #(why, copy_asks(outs), told_unit(outs))
        == #(why, [], [reset_told(scene, False)])
    },
  )
  // What the map's answer, or none, tells the unit.
  let #(asking, _) = steps(alone, [reset_asked(alone)])
  list.each(
    [
      #("an empty copy", mapped(map_message.CopyReset(reset: True)), True),
      #("an occupied copy", mapped(map_message.CopyReset(reset: False)), False),
      // No map runs the copy, so it is as new as a reset makes it.
      #("a copy not running", copy_answers(character_ask.NotRunning), True),
      #("no answer", copy_answers(character_ask.NoAnswerInTime), False),
    ],
    fn(row) {
      let #(why, answer, done) = row
      let #(_, outs) = steps(asking, [answer])
      assert #(why, told_unit(outs)) == #(why, [reset_told(asking, done)])
    },
  )
}

/// The system lines among the frames that settle the client's message.
fn lines(outs: List(Out)) -> Int {
  list.count(driver.settled_frames(outs), fn(frame) {
    frame.message_id == chat_line.message_id
  })
}

pub fn the_reset_command_answers_with_a_line_and_no_dialog_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let alone = arrives(new_scene(), MapId(world_id: 22, instance: 0))
  let command =
    says(
      instance_asked.SavedInstancesResetRequest(
        message: SavedInstancesResetRequest,
      ),
      facts(dead: False),
    )
  let #(asking, outs) = steps(alone, [command])
  assert copy_asks(outs) == [#(own_copy(alone), map_message.ResetCopy)]
    as "each built dungeon"
  list.each([True, False], fn(reset) {
    let #(_, outs) = steps(asking, [mapped(map_message.CopyReset(reset:))])
    assert list.map(driver.settled_frames(outs), fn(frame) { frame.message_id })
      == [chat_line.message_id]
      as "one system line, and neither 0x154 nor 0x155"
    assert told_unit(outs) == []
  })
  let member = in_group(alone, 3, other())
  let #(_, outs) = steps(member, [command])
  assert copy_asks(outs) == [] as "a member resets nothing"
  assert lines(outs) == 1
}

/// The result of 0x443 among the settling frames.
fn results(
  outs: List(Out),
) -> List(group_operation_result.GroupOperationResult) {
  list.filter_map(driver.all_frames(outs), fn(frame) {
    case frame.message_id == group_operation_result.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(result) = group_operation_result.decode(frame.body)
          as "the result decodes"
        Ok(result)
      }
    }
  })
}

/// The map the join after the move to `place` asks for.
fn joins_in(scene: Scene, place: Place) -> List(MapId) {
  let #(_, effects) =
    world_entry_support.rejoin_asked(
      character: scene.state,
      entered: scene.player.unit,
      landing: place,
    )
  list.filter_map(effects, fn(effect) {
    case effect {
      world_entry.AskMap(map:, ..) -> Ok(map)
      _ -> Error(Nil)
    }
  })
}

pub fn sync_to_group_moves_the_player_to_the_groups_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = arrives(new_scene(), own_copy(new_scene()))
  let scene = in_group(scene, 3, other())
  let #(leaving, outs) = steps(scene, [says(sync(3), facts(dead: False))])
  assert leaves(outs) == 1 && results(outs) == []
  assert copy_asks(outs) == []
    as "a copy that is not running is started by the join, asked nothing first"
  let #(left, places) = ended(leaving)
  assert places == [start_place()] as "the start of the dungeon"
  assert joins_in(left, start_place()) == [group_copy(3)]
    as "of the group's copy"

  let refused = fn(scene: Scene, group_id: Int) {
    let #(_, outs) = steps(scene, [says(sync(group_id), facts(dead: False))])
    assert leaves(outs) == 0
    list.map(results(outs), fn(row) { row.result })
  }
  let there = arrives(scene, group_copy(3))
  assert refused(there, 3) == [AlreadyInGroupInstance]
  assert refused(scene, 9) == [NotInGroup]

  let #(_, outs) = steps(scene, [says(sync(3), facts(dead: True))])
  assert leaves(outs) == 0 && driver.logs(outs) != []
    as "a dead player is refused and logged"
}

pub fn a_request_for_saved_raids_lists_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = arrives(new_scene(), MapId(world_id: 22, instance: 0))
  let #(_, outs) =
    steps(scene, [
      says(
        instance_asked.SavedInstancesRequest(message: SavedInstancesRequest),
        facts(dead: False),
      ),
    ])
  let assert [frame] = driver.settled_frames(outs) as "one answer"
  assert frame.message_id == saved_instances.message_id
  assert saved_instances.decode(frame.body) == Ok(SavedInstances(instances: []))
}

/// What the unit of a player in the dungeon, alive or dead, does with its character's word to
/// move it out: the moves it asks for, and whether it is alive after.
fn unit_moved_out(
  dead dead: Bool,
) -> #(List(#(Place, Option(Int))), player_life.State) {
  let deep =
    place_support.at(
      world_id: 1336,
      world_zone_id: 1662,
      x: 400.0,
      y: -870.0,
      z: 300.0,
    )
  let unit = unit_take_support.entered_as(class_id: 4, level: 22)
  let unit =
    unit_state.State(
      ..unit,
      entered_at: deep,
      movement: movement.entered(place: deep),
      life: case dead {
        True -> player_life_support.dead()
        False -> unit.life
      },
    )
  let #(after, outs) =
    unit_take_support.take(
      state: unit,
      input: unit_input.FromCharacter(unit_message.MovedOut(
        from: unit.character,
      )),
    )
  let moves =
    list.filter_map(outs, fn(written) {
      case written {
        out.ToCharacter(character_message.MapChange(move:, ..)) ->
          Ok(#(move.place, move.health))
        _ -> Error(Nil)
      }
    })
  #(moves, player_life.state(after.life))
}
