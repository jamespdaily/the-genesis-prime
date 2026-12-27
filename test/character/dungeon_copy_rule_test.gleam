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
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, AskCopy, ToUnit}
import genesis_prime/character/group/group
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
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
import genesis_prime/platform/groups/groups_rule.{type Identity, GroupId}
import genesis_prime/platform/socket/frame.{type Frame}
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
import support/character_rule_driver_support as driver
import support/dungeon_scene_support.{type Scene}
import support/groups_rule_support as groups
import support/place_support
import support/portal_support
import tools/owned_test
import unit/life/player_life_support

/// The other member of the groups of these tests.
fn other() -> Identity {
  groups.id(2)
}

/// A player in the copy of the group 9 that has left it: the countdown number 1 runs.
fn counted_out() -> #(Scene, List(Out)) {
  let scene =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      dungeon_scene_support.group_copy(9),
    )
  let scene = dungeon_scene_support.in_group(scene, 9, scene.me)
  dungeon_scene_support.steps(scene, [
    dungeon_scene_support.delivery(
      scene,
      groups_rule.Left(group: GroupId(9), reason: group_remove_reason.Left),
    ),
  ])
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

pub fn the_countdowns_end_or_the_leave_button_moves_the_player_outside_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, _) = counted_out()
  list.each([True, False], fn(dead) {
    let #(_, outs) =
      dungeon_scene_support.steps(scene, [
        says(leave_button(), dungeon_scene_support.facts(dead:)),
      ])
    assert dungeon_scene_support.orders_move_out(scene, outs)
      as "the window's leave button"
  })
  let #(_, outs) = dungeon_scene_support.steps(scene, [timer(1)])
  assert dungeon_scene_support.orders_move_out(scene, outs)
    as "the countdown's end"
  // The unit moves its player to the return place, alive with the health it has, and dead the
  // way Exit Instance does, alive again at full health.
  let assert #([#(place, Some(_))], player_life.Alive) =
    unit_moved_out(dead: False)
  assert place == dungeon_scene_support.return_place()
  assert unit_moved_out(dead: True)
    == #([#(dungeon_scene_support.return_place(), None)], player_life.Alive)

  // With no countdown the button moves nobody.
  let calm =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      dungeon_scene_support.group_copy(9),
    )
  let calm = dungeon_scene_support.in_group(calm, 9, calm.me)
  let #(_, outs) =
    dungeon_scene_support.steps(calm, [
      says(leave_button(), dungeon_scene_support.facts(dead: False)),
    ])
  assert !dungeon_scene_support.orders_move_out(calm, outs)
  assert driver.logs(outs) != [] as "refused and logged"
}

pub fn the_first_move_out_wins_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(scene, _) = counted_out()

  // Exit Instance, then the countdown's end.
  let #(leaving, outs) =
    dungeon_scene_support.steps(scene, [
      dungeon_scene_support.map_change(
        scene,
        dungeon_scene_support.return_place(),
      ),
    ])
  assert dungeon_scene_support.leaves(outs) == 1
  let #(late, outs) = dungeon_scene_support.steps(leaving, [timer(1)])
  assert !dungeon_scene_support.orders_move_out(leaving, outs)
    && dungeon_scene_support.leaves(outs) == 0
  assert dungeon_scene_support.ended(late).1
    == [dungeon_scene_support.return_place()]

  // The countdown's end, then Exit Instance: the unit's two moves, the first one taken.
  let #(timed, outs) = dungeon_scene_support.steps(scene, [timer(1)])
  assert dungeon_scene_support.orders_move_out(scene, outs)
  let #(leaving, outs) =
    dungeon_scene_support.steps(timed, [
      dungeon_scene_support.map_change(
        timed,
        dungeon_scene_support.return_place(),
      ),
    ])
  assert dungeon_scene_support.leaves(outs) == 1
  let #(second, outs) =
    dungeon_scene_support.steps(leaving, [
      dungeon_scene_support.map_change(
        leaving,
        dungeon_scene_support.start_place(),
      ),
    ])
  assert dungeon_scene_support.leaves(outs) == 0
    as "a player leaving its map starts no second move"
  assert dungeon_scene_support.ended(second).1
    == [dungeon_scene_support.return_place()]

  // Sync to Group, then the countdown's end.
  let synced = dungeon_scene_support.in_group(scene, 3, other())
  let #(leaving, outs) =
    dungeon_scene_support.steps(synced, [
      says(sync(3), dungeon_scene_support.facts(dead: False)),
    ])
  assert dungeon_scene_support.leaves(outs) == 1
  let #(late, outs) = dungeon_scene_support.steps(leaving, [timer(1)])
  assert !dungeon_scene_support.orders_move_out(leaving, outs)
    && dungeon_scene_support.leaves(outs) == 0
  assert dungeon_scene_support.ended(late).1
    == [dungeon_scene_support.start_place()]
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
  let #(_, outs) =
    dungeon_scene_support.steps(scene, [
      dungeon_scene_support.map_change(
        scene,
        dungeon_scene_support.return_place(),
      ),
    ])
  let #(window, world) = order(outs)
  assert window >= 0 && window < world as "the window closes first"
  assert list.contains(
    outs,
    character_rule.Grouped(group.CancelsRemoval(number: 1)),
  )
    as "and its timer ends"

  // A move that stays in the dungeon, the Holocrypt's, keeps the countdown.
  let #(_, outs) =
    dungeon_scene_support.steps(scene, [
      dungeon_scene_support.map_change(
        scene,
        dungeon_scene_support.start_place(),
      ),
    ])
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
    return_location_id: None,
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

