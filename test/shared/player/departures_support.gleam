//// What the departures tests of a running game connection share
//// (`genesis_prime/connection/connection`): a player holding "Bon Voyage" after its talk, in
//// front of a terminal, and the client's 0x97 and 0x805 that press it and answer its
//// window.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{Join, ObjectsSeen}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/exchange.{AskGame, FromGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, type TimerId, OwnEffect, OwnEvent, StartTimer, TimerFired,
  Woken,
}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/creature/static_object.{type Created, StaticObject}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/activate.{type Link}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{
  type Request, AskMap, AskMapRun, FromMap, SentToCharacter,
}
import gleam/list
import gleam/option.{Some}
import gleam/set
import shared/creature/spawn_support
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import support/quest_support
import support/unit_driver
import unit/cast/cast_support

/// The unit id the terminal has in the player's picture.
pub const terminal_unit = 5000

/// The client's own cast id of the press.
pub const clients_cast_id = 9

/// A display whose hit radius is 1.0 (Creature2DisplayInfo 25703), so the terminal
/// stands within every terminal's activate range from 2.5 east of the player.
const display = 25_703

/// The place `east` units east of where the tests' player stands.
pub fn east_of_the_player(east east: Float) -> Place {
  connection_support.standing_at(
    x: 29.128599166870117 +. east,
    y: -853.87158203125,
    z: -560.18798828125,
  )
}

/// The terminal Creature2 `creature_id` as a unit 2.5 east of the player.
pub fn terminal(creature_id creature_id: Int) -> #(SpawnId, Created) {
  terminal_at(creature_id:, place: east_of_the_player(east: 2.5))
}

fn terminal_at(
  creature_id creature_id: Int,
  place place: Place,
) -> #(SpawnId, Created) {
  spawn_support.seen(
    object: StaticObject(
      ..spawn_support.holoring(number: terminal_unit, place:),
      creature_id: Creature2Id(creature_id),
      display_info_id: display,
    ),
    unit_id: terminal_unit,
  )
}

/// The quest row of Bon Voyage (Quest2 10528, Exile; 10530, Dominion) after the talk,
/// the first objective done.
pub fn after_the_talk(quest_id quest_id: Int) -> QuestRow {
  quest_support.active(
    quest_id:,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 1,
    progress: [1, 0, 0, 0, 0],
  )
}

/// The player seeing the terminal `creature_id`: an Exile in the world holding
/// quest 10528 after the talk.
pub fn exile_seeing(creature_id creature_id: Int) -> game_connection.State {
  seeing(
    state: connection_support.in_world_as_exile_holding(quests: [
      after_the_talk(quest_id: 10_528),
    ]),
    creature_id:,
  )
}

/// The same for a Dominion player holding quest 10530 after the talk.
pub fn dominion_seeing(creature_id creature_id: Int) -> game_connection.State {
  seeing(
    state: connection_support.entered_with_quests(quests: [
      after_the_talk(quest_id: 10_530),
    ]).0,
    creature_id:,
  )
}

/// `state` after the map told it of the terminal `creature_id`.
pub fn seeing(
  state state: game_connection.State,
  creature_id creature_id: Int,
) -> game_connection.State {
  seeing_at(state:, creature_id:, place: east_of_the_player(east: 2.5))
}

/// `seeing` with the terminal at `place`, for a player who stands elsewhere.
pub fn seeing_at(
  state state: game_connection.State,
  creature_id creature_id: Int,
  place place: Place,
) -> game_connection.State {
  connection_support.feed(
    state:,
    event: connection_support.sent_by_the_map(
      ObjectsSeen(units: [terminal_at(creature_id:, place:)]),
    ),
  ).0
}

/// The client's 0x97 right-click of the terminal.
pub fn press(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.read(state:, bytes: right_click())
}

/// `press` at the monotonic time `ms`, for a test that then fires the cast's timers.
pub fn press_at(
  state state: game_connection.State,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.at(state:, ms:, event: OwnEvent(step.Read(right_click())))
}

fn right_click() -> BitArray {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(
      client_cast_id: clients_cast_id,
      target_unit_id: terminal_unit,
    ))
    as "the message fits"
  connection_support.world_message(message_id: cast_activate.message_id, body:)
}

/// The cast id the server's 0x7fd named, which the client's 0x805 answers.
pub fn server_cast_id(pressed pressed: ConnectionStep(Request)) -> Int {
  let assert [confirmed] =
    list.filter(connection_support.written(taken: pressed), fn(frame) {
      frame.message_id == spell_cast_confirmed.message_id
    })
    as "the press was confirmed once"
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  confirmed.server_cast_id
}

/// The client's 0x805 answer of the window the press opened, for the Spell4Base the
/// terminal's activate spell has.
pub fn answer(
  state state: game_connection.State,
  pressed pressed: ConnectionStep(Request),
  result result: InteractionResult,
  spell4_base_id spell4_base_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  answer_cast(
    state:,
    cast_id: server_cast_id(pressed:),
    result:,
    spell4_base_id:,
  )
}

