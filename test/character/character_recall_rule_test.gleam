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
////   client's own (`0x14053bfc0`). Action 3 moves nobody: the death effect (Spell4Effects
////   type 130) is not built, and the character logs that.
//// - Action 2 moves the owner to the entry place of the Skyplot, WorldLocation2 17419 (the
////   worldLocation2Id of HousingPropertyInfo 35), as the bind's move does: the map is asked to
////   take the player out and the next stay enters at the place with the health the player had,
////   in the owner's own instance. The client offers the House button to an owner only
////   (`Stuck.lua:71`), so a press with no residence is bytes the client would not have sent: it
////   moves nobody and is logged as a warning. A press from the owner's own instance moves
////   nobody and is logged as information (a marked server guess).
//// - A move taken while the character is paused is handed back whole to the unit
////   (`DepartureHeld`), as any move is.

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{JoinAt, LeavingMap}
import genesis_prime/character/character_rule.{type Out, AskMap, ToUnit}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/housing_result.{type HousingResult}
import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/step/step.{LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import map/map_support
import support/character_rule_driver_support as driver
import support/place_support
import tools/owned_test

/// BindPoint 6, a row of the fixture's tables.
const the_point = 6

/// The health the player has when it presses.
const health_now = 777

/// The place the held bind point stands for in these tests: a place of exactly representable
/// numbers, in another world than the medic's start.
fn the_bind_place() -> Place {
  place_support.at(
    world_id: 1387,
    world_zone_id: 1532,
    x: 4096.0,
    y: 64.5,
    z: -512.0,
  )
}

/// Where the medic's unit stands: the world's start, outside the Skyplot.
fn the_start_place() -> Place {
  let #(player, _) = driver.a_medic_at(level: 3)
  movement.place(state: player.unit.movement)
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

/// The map the medic's unit is in at the world's start: the open world's, the map the unit tells
/// the character it is in.
fn the_start_map() -> MapId {
  let #(player, _) = driver.a_medic_at(level: 3)
  player.unit.map
}

/// A medic at the world's start holding the residence `residence_id` (on HousingPropertyInfo 35),
/// and the map its unit is in.
fn owning(
  residence_id residence_id: Int,
) -> #(State, character_rule.Rules, MapId) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    character.State(
      ..player.character,
      residence: Some(store.HeldResidence(
        residence_id:,
        housing_property_info_id: 35,
      )),
    ),
    rules,
    player.unit.map,
  )
}

fn recalled(
  state state: State,
  rules rules: character_rule.Rules,
  map map: MapId,
  action action: RecallAction,
  alive alive: Bool,
) -> #(State, List(Out)) {
  asked_for(
    state:,
    rules:,
    map:,
    action:,
    source: character_message.Pressed,
    alive:,
  )
}

/// As `recalled`, the recall asked for by `source`.
fn asked_for(
  state state: State,
  rules rules: character_rule.Rules,
  map map: MapId,
  action action: RecallAction,
  source source: character_message.RecallSource,
  alive alive: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Recall(
      from: state.unit,
      action:,
      source:,
      health: health_now,
      alive:,
      map:,
      place: the_start_place(),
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

pub fn a_bind_recall_without_a_bind_point_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: 0)
  let #(after, outs) =
    recalled(
      state:,
      rules:,
      map: the_start_map(),
      action: RecallBind,
      alive: True,
    )
  assert after == state
    as "Stuck.lua:66: with no bind point held the recall starts nothing and changes nothing"
  assert moves(outs:) == []
    as "no map ask and no move for the unit: the player stays where it is"
  assert driver.written_ids(outs) == [] as "the client is told nothing"
  let assert [line] = driver.warnings(outs:)
    as "a press the client would not have sent is logged once, as a warning"
  assert string.contains(line, "bind point")
    as "and the line says it is the missing bind point"
  // The same press with a bind point held is the one that moves.
  let #(held, rules) = holding(bind_point_id: the_point)
  let #(_, outs) =
    recalled(
      state: held,
      rules:,
      map: the_start_map(),
      action: RecallBind,
      alive: True,
    )
  assert moves(outs:) != []
    as "with a bind point held the same press moves the player"
}