/// The character tells the unit every answer it gets: it takes no message while its ask is out,
/// so its unit, its group and a leave cannot change between the question and the answer. Only
/// the unit can find that the visit it asked about is over.
pub fn an_old_answer_opens_no_dialog_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      MapId(world_id: 22, instance: 0),
    )
  let #(asking, outs) =
    dungeon_scene_support.steps(scene, [entrance_asked(scene)])
  assert copy_asks(outs)
    == [
      #(
        dungeon_scene_support.own_copy(scene),
        map_message.InUse(saved_at_unix_ms: None),
      ),
    ]
  let answer = mapped(map_message.CopyUse(in_use: True))
  let #(_, outs) = dungeon_scene_support.steps(asking, [answer])
  assert told_unit(outs)
    == [
      unit_message.EntranceAnswered(
        from: scene.state.address,
        visit: 4,
        in_use: True,
      ),
    ]
    as "the unit is told of the visit it asked about"

  // The unit's half: it shows the dialog only for the visit that is still going on.
  let #(start, inside, first) = portal_support.walked_in()
  let at = fn(unit: unit_state.State, metres: Float) {
    portal_support.walked(unit:, to: portal_support.along_x(start, metres))
  }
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
      #(
        "leaving",
        unit_state.State(
          ..inside,
          departing: Some(dungeon_scene_support.start_place()),
        ),
      ),
    ],
    fn(row) {
      let #(why, unit) = row
      assert #(why, shows(unit)) == #(why, Error(Nil))
    },
  )
}

