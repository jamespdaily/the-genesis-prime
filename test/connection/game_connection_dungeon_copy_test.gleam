//// A login into a dungeon and the countdown to a removal, by the game connection's rule with
//// the player's unit beside it. Expected values come from these places.
//// - `World 1336`: the Ruins of Kel Voreth. `WorldLocation2 40297`: its start.
////   `WorldLocation2 24997`: its return place, in World 22.
//// - `opcode.0x689`: the removal window. `GameFormula 1123`: 30,000 ms.
//// - `opcode.0x1b3`: the Holocrypt goes to the dungeon's start.
//// - The issue's decisions: a login enters the copy it was saved in while the copy is in use,
////   and stands at the return place at any other end; a countdown keeps its moment through a
////   new map of the same copy, and ends with a camp.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/pending_removal_start
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{CopyUse, InUse, Join, Leave, Left} as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/groups/groups_rule.{GroupId}
import genesis_prime/platform/socket/exchange.{AskGame, FromGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, type Outcome, type TimerId, Answer, EndedBeforeAnswer,
  NoAnswerInTime, NotRunning, OwnEffect, OwnEvent, StartTimer, StoppedWaiting,
  TimerFired, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{
  type Answer, type Request, AskMap, AskMapRun, AskRunning, FromMap,
  SentByGroups, SentToCharacter,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/groups_rule_support as groups
import support/place_support
import support/quest_plan_support
import support/unit_driver
import tools/owned_test

/// A place far inside the dungeon.
fn deep_inside() -> Place {
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x: 116.5,
    y: -873.8,
    z: 64.9,
  )
}

fn return_place() -> Place {
  quest_plan_support.place_of(location_id: 24_997)
}

/// The copy of the group 3.
const group_copy = MapId(world_id: 1336, instance: -3)

const outside = MapId(world_id: 22, instance: 0)

type State =
  #(game_connection.State, ConnectionStep(Request))

/// A login of the tests' character saved inside the dungeon in the copy `copy`.
fn login(
  copy: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.joining_in_copy(
    in_character_select: support.in_select(),
    character: store.Character(
      ..support.world_character(),
      place: Some(deep_inside()),
    ),
    copy:,
  )
}

/// The map and the place of the join the step asks.
fn join_asked(taken: ConnectionStep(Request)) -> #(MapId, Place) {
  case support.ask_request(taken) {
    AskGame(AskMap(map:, message: Join(place:, ..))) -> #(map, place)
    AskGame(AskMapRun(map:, message: Join(place:, ..), ..)) -> #(map, place)
    _ -> panic as "the step asks a map to take the player"
  }
}

fn answered(
  step_before: #(game_connection.State, ConnectionStep(Request)),
  outcome: Outcome(Answer),
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.answer(state: step_before.0, taken: step_before.1, outcome:)
}

fn from_map(answer: map_message.Outgoing) -> Outcome(Answer) {
  Answer(FromGame(FromMap(answer)))
}

pub fn a_login_enters_the_saved_copy_in_use_or_stands_outside_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#("a group's copy", -3), #("the player's own", 42)], fn(row) {
    let #(why, instance) = row
    let copy = MapId(world_id: 1336, instance:)
    let asking = login(Some(instance))
    let assert AskGame(AskRunning(map:, message: InUse)) =
      support.ask_request(asking.1)
      as "the saved copy is asked about before a map is chosen"
    assert #(why, map) == #(why, copy)
    let entering = answered(asking, from_map(CopyUse(in_use: True)))
    assert join_asked(entering.1) == #(copy, deep_inside()) as why
  })
  list.each(
    [
      #("the copy is not running", NotRunning),
      #("its reset is due", from_map(CopyUse(in_use: False))),
      #("no answer in time", NoAnswerInTime),
      #("its map ended", EndedBeforeAnswer),
    ],
    fn(row) {
      let #(why, outcome) = row
      let asking = login(Some(-3))
      let entering = answered(asking, outcome)
      assert #(why, join_asked(entering.1))
        == #(why, #(outside, return_place()))
      // An answer that comes after is dropped.
      let #(_, late) =
        support.answer(
          state: entering.0,
          taken: asking.1,
          outcome: from_map(CopyUse(in_use: True)),
        )
      assert rule_support.asked(late) == None as why
      assert support.written(taken: late) == [] as why
    },
  )
  assert join_asked(login(None).1) == #(outside, return_place())
    as "a place in the dungeon with no saved copy"
  let asking = login(Some(-3))
  let assert AskGame(AskRunning(..)) = support.ask_request(asking.1)
  let #(_, stopped) = answered(asking, StoppedWaiting)
  assert support.disconnect(stopped, support.keyed()) == LostUserServer
    as "the server stopping: nothing is entered"
}

/// The tests' player inside the copy of the group 3, which it is in.
fn inside() -> game_connection.State {
  let asking = login(Some(-3))
  let entering = answered(asking, from_map(CopyUse(in_use: True)))
  let #(state, _) =
    departures_support.joined_in_map(
      state: entering.0,
      joining: entering.1,
      map: group_copy,
    )
  state
}

fn delivered(
  state: game_connection.State,
  delivery: groups_rule.Delivery,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.feed(
    state:,
    event: OwnEvent(
      Woken(
        SentByGroups(groups_rule.Addressed(
          to: support.groups_identity(),
          delivery:,
        )),
      ),
    ),
  )
}