pub fn the_recall_move_names_its_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: the_point)
  // A living player holding a bind point: the map is asked to take it out and the next
  // stay enters at the bind place with the health the player had.
  let #(after, outs) =
    recalled(
      state:,
      rules:,
      map: the_start_map(),
      action: RecallBind,
      alive: True,
    )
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
    recalled(
      state: paused,
      rules:,
      map: the_start_map(),
      action: RecallBind,
      alive: True,
    )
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
  // The dead rule: refused for the bind recall, allowed for the death recall (the house
  // recall's dead refusal is `a_house_go_that_moves_nobody_says_why_by_its_cause_test`).
  let #(after, outs) =
    recalled(
      state:,
      rules:,
      map: the_start_map(),
      action: RecallBind,
      alive: False,
    )
  assert after == state
    as "a dead player is refused the bind recall: nothing changes"
  assert moves(outs:) == [] as "and no move starts"
  let assert [line] = driver.warnings(outs:)
    as "the refusal is logged once, as a warning"
  assert string.contains(line, "dead") as "and the line says the player is dead"
  let #(_, outs) =
    recalled(
      state:,
      rules:,
      map: the_start_map(),
      action: RecallDeath,
      alive: False,
    )
  assert moves(outs:) == [] as "the death recall moves nobody yet"
  let assert [line] = driver.warnings(outs:)
    as "and says so once: its effect is not built"
  assert string.contains(line, "not built") && !string.contains(line, "dead")
    as "a dead player is not refused the death recall: it is only not built"
  // An action the client never sends is the cast rule's refusal, so it never gets here:
  // the character takes it as a recall of no known kind and moves nobody.
  let #(after, outs) =
    recalled(
      state:,
      rules:,
      map: the_start_map(),
      action: Other(5),
      alive: True,
    )
  assert after == state && moves(outs:) == []
    as "an action outside 1 to 3 moves nobody"
}

pub fn a_house_go_of_a_living_owner_outside_their_instance_leaves_the_map_then_joins_the_entry_place_with_the_held_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, map) = owning(residence_id: 7)
  assert map != MapId(world_id: 1229, instance: 7)
    as "the owner is in the open world, outside their own instance of the Skyplot"
  let join =
    JoinAt(
      place: world_entry_support.skyplot_place(),
      health: Some(health_now),
      told: None,
    )
  // As the bind's move: the map is asked to take the player out and the next stay enters at the
  // Skyplot's entry place (WorldLocation2 17419) with the health the player had.
  let #(after, outs) =
    recalled(state:, rules:, map:, action: RecallHouse, alive: True)
  assert moves(outs:)
    == [
      AskMap(
        message: map_message.Leave(unit: state.unit),
        kind: LeavingMap(then: join),
      ),
    ]
    as "action 2 asks the map to take the owner out, to join at the entry place with its health"
  assert after.asking == Some(LeavingMap(then: join))
    as "the character waits for the map's answer to the leave"
  assert driver.logs(outs:) == []
    as "a living owner's house recall is no refusal: nothing is logged"
  // Paused: the move is handed back whole to the unit as an ordered one, as the bind's.
  let paused = character.State(..state, paused: True)
  let #(_, held) =
    recalled(state: paused, rules:, map:, action: RecallHouse, alive: True)
  assert held
    == [
      ToUnit(unit_message.DepartureHeld(
        from: state.address,
        move: character_message.Move(
          place: world_entry_support.skyplot_place(),
          health: Some(health_now),
          told: None,
          kind: character_message.Ordered,
        ),
      )),
    ]
    as "a paused owner hands the move back as an ordered one to the entry place"
}

pub fn a_house_go_that_moves_nobody_says_why_by_its_cause_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, rules, open_map) = owning(residence_id: 7)
  let own_instance = MapId(world_id: 1229, instance: 7)
  // Each row: the player, the map its unit is in, whether it lives, the level of the one line
  // and the words of its cause.
  let rows = [
    // Spell4Conditions 19 has no dead bit: the cast starts and the go refuses the dead, before
    // it reads the map.
    #("a dead owner", owner, own_instance, False, LogWarning, "dead"),
    // A marked server guess: a press on the owner's own instance moves nobody.
    #(
      "an owner in its own instance",
      owner,
      own_instance,
      True,
      LogInfo,
      "own instance",
    ),
    // Stuck.lua:71 shows the button to an owner only: a press with no residence is bytes the
    // client would not have sent.
    #(
      "a player holding no residence",
      character.State(..owner, residence: None),
      open_map,
      True,
      LogWarning,
      "no residence",
    ),
  ]
  list.each(rows, fn(row) {
    let #(who, state, map, alive, level, cause) = row
    let #(after, outs) =
      recalled(state:, rules:, map:, action: RecallHouse, alive:)
    assert after == state as { who <> ": nothing changes" }
    assert moves(outs:) == [] as { who <> ": no ask and no move for the unit" }
    assert driver.written_ids(outs) == []
      as { who <> ": the client is told nothing" }
    let assert [#(logged_level, line)] = driver.logs(outs:)
      as { who <> ": one line is logged" }
    assert logged_level == level
      as { who <> ": the line is logged at the level of its cause" }
    assert string.contains(line, cause)
      as { who <> ": the line names its cause, " <> cause }
  })
}

