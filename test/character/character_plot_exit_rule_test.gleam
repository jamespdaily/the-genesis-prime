//// How a player leaves its plot by Escape House or the exit pad at the character
//// (`character_rule`, the unit's `Escape`), and what the house recall keeps for it. Expected
//// values come from these places.
//// - GameFormula 801 names Spell4 41323, the HousingEscape effect
////   (`Spell.CodeEnumSpellEffectType.116`); the client's housing bar holds it (`0x14077faa0`).
//// - The place a player left for a plot is where its unit stood as it asked to be moved there
////   (a marked server guess: no client table or recording gives the rule).
//// - With no such place the player goes to its bind point, else to its faction's capital:
////   BindPoint 21 (Thayd) or 56 (Illium), a marked server guess.
//// - Every character holds the item, so the server refuses the escape outside World 1229,
////   the Skyplot; the dead are refused it too (a marked server guess).

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{JoinAt, LeavingMap}
import genesis_prime/character/character_rule.{type Out, AskMap, ToUnit}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/recall_action.{RecallHouse}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store
import genesis_prime/unit/message as unit_message
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import map/map_support
import support/character_rule_driver_support as driver
import support/place_support
import tools/owned_test

/// The health the player has when it presses.
const health_now = 777

/// BindPoint 6, a row of the fixture's tables.
const the_point = 6

/// The Exile faction, Faction2 167.
const exile = 167

/// The place a player left, in another world than the medic's start and than the plot's.
fn the_place_left() -> Place {
  place_support.at(
    world_id: 51,
    world_zone_id: 1,
    x: 128.0,
    y: -16.5,
    z: 2048.0,
  )
}

fn the_bind_place() -> Place {
  place_support.at(
    world_id: 1387,
    world_zone_id: 1532,
    x: 4096.0,
    y: 64.5,
    z: -512.0,
  )
}

fn thayd() -> Place {
  place_support.at(world_id: 51, world_zone_id: 6, x: 4000.0, y: 1.0, z: 2.0)
}

fn illium() -> Place {
  place_support.at(world_id: 22, world_zone_id: 7, x: 5000.0, y: 3.0, z: 4.0)
}

/// The plot's map of the residence `instance`.
fn plot_map(instance instance: Int) -> MapId {
  MapId(world_id: 1229, instance:)
}

fn residence(residence_id residence_id: Int) -> Option(store.HeldResidence) {
  Some(store.HeldResidence(residence_id:, housing_property_info_id: 35))
}

/// The medic (a Dominion character) with its rules, the bind places of BindPoint 6, 21 and 56
/// in them.
fn a_medic() -> #(State, character_rule.Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(
    player.character,
    with_places(
      rules:,
      places: dict.from_list([
        #(the_point, the_bind_place()),
        #(21, thayd()),
        #(56, illium()),
      ]),
    ),
  )
}

fn with_places(
  rules rules: character_rule.Rules,
  places places: Dict(Int, Place),
) -> character_rule.Rules {
  character_rule.Rules(..rules, bind_places: places)
}

fn left_for_a_plot(state state: State, place place: Option(Place)) -> State {
  character.State(
    ..state,
    saves: character.Saves(..state.saves, return_place: place),
  )
}

fn escaped(
  state state: State,
  rules rules: character_rule.Rules,
  map map: MapId,
  alive alive: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Escape(
      from: state.unit,
      health: health_now,
      alive:,
      map:,
    ),
  )
}

fn recalled_home(
  state state: State,
  rules rules: character_rule.Rules,
  map map: MapId,
  place place: Place,
  source source: character_message.RecallSource,
) -> State {
  let #(after, _) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Recall(
        from: state.unit,
        action: RecallHouse,
        source:,
        health: health_now,
        alive: True,
        map:,
        place:,
      ),
    )
  after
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

/// The one move that takes the player out to join at `place` with the health it had.
fn gone_to(state state: State, place place: Place) -> List(Out) {
  [
    AskMap(
      message: map_message.Leave(unit: state.unit),
      kind: LeavingMap(then: JoinAt(
        place:,
        health: Some(health_now),
        told: None,
      )),
    ),
  ]
}

pub fn entering_a_plot_keeps_the_place_left_and_a_move_within_it_keeps_the_old_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_medic()
  let state = character.State(..state, residence: residence(residence_id: 7))
  let open_world = MapId(world_id: 51, instance: 1)
  assert state.saves.return_place == None
    as "a character that has never left for a plot keeps no place"
  list.each([character_message.Pressed, character_message.Hologram], fn(source) {
    let after =
      recalled_home(
        state:,
        rules:,
        map: open_world,
        place: the_place_left(),
        source:,
      )
    assert after.saves.return_place == Some(the_place_left())
      as "the place kept is the one the unit's own message says it stands at"
  })
  let entered = left_for_a_plot(state:, place: Some(the_place_left()))
  // From another's plot to its own: a move within World 1229 keeps the old place.
  let after =
    recalled_home(
      state: entered,
      rules:,
      map: plot_map(instance: 99),
      place: world_entry_support.skyplot_place(),
      source: character_message.Hologram,
    )
  assert after.saves.return_place == Some(the_place_left())
    as "a move from one plot to another keeps the place left for the first"
  // A paused character hands the move back to the unit and still keeps the place.
  let after =
    recalled_home(
      state: character.State(..state, paused: True),
      rules:,
      map: open_world,
      place: the_place_left(),
      source: character_message.Pressed,
    )
  assert after.saves.return_place == Some(the_place_left())
    as "the move the unit sends again comes from the same place"
}