pub fn only_an_empty_copy_is_reset_and_only_by_its_owner_or_leader_test() -> Nil {
  use <- owned_test.run(60_000)
  let alone =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      MapId(world_id: 22, instance: 0),
    )
  let me = alone.me
  let leader = dungeon_scene_support.in_group(alone, 3, me)
  let member = dungeon_scene_support.in_group(alone, 3, other())
  let promoted = fn(scene: Scene, to: Identity) {
    dungeon_scene_support.steps(scene, [
      dungeon_scene_support.delivery(
        scene,
        groups_rule.Promoted(group: GroupId(3), leader: to),
      ),
    ]).0
  }
  list.each(
    [
      #("alone", alone, dungeon_scene_support.own_copy(alone)),
      #("the leader", leader, dungeon_scene_support.group_copy(3)),
      #(
        "made leader since",
        promoted(member, me),
        dungeon_scene_support.group_copy(3),
      ),
    ],
    fn(row) {
      let #(why, scene, copy) = row
      let #(_, outs) = dungeon_scene_support.steps(scene, [reset_asked(scene)])
      assert #(why, copy_asks(outs))
        == #(why, [
          #(copy, map_message.ResetCopy(unless_made_since_unix_ms: None)),
        ])
    },
  )
  list.each(
    [#("a member", member), #("no longer leader", promoted(leader, other()))],
    fn(row) {
      let #(why, scene) = row
      let #(_, outs) = dungeon_scene_support.steps(scene, [reset_asked(scene)])
      assert #(why, copy_asks(outs), told_unit(outs))
        == #(why, [], [reset_told(scene, False)])
    },
  )
  // What the map's answer, or none, tells the unit.
  let #(asking, _) = dungeon_scene_support.steps(alone, [reset_asked(alone)])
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
      let #(_, outs) = dungeon_scene_support.steps(asking, [answer])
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
  let alone =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      MapId(world_id: 22, instance: 0),
    )
  let command =
    says(
      instance_asked.SavedInstancesResetRequest(
        message: SavedInstancesResetRequest,
      ),
      dungeon_scene_support.facts(dead: False),
    )
  let #(asking, outs) = dungeon_scene_support.steps(alone, [command])
  assert copy_asks(outs)
    == [
      #(
        dungeon_scene_support.own_copy(alone),
        map_message.ResetCopy(unless_made_since_unix_ms: None),
      ),
    ]
    as "the first built dungeon"
  list.each([True, False], fn(reset) {
    // Each built dungeon is asked when the one before has answered; the line follows the last.
    let answer = mapped(map_message.CopyReset(reset:))
    let asked = fn(world_id) {
      [
        #(
          MapId(
            world_id:,
            instance: dungeon_scene_support.own_copy(alone).instance,
          ),
          map_message.ResetCopy(unless_made_since_unix_ms: None),
        ),
      ]
    }
    let #(second, outs) = dungeon_scene_support.steps(asking, [answer])
    assert copy_asks(outs) == asked(382)
    assert lines(outs) == 0
    let #(third, outs) = dungeon_scene_support.steps(second, [answer])
    assert copy_asks(outs) == asked(1271)
    assert lines(outs) == 0
    let #(fourth, outs) = dungeon_scene_support.steps(third, [answer])
    assert copy_asks(outs) == asked(1263)
    assert lines(outs) == 0
    let #(fifth, outs) = dungeon_scene_support.steps(fourth, [answer])
    assert copy_asks(outs) == asked(1232)
      as "the built expedition, which keeps a copy too"
    assert lines(outs) == 0
    let #(sixth, outs) = dungeon_scene_support.steps(fifth, [answer])
    assert copy_asks(outs) == asked(3180)
      as "the second built expedition, asked last"
    assert lines(outs) == 0
    let #(_, outs) = dungeon_scene_support.steps(sixth, [answer])
    assert list.map(driver.settled_frames(outs), fn(frame) { frame.message_id })
      == [chat_line.message_id]
      as "one system line, and neither 0x154 nor 0x155"
    assert told_unit(outs) == []
  })
  let member = dungeon_scene_support.in_group(alone, 3, other())
  let #(_, outs) = dungeon_scene_support.steps(member, [command])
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

pub fn sync_to_group_moves_the_player_to_the_groups_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      dungeon_scene_support.own_copy(dungeon_scene_support.new_scene()),
    )
  let scene = dungeon_scene_support.in_group(scene, 3, other())
  let #(leaving, outs) =
    dungeon_scene_support.steps(scene, [
      says(sync(3), dungeon_scene_support.facts(dead: False)),
    ])
  assert dungeon_scene_support.leaves(outs) == 1 && results(outs) == []
  assert copy_asks(outs) == []
    as "a copy that is not running is started by the join, asked nothing first"
  let #(left, places) = dungeon_scene_support.ended(leaving)
  assert places == [dungeon_scene_support.start_place()]
    as "the start of the dungeon"
  assert world_entry_support.rejoin_maps(
      character: left.state,
      entered: left.player.unit,
      landing: dungeon_scene_support.start_place(),
    )
    == [dungeon_scene_support.group_copy(3)]
    as "of the group's copy"

  let refused = fn(scene: Scene, group_id: Int) {
    let #(_, outs) =
      dungeon_scene_support.steps(scene, [
        says(sync(group_id), dungeon_scene_support.facts(dead: False)),
      ])
    assert dungeon_scene_support.leaves(outs) == 0
    list.map(results(outs), fn(row) { row.result })
  }
  let there =
    dungeon_scene_support.arrives(scene, dungeon_scene_support.group_copy(3))
  assert refused(there, 3) == [AlreadyInGroupInstance]
  assert refused(scene, 9) == [NotInGroup]

  let #(_, outs) =
    dungeon_scene_support.steps(scene, [
      says(sync(3), dungeon_scene_support.facts(dead: True)),
    ])
  assert dungeon_scene_support.leaves(outs) == 0 && driver.logs(outs) != []
    as "a dead player is refused and logged"
}

pub fn a_request_for_saved_raids_lists_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene =
    dungeon_scene_support.arrives(
      dungeon_scene_support.new_scene(),
      MapId(world_id: 22, instance: 0),
    )
  let #(_, outs) =
    dungeon_scene_support.steps(scene, [
      says(
        instance_asked.SavedInstancesRequest(message: SavedInstancesRequest),
        dungeon_scene_support.facts(dead: False),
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
