//// How a recall from the Stuck window ends at the character (`character_rule`, the unit's
//// `Recall`): the held bind point, the dead rule and the move. Expected values come from
//// these places.
//// - `opcode.0x831` and the client's Stuck window (`Stuck.lua:66`): the bind recall's button
////   is for a player who holds a bind point; the client names none in the window when the
////   held id is 0 and the press is one the client would not have sent, so the server starts
////   no move and logs the press once.
//// - Action 1 moves the player to the bind place of the held BindPoint (`Rules.bind_places`,
////   the spawn row of the terminal moved three units in front and 1.5 up, a marked server
////   guess) as any move to another place goes: the map is asked to take the player out and
////   the next stay enters at the place with the health the player had.
//// - The dead rule is a marked server guess: Spell4Conditions 19 (mask 224) has no dead bit,
////   so the client's tables give no rule for the dead. A dead player is refused the bind
////   and house recalls (1 and 2) and allowed the death recall (3), whose name is the
////   client's own (`0x14053bfc0`). Actions 2 and 3 move nobody yet: the house and death
////   effects (Spell4Effects types 22 and 130) are not built, and the character logs that.
//// - A move taken while the character is paused is handed back whole to the unit
////   (`DepartureHeld`), as any move is.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{JoinAt, LeavingMap}
import genesis_prime/character/character_rule.{type Out, AskMap, Log, ToUnit}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import tools/owned_test

/// BindPoint 6, a row of the fixture's tables.
const the_point = 6

/// The health the player has when it presses.
const health_now = 777

/// The place the held bind point stands for in these tests: a place of exactly representable
/// numbers, in another world than the medic's start.
fn the_bind_place() -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 1387,
      world_zone_id: 1532,
      x: 4096.0,
      y: 64.5,
      z: -512.0,
      facing: start_place.Facing(yaw: 1.5, pitch: 0.0, roll: 0.0),
    )
    as "world 1387 is a world"
  place
}

/// A medic at the world's start, holding this bind point, with the bind place of BindPoint 6
/// in the rules.
fn holding(bind_point_id bind_point_id: Int) -> #(State, character_rule.Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    character.State(..player.character, bind_point_id:),
    character_rule.Rules(
      ..rules,
      bind_places: dict.from_list([#(the_point, the_bind_place())]),
    ),
  )
}

fn recalled(
  state state: State,
  rules rules: character_rule.Rules,
  action action: RecallAction,
  alive alive: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Recall(
      from: state.unit,
      action:,
      health: health_now,
      alive:,
    ),
  )
}

/// The outs that ask the map to take the player out, or hand a move back to the unit.
fn moves(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      AskMap(..) | ToUnit(unit_message.DepartureHeld(..)) -> True
      _ -> False
    }
  })
}

fn warnings(outs outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      Log(level: LogWarning, text:) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

pub fn a_bind_recall_without_a_bind_point_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: 0)
  let #(after, outs) = recalled(state:, rules:, action: RecallBind, alive: True)
  assert after == state
    as "Stuck.lua:66: with no bind point held the recall starts nothing and changes nothing"
  assert moves(outs:) == []
    as "no map ask and no move for the unit: the player stays where it is"
  assert driver.written_ids(outs) == [] as "the client is told nothing"
  let assert [line] = warnings(outs:)
    as "a press the client would not have sent is logged once, as a warning"
  assert string.contains(line, "bind point")
    as "and the line says it is the missing bind point"
  // The same press with a bind point held is the one that moves.
  let #(held, rules) = holding(bind_point_id: the_point)
  let #(_, outs) =
    recalled(state: held, rules:, action: RecallBind, alive: True)
  assert moves(outs:) != []
    as "with a bind point held the same press moves the player"
}

pub fn the_recall_move_names_its_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: the_point)
  // A living player holding a bind point: the map is asked to take it out and the next
  // stay enters at the bind place with the health the player had.
  let #(after, outs) = recalled(state:, rules:, action: RecallBind, alive: True)
  assert moves(outs:)
    == [
      AskMap(
        message: map_message.Leave(unit: state.unit),
        kind: LeavingMap(then: JoinAt(
          place: the_bind_place(),
          health: Some(health_now),
          told: None,
        )),
      ),
    ]
    as "action 1 asks the map to take the player out, to join at the bind place with its health"
  assert after.asking
    == Some(
      LeavingMap(then: JoinAt(
        place: the_bind_place(),
        health: Some(health_now),
        told: None,
      )),
    )
    as "the character waits for the map's answer to the leave"
  // Paused: the move is handed back whole to the unit, which sends it again.
  let paused = character.State(..state, paused: True)
  let #(_, held) =
    recalled(state: paused, rules:, action: RecallBind, alive: True)
  assert held
    == [
      ToUnit(unit_message.DepartureHeld(
        from: state.address,
        move: character_message.Move(
          place: the_bind_place(),
          health: Some(health_now),
          told: None,
          kind: character_message.Ordered,
        ),
      )),
    ]
    as "a paused character hands the move back as an ordered one: the unit sends it again as it was"
  // The dead rule: refused for the bind and house recalls, allowed for the death recall.
  list.each([RecallBind, RecallHouse], fn(action) {
    let #(after, outs) = recalled(state:, rules:, action:, alive: False)
    assert after == state
      as "a dead player is refused the bind and house recalls: nothing changes"
    assert moves(outs:) == [] as "and no move starts"
    let assert [line] = warnings(outs:)
      as "the refusal is logged once, as a warning"
    assert string.contains(line, "dead")
      as "and the line says the player is dead"
  })
  let #(_, outs) = recalled(state:, rules:, action: RecallDeath, alive: False)
  assert moves(outs:) == [] as "the death recall moves nobody yet"
  let assert [line] = warnings(outs:)
    as "and says so once: its effect is not built"
  assert string.contains(line, "not built") && !string.contains(line, "dead")
    as "a dead player is not refused the death recall: it is only not built"
  // The house recall of a living player is not built either: it moves nobody.
  let #(after, outs) =
    recalled(state:, rules:, action: RecallHouse, alive: True)
  assert after == state && moves(outs:) == []
    as "the house recall of a living player moves nobody yet"
  assert list.any(warnings(outs:), string.contains(_, "not built"))
    as "and is logged as not built"
  // An action the client never sends is the cast rule's refusal, so it never gets here:
  // the character takes it as a recall of no known kind and moves nobody.
  let #(after, outs) = recalled(state:, rules:, action: Other(5), alive: True)
  assert after == state && moves(outs:) == []
    as "an action outside 1 to 3 moves nobody"
}
