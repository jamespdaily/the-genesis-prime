//// A player of the Skyplot and the home of another, as the character's visit tests hold them: the
//// medic on its own plot with residence 7, and Bea Owner's residence 12.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, AskMap}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/residence/visit.{type Visit}
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_request
import genesis_prime/data/message/housing_result
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/take_me_home_request.{TakeMeHomeRequest}
import genesis_prime/data/message/visit_home_request.{
  type VisitHomeRequest, VisitHomeRequest,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/exchange.{FromStore} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{
  type HeldDecor, type HeldResidence, type Home, HeldResidence, Home,
  HousedResidence,
}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import root/game_connection_dev_command_support as dev_support
import shared/player/departures_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/decor_rule_support
import support/facts_support
import support/game_connection_support as connection_support

/// The player's own residence, and the one it visits.
pub const own_id = 7

pub const visited_id = 12

/// The other character, whose home is visited.
pub fn owner() -> store.CharacterId {
  store.character_id(43)
}

pub fn own() -> HeldResidence {
  HeldResidence(residence_id: own_id, housing_property_info_id: 35)
}

/// The visited home with the Construction Yard on its house plot.
pub fn yard() -> HeldResidence {
  HeldResidence(residence_id: visited_id, housing_property_info_id: 35)
}

/// The visited home with a house on its house plot (HousingPlugItem 295).
pub fn housed() -> HeldResidence {
  HousedResidence(
    residence_id: visited_id,
    housing_property_info_id: 35,
    house_plug_item_id: 295,
  )
}

pub fn home(residence residence: HeldResidence) -> Home {
  Home(residence:, owner: owner(), owner_name: "Bea Owner")
}

pub fn map_of(residence_id residence_id: Int) -> MapId {
  MapId(world_id: 1229, instance: residence_id)
}

/// The place a player arrives at on a plot.
pub fn arrival() -> Place {
  skyplot_property.skyplot(tables: character_tables.shared()).entry
}

/// The medic in the world on its own plot, holding residence 7, with its unit and the rules.
pub fn a_resident() -> #(State, unit_state.State, Rules) {
  let #(_, rules) = driver.a_medic_at(level: 3)
  let #(_, state, unit) =
    world_entry_support.entry_holding_decor(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 3),
      place: world_entry_support.skyplot_place(),
      residence: Some(own()),
      decor: [],
      realm_id: rules.realm_id,
    )
  #(state, unit, rules)
}

/// `state` on the way to the home of this residence.
pub fn entering(
  state state: State,
  residence residence: HeldResidence,
) -> State {
  State(..state, visiting: visit.Entering(home: home(residence:)))
}

/// The visit of a home the player has been shown with this decor.
pub fn shown(
  residence residence: HeldResidence,
  decor decor: List(HeldDecor),
) -> Visit {
  visit.Shown(
    home: home(residence:),
    decor:,
    unread: visit.Unread(decor_ids: set.new(), house: False, timing: False),
  )
}

/// The 0x0531 body whose one target is this character name.
pub fn naming(name name: String) -> VisitHomeRequest {
  VisitHomeRequest(
    unused: 0,
    character_realm: 0,
    character_id: 0,
    character_name: name,
    community_realm: 0,
    community_id: 0,
    community_name: "",
  )
}

pub fn by_name(name name: String) -> HousingVisitAsked {
  housing_visit_asked.VisitHomeRequest(message: naming(name))
}

pub fn take_me_home() -> HousingVisitAsked {
  housing_visit_asked.TakeMeHomeRequest(message: TakeMeHomeRequest)
}

/// The press, read by the unit of a player at `place`.
pub fn pressed_at(
  state state: State,
  rules rules: Rules,
  asked asked: HousingVisitAsked,
  place place: Place,
) -> #(State, List(Out)) {
  decor_rule_support.intends(
    state:,
    rules:,
    intent: intent_character.AfterUnit(client_request.HousingVisit(asked:)),
    place:,
  )
}

/// The press of a player on a plot.
pub fn pressed(
  state state: State,
  rules rules: Rules,
  asked asked: HousingVisitAsked,
) -> #(State, List(Out)) {
  pressed_at(state:, rules:, asked:, place: world_entry_support.skyplot_place())
}

pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.HomeAnswer,
) -> #(State, List(Out)) {
  decor_rule_support.answered(
    state:,
    rules:,
    outcome: character_ask.Answered(store.ForHomes(answer)),
  )
}

/// The timer of the visit fires, and the unit answers the probe for its facts.
pub fn fired(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  fired_with(state:, rules:, facts: facts_support.none())
}

/// `fired` with the unit's answer being `facts`.
pub fn fired_with(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let #(probing, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Fired(trigger: character_message.VisitDue),
    ])
  let assert [probe] =
    list.filter_map(outs, fn(out) {
      case out {
        character_out.ToUnit(unit_message.Probe(probe:, ..)) -> Ok(probe)
        _ -> Error(Nil)
      }
    })
    as "the read waits for the unit's facts"
  driver.steps(state: probing, rules:, messages: [
    character_message.Faced(from: probing.unit, probe:, facts:),
  ])
}

/// The move off the map to join at `place`, with the health the facts of a press give.
pub fn gone_to(state state: State, place place: Place) -> List(Out) {
  gone_with(state:, place:, health: facts_support.none().life.saved_health)
}

/// The move off the map to join at `place` with this health.
pub fn gone_with(
  state state: State,
  place place: Place,
  health health: Int,
) -> List(Out) {
  [
    AskMap(
      message: map_message.Leave(unit: state.unit),
      kind: character_ask.LeavingMap(then: character_ask.JoinAt(
        place:,
        health: Some(health),
        told: None,
      )),
    ),
  ]
}

/// The maps the join after a move to `place` asks to take the player.
pub fn joined_maps(
  state state: State,
  unit unit: unit_state.State,
  place place: Place,
) -> List(MapId) {
  world_entry_support.rejoin_maps(
    character: state,
    entered: unit,
    landing: place,
  )
}

/// The housing results (0x0536) the outs write, as the code and the name of each.
pub fn results(outs outs: List(Out)) -> List(#(Int, String)) {
  list.filter_map(driver.all_frames(outs), fn(frame: Frame) {
    case frame.message_id == housing_result.message_id {
      True -> {
        let assert Ok(result) = housing_result.decode(frame.body)
          as "a result the rule wrote decodes"
        Ok(#(result.result, result.name))
      }
      False -> Error(Nil)
    }
  })
}

/// A connection whose player settled a home, stood on it and asked to visit the home
/// `visit_support.yard`, as a client does: the state, and the step that asks the visited map to
/// take the player.
pub fn a_connection_joining_a_visit() -> #(
  game_connection.State,
  ConnectionStep(Request),
) {
  let settled =
    dev_support.in_world_22(saved_health: None)
    |> dev_support.settled(residence: own())
  let #(state, leaving) = dev_support.said(state: settled, text: "!go 17419")
  let #(state, joining) = dev_support.left_the_map(state:, leaving:)
  let #(state, _) =
    departures_support.joined_in_map(state:, joining:, map: map_of(own_id))
  let assert Ok(body) = visit_home_request.encode(naming("Bea Owner"))
  let #(state, asking) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: visit_home_request.message_id,
        body:,
      ),
    )
  let #(state, leaving) =
    connection_support.answer(
      state:,
      taken: asking,
      outcome: step.Answer(
        FromStore(
          store.ForHomes(store.HomeFound(
            home: home(yard()),
            ignored: False,
            level: residence_privacy_level.Public,
            link: None,
          )),
        ),
      ),
    )
  dev_support.left_the_map(state:, leaving:)
}