/// The player that has left the group of the copy it is in: the state, and the timer of the
/// countdown.
fn counted_out() -> #(game_connection.State, TimerId) {
  let #(state, _) =
    delivered(
      inside(),
      groups_rule.Joined(
        roster: groups_rule.Roster(
          group: GroupId(3),
          leader: support.groups_identity(),
          max_size: 5,
          members: [groups.leader(1), groups.member(2)],
        ),
      ),
    )
  let #(state, left) =
    delivered(
      state,
      groups_rule.Left(group: GroupId(3), reason: group_remove_reason.Left),
    )
  assert list.contains(
    support.written_ids(left),
    pending_removal_start.message_id,
  )
    as "the removal window"
  let assert [timer] =
    list.filter_map(rule_support.effects_of(left), fn(effect) {
      case effect {
        OwnEffect(StartTimer(timer:, after_ms: 30_000)) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
    as "and its 30 seconds"
  #(state, timer)
}

fn fired(
  state: game_connection.State,
  timer: TimerId,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.feed(state:, event: OwnEvent(TimerFired(timer)))
}

/// The unit of the player sends its character `message`.
fn unit_says(
  state: game_connection.State,
  message: fn(unit_address.UnitAddress) -> character_message.Message,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(unit) = unit_driver.unit_of(state:) as "a unit stands"
  support.feed(
    state:,
    event: OwnEvent(
      Woken(SentToCharacter(
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        from: unit.address,
        message: message(unit.address),
      )),
    ),
  )
}

/// Whether the step asks the map to take the player out.
fn leaves(taken: ConnectionStep(Request)) -> Bool {
  case rule_support.asked(taken) {
    None -> False
    Some(_) ->
      case support.ask_request(taken) {
        AskGame(AskMapRun(message: Leave(..), ..)) -> True
        _ -> False
      }
  }
}

fn start_move() -> fn(unit_address.UnitAddress) -> character_message.Message {
  fn(from) {
    character_message.MapChange(
      from:,
      move: character_message.Move(
        place: deep_inside(),
        health: Some(100),
        told: None,
        kind: character_message.Ordered,
      ),
    )
  }
}

/// The map lost under the unit: it sends its last report, which the character saves before it
/// joins the map again.
fn map_lost(state: game_connection.State) -> State {
  let asking =
    unit_says(state, fn(from) {
      character_message.MapLost(
        from:,
        carried: unit_carried.Carried(
          move_seq: 0,
          report_seq: 1000,
          unrelayed_logged: set.new(),
          sprint_setting: sprint_rule.sprint_setting,
          charges: ability_charges.new(),
          moving: False,
        ),
        report: unit_report.Report(
          revision: 1000,
          place: deep_inside(),
          health: Some(100),
        ),
      )
    })
  answered(asking, support.place_saved())
}

/// The join asked, taken by a map of the copy: no second window, and the countdown's timer
/// runs on.
fn joined_again(
  joining: State,
  timer: TimerId,
  why: String,
) -> game_connection.State {
  assert #(why, join_asked(joining.1).0) == #(why, group_copy)
  let #(state, joined) =
    departures_support.joined_in_map(
      state: joining.0,
      joining: joining.1,
      map: group_copy,
    )
  assert !list.contains(
    support.written_ids(joined),
    pending_removal_start.message_id,
  )
    as why
  assert !list.contains(rule_support.timers_cancelled(joined), timer) as why
  state
}

pub fn a_countdown_keeps_its_moment_through_a_new_map_and_ends_with_a_camp_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Holocrypt, a move to another place of the dungeon.
  let #(state, timer) = counted_out()
  let asking = unit_says(state, start_move())
  assert leaves(asking.1)
  let state = joined_again(answered(asking, from_map(Left)), timer, "Holocrypt")
  assert leaves(fired(state, timer).1) as "the same countdown ends it"

  // A lost map.
  let #(state, timer) = counted_out()
  let state = joined_again(map_lost(state), timer, "a lost map")
  assert leaves(fired(state, timer).1)

  // The moment passes between the two maps: the player goes as it arrives.
  let #(state, _) = counted_out()
  let asking = unit_says(state, start_move())
  let joining = answered(asking, from_map(Left))
  let #(_, answer) =
    support.mapped(
      map_state: support.map_of_world_with_four_players(map: group_copy, run: 6),
      taken: joining.1,
    )
  let assert Some(ask) = rule_support.asked(joining.1)
  let #(_, arrived) =
    support.step(
      state: joining.0,
      input: rule_support.input_at_ms(
        ms: rule_support.now_ms + 30_000,
        event: OwnEvent(step.Answered(ask: ask.ask, outcome: from_map(answer))),
      ),
    )
  assert leaves(arrived) as "due between two maps"

  // A camp.
  let #(state, timer) = counted_out()
  let #(state, steps) = support.camp_steps(state:)
  assert list.any(steps, fn(taken) {
    list.contains(rule_support.timers_cancelled(taken), timer)
  })
    as "the camp ends the countdown"
  let #(_, late) = fired(state, timer)
  assert rule_support.asked(late) == None && support.written(taken: late) == []

  // The timer fired while the camp's save was out.
  let #(state, timer) = counted_out()
  let #(state, _) =
    support.read(state:, bytes: support.camp_request_message(True))
  let #(state, saving) =
    support.read(state:, bytes: support.camp_finished_message())
  let #(_, late) = fired(state, timer)
  assert support.written(taken: late) == [] && !rule_support.stops(late)
  // The camp goes on as it would have.
  let #(_, saved) =
    support.answer(state:, taken: saving, outcome: support.place_saved())
  assert leaves(saved)
}