/// The bodies of the housing results (0x0536) the outs write to the link.
fn housing_results(outs outs: List(Out)) -> List(HousingResult) {
  bot_frames.decoded(
    driver.link_frames(outs:),
    housing_result.message_id,
    housing_result.decode,
  )
}

pub fn a_hologram_use_with_no_home_is_refused_with_the_housing_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, rules, map) = owning(residence_id: 7)
  let homeless = character.State(..owner, residence: None)
  let #(after, outs) =
    asked_for(
      state: homeless,
      rules:,
      map:,
      action: RecallHouse,
      source: character_message.Hologram,
      alive: True,
    )
  assert after == homeless as "nothing changes"
  assert moves(outs:) == [] as "and nobody moves"
  let assert [result] = housing_results(outs:)
    as "opcode.0x536: the client is told once why the hologram did nothing"
  assert result.result == 5
    as "HousingLib.HousingResult.no_home: 5, HousingResult_Neighbor_PlayerNotAHomeowner"
  assert result.name == ""
    as "with an empty name the client prints 'You are not a homeowner.' (HousingAlerts.lua:43)"
  assert driver.written_ids(outs) == [housing_result.message_id]
    as "and nothing else is written"
}

pub fn a_hologram_use_by_a_dead_player_or_from_a_replaced_unit_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(owner, rules, map) = owning(residence_id: 7)
  let homeless = character.State(..owner, residence: None)
  // A marked server guess, as for the Stuck window's House button: the dead are refused.
  list.each([owner, homeless], fn(state) {
    let #(after, outs) =
      asked_for(
        state:,
        rules:,
        map:,
        action: RecallHouse,
        source: character_message.Hologram,
        alive: False,
      )
    assert after == state as "a dead player's use changes nothing"
    assert moves(outs:) == [] as "and moves nobody"
  })
  // A use the character's replaced unit sent is dropped whole, as its recall is.
  let replaced = map_support.address(number: 99)
  assert replaced != owner.unit
  list.each([owner, homeless], fn(state) {
    let #(after, outs) =
      character_rule.step(
        state:,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Recall(
          from: replaced,
          action: RecallHouse,
          source: character_message.Hologram,
          health: health_now,
          alive: True,
          map:,
          place: the_start_place(),
        ),
      )
    assert after == state as "a replaced unit's use changes nothing"
    assert moves(outs:) == [] as "moves nobody"
    assert driver.written_ids(outs) == [] as "and the client is told nothing"
  })
  // The same use from the current unit of a living player is answered: a home takes the
  // player there, no home is told so.
  let use_of = fn(state) {
    asked_for(
      state:,
      rules:,
      map:,
      action: RecallHouse,
      source: character_message.Hologram,
      alive: True,
    )
  }
  let #(_, outs) = use_of(owner)
  assert moves(outs:) != [] as "a living owner goes to the plot"
  let #(_, outs) = use_of(homeless)
  assert driver.written_ids(outs) == [housing_result.message_id]
    as "a living player with no home is told so"
}

pub fn a_bind_recall_inside_a_residence_leaves_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(held, rules) = holding(bind_point_id: the_point)
  let #(owner, _, _) = owning(residence_id: 7)
  let state = character.State(..held, residence: owner.residence)
  // The owner stands in their own instance of the Skyplot (World 1229).
  let own_instance = MapId(world_id: 1229, instance: 7)
  let #(after, outs) =
    recalled(state:, rules:, map: own_instance, action: RecallBind, alive: True)
  let join =
    JoinAt(place: the_bind_place(), health: Some(health_now), told: None)
  assert moves(outs:)
    == [
      AskMap(
        message: map_message.Leave(unit: state.unit),
        kind: LeavingMap(then: join),
      ),
    ]
    as "the bind recall leaves the plot for the bind place, in another world"
  assert after.asking == Some(LeavingMap(then: join))
    as "the character waits for the map's answer to the leave"
  assert after.residence == state.residence as "the home is kept"
}