/// The client's 0x805 for the cast `cast_id`.
pub fn answer_cast(
  state state: game_connection.State,
  cast_id cast_id: Int,
  result result: InteractionResult,
  spell4_base_id spell4_base_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) =
    client_side_interaction_result.encode(ClientSideInteractionResult(
      cast_id:,
      result:,
      spell4_base_id_plus_one: spell4_base_id + 1,
    ))
    as "the answer fits the message"
  connection_support.read(
    state:,
    bytes: connection_support.world_message(
      message_id: client_side_interaction_result.message_id,
      body:,
    ),
  )
}

/// The press and the yes: the state after the yes and the step of the yes.
pub fn yes(
  state state: game_connection.State,
  spell4_base_id spell4_base_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(pressed_state, pressed) = press(state:)
  answer(
    state: pressed_state,
    pressed:,
    result: interaction_result.Succeeded,
    spell4_base_id:,
  )
}

/// The timers the step starts that are the departures rule's, each with its delay.
pub fn started_timers(
  taken taken: ConnectionStep(Request),
) -> List(#(TimerId, Int)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:)) ->
        case departures.owns(timer) {
          True -> Ok(#(timer, after_ms))
          False -> Error(Nil)
        }
      OwnEffect(_)
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | step.Stop -> Error(Nil)
    }
  })
}

/// The step of the departures timer firing in `state`.
pub fn timer_fires(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.feed(state:, event: OwnEvent(TimerFired(departures.timer)))
}

/// The place and the map the join the step asks is for.
pub fn join_of(taken taken: ConnectionStep(Request)) -> #(MapId, Place, Bool) {
  let assert AskGame(AskMap(map: map_id, message: Join(place:, alive:, ..))) =
    connection_support.ask_request(taken)
    as "the step asks a map to join the player"
  #(map_id, place, alive)
}

/// The map's answer to the step's join, as a map of the landing's world gives it, and the
/// step of the connection taking the answer.
pub fn joined_at(
  state state: game_connection.State,
  joining joining: ConnectionStep(Request),
  world world: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  joined_in_map(state:, joining:, map: MapId(world_id: world, instance: 0))
}

/// The map `map`'s answer to the step's join, and the step of the connection taking the
/// answer: the unit it started is in that map.
pub fn joined_in_map(
  state state: game_connection.State,
  joining joining: ConnectionStep(Request),
  map map: MapId,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(_, answer) =
    connection_support.mapped(
      map_state: connection_support.map_of_world_with_four_players(map:, run: 5),
      taken: joining,
    )
  connection_support.answer(
    state:,
    taken: joining,
    outcome: step.Answer(FromGame(FromMap(answer))),
  )
}

/// The link of a creature's right-click for a player holding this log, as the rule that
/// reads it gives it (`objective_link.of`).
pub fn link_of(quests quests: QuestView, creature_id creature_id: Int) -> Link {
  let tables = character_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the creature is a root of the fixture"
  objective_link.of(
    tables:,
    activations: activate.activations(tables:),
    subject: cast_press.subject_for_use(
      cast: cast_state.new(),
      caster: cast_state.Caster(..cast_support.caster(), quests:),
      unit_id: 5000,
      checklist_index: 0,
    ),
    quests:,
    row:,
    checklist_index: 0,
  )
}

/// The map and the place of the join the step asks for.
pub fn join_asked(taken: ConnectionStep(Request)) -> #(MapId, Place) {
  case connection_support.ask_request(taken) {
    AskGame(AskMap(map:, message: Join(place:, ..))) -> #(map, place)
    AskGame(AskMapRun(map:, message: Join(place:, ..), ..)) -> #(map, place)
    _ -> panic as "the step asks a map to take the player"
  }
}

/// The map lost under the player's unit, which stands at `place`: the unit sends its last
/// report, the character saves it, and the step that follows the store's answer joins again.
pub fn map_lost(
  state state: game_connection.State,
  place place: Place,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(unit) = unit_driver.unit_of(state:) as "a unit stands"
  let message =
    character_message.MapLost(
      from: unit.address,
      carried: unit_carried.Carried(
        move_seq: 0,
        report_seq: 1000,
        unrelayed_logged: set.new(),
        sprint_setting: sprint_rule.sprint_setting,
        charges: ability_charges.new(),
        camping: False,
        moving: False,
      ),
      report: unit_report.Report(revision: 1000, place:, health: Some(100)),
    )
  let #(state, asking) =
    connection_support.feed(
      state:,
      event: OwnEvent(
        Woken(SentToCharacter(
          stamp: step.Now(monotonic_ms: 0, filetime: 0),
          from: unit.address,
          message:,
        )),
      ),
    )
  connection_support.answer(
    state:,
    taken: asking,
    outcome: connection_support.place_saved(),
  )
}