pub fn escape_house_returns_the_player_to_the_saved_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_medic()
  let state =
    left_for_a_plot(
      state: character.State(
        ..state,
        residence: residence(residence_id: 7),
        bind_point_id: the_point,
      ),
      place: Some(the_place_left()),
    )
  let #(after, outs) =
    escaped(state:, rules:, map: plot_map(instance: 7), alive: True)
  assert moves(outs:) == gone_to(state:, place: the_place_left())
    as "the player is taken off the plot to join where it came from, with its health"
  assert driver.warnings(outs:) == [] as "and nothing is refused"
  assert after.saves.return_place == Some(the_place_left())
    as "the place is still held for the next place save"
}

pub fn escape_house_outside_a_plot_or_dead_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_medic()
  let state = left_for_a_plot(state:, place: Some(the_place_left()))
  let rows = [
    #("outside World 1229", MapId(world_id: 51, instance: 1), True, "Skyplot"),
    #("dead on a plot", plot_map(instance: 7), False, "dead"),
  ]
  list.each(rows, fn(row) {
    let #(name, map, alive, says) = row
    let #(after, outs) = escaped(state:, rules:, map:, alive:)
    assert moves(outs:) == [] as name
    assert after == state as name
    let assert [line] = driver.warnings(outs:) as name
    assert string.contains(line, says) as name
  })
  // A visitor with no home on another's plot is moved out as an owner is.
  let visitor = character.State(..state, residence: None)
  let #(_, outs) =
    escaped(state: visitor, rules:, map: plot_map(instance: 12), alive: True)
  assert moves(outs:) == gone_to(state: visitor, place: the_place_left())
    as "a visitor with no home leaves another's plot the same way"
}

pub fn with_no_saved_place_escape_goes_to_the_bind_point_then_the_capital_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(medic, rules) = a_medic()
  let dominion = left_for_a_plot(state: medic, place: None)
  let exiled =
    character.State(
      ..dominion,
      loaded: store.Character(..dominion.loaded, faction_id: exile),
    )
  let rows = [
    #("the held bind point", dominion, the_point, the_bind_place()),
    #("no bind point, Dominion: Illium", dominion, 0, illium()),
    #("no bind point, Exile: Thayd", exiled, 0, thayd()),
    #("a bind point with no place: Illium", dominion, 999, illium()),
  ]
  list.each(rows, fn(row) {
    let #(name, player, bind_point_id, place) = row
    let player = character.State(..player, bind_point_id:)
    let #(_, outs) =
      escaped(state: player, rules:, map: plot_map(instance: 7), alive: True)
    assert moves(outs:) == gone_to(state: player, place:) as name
  })
  let #(after, outs) =
    escaped(
      state: dominion,
      rules: with_places(rules:, places: dict.new()),
      map: plot_map(instance: 7),
      alive: True,
    )
  assert moves(outs:) == []
    as "with no place to go to at all the player stays on the plot"
  assert after == dominion as "and nothing changes"
  assert list.length(driver.warnings(outs:)) == 1 as "and it is logged once"
}

pub fn an_escape_from_a_leaving_or_replaced_unit_moves_nobody_and_a_paused_one_moves_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = a_medic()
  let state = left_for_a_plot(state:, place: Some(the_place_left()))
  let replaced = map_support.address(number: 99)
  let #(after, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Escape(
        from: replaced,
        health: health_now,
        alive: True,
        map: plot_map(instance: 7),
      ),
    )
  assert moves(outs:) == [] as "a replaced unit's press moves nobody"
  assert after == state as "and changes nothing"
  let leaving =
    character.State(
      ..state,
      leaving: Some(character.Leaving(
        unit: state.unit,
        then: JoinAt(
          place: the_place_left(),
          health: Some(health_now),
          told: None,
        ),
        left: True,
        ended: False,
      )),
    )
  let #(_, outs) =
    escaped(state: leaving, rules:, map: plot_map(instance: 7), alive: True)
  assert moves(outs:) == []
    as "a second press, from the unit that is already leaving, moves nobody"
  let paused = character.State(..state, paused: True)
  let #(_, outs) =
    escaped(state: paused, rules:, map: plot_map(instance: 7), alive: True)
  assert outs
    == [
      ToUnit(unit_message.DepartureHeld(
        from: state.address,
        move: character_message.Move(
          place: the_place_left(),
          health: Some(health_now),
          told: None,
          kind: character_message.Ordered,
        ),
      )),
    ]
    as "a paused character hands the one move back to the unit, which sends it again"
}
