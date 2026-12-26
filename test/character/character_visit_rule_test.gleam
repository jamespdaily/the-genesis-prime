//// The character's way to another player's home and back (`character_rule`): the store is asked
//// whose home it is, the player leaves its map for the home's, and every other way off the plot
//// ends the visit. Expected values come from these places.
//// - `opcode.0x531`, `opcode.0x52e`: the two messages of the client that move a player between
////   plots.
//// - `housing.entry_order`: a player enters a plot through World 1229's loading screen, into
////   the map of the home; the map's instance is the residence id, this project's choice.
//// - `opcode.0x831`: the Stuck window's House button is the player's own home.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{ToUnit}
import genesis_prime/character/group/group
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/visit
import genesis_prime/data/message/recall_action
import genesis_prime/data/message/visit_home_request.{VisitHomeRequest}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{AskGame, FromStore} as _
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{HomeFound}
import genesis_prime/unit/exchange.{AskMap}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import root/game_connection_dev_command_support as dev_support
import shared/player/departures_support
import support/character_rule_driver_support as driver
import support/game_connection_support as support
import support/place_support
import support/visit_support
import tools/owned_test

/// The health a recall says the player has.
const health_now = 777

pub fn a_visit_joins_the_visited_homes_map_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  let left = place_support.left_for_a_plot()
  let state =
    State(
      ..state,
      saves: character.Saves(..state.saves, return_place: Some(left)),
    )
  let found =
    HomeFound(home: visit_support.home(visit_support.yard()), ignored: False)
  let asked_whose =
    store.Homes(store.FindHome(
      by: store.ByName(folded: "bea owner"),
      reader: state.character_id,
    ))
  list.each(
    [
      #("from the own plot", state),
      #(
        "from another visited plot",
        visit_support.entering(
          state,
          store.HeldResidence(residence_id: 30, housing_property_info_id: 35),
        ),
      ),
    ],
    fn(row) {
      let #(name, start) = row
      let #(asking, outs) =
        visit_support.pressed(
          state: start,
          rules:,
          asked: visit_support.by_name("Bea Owner"),
        )
      let assert [request] =
        list.filter_map(outs, fn(out) {
          case out {
            character_rule.Ask(request:, ..) -> Ok(request)
            _ -> Error(Nil)
          }
        })
        as { name <> ": the store is asked whose home it is" }
      assert request == asked_whose as name
      assert driver.moves(outs:) == [] as "and nobody moves before the answer"
      let #(after, outs) =
        visit_support.answered(state: asking, rules:, answer: found)
      assert driver.moves(outs:)
        == visit_support.gone_to(asking, visit_support.arrival())
        as { name <> ": the player leaves its map for the home's plot" }
      assert visit_support.joined_maps(after, unit, visit_support.arrival())
        == [visit_support.map_of(visit_support.visited_id)]
        as { name <> ": and joins the map of the home" }
      assert after.saves.return_place == Some(left)
        as { name <> ": the place left for the plots is kept" }
    },
  )
  // A character paused when the answer comes hands the move back to the unit, which sends it
  // again.
  let #(asking, _) =
    visit_support.pressed(
      state:,
      rules:,
      asked: visit_support.by_name("Bea Owner"),
    )
  let #(paused, outs) =
    visit_support.answered(
      state: State(..asking, paused: True),
      rules:,
      answer: found,
    )
  let assert [move] =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.DepartureHeld(move:, ..)) -> Ok(move)
        _ -> Error(Nil)
      }
    })
    as "the move is handed back"
  let #(after, outs) =
    driver.steps(state: State(..paused, paused: False), rules:, messages: [
      character_message.MapChange(from: paused.unit, move:),
    ])
  assert driver.moves(outs:) != [] as "the move sent again takes the player"
  assert visit_support.joined_maps(after, unit, visit_support.arrival())
    == [visit_support.map_of(visit_support.visited_id)]
    as "to the home it was going to"
}

pub fn every_way_home_joins_the_own_plot_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  let visited = visit_support.map_of(visit_support.visited_id)
  let visiting =
    State(
      ..visit_support.entering(state, visit_support.yard()),
      group: group.State(..state.group, stands: Some(visited)),
    )
  let recalled =
    driver.steps(state: visiting, rules:, messages: [
      character_message.Recall(
        from: visiting.unit,
        action: recall_action.RecallHouse,
        source: character_message.Pressed,
        health: health_now,
        alive: True,
        map: visited,
        place: world_entry_support.skyplot_place(),
      ),
    ])
  let pressed = fn(asked) {
    visit_support.pressed(state: visiting, rules:, asked:)
  }
  let to_arrival = visit_support.gone_to(visiting, visit_support.arrival())
  list.each(
    [
      #("Teleport Home", pressed(visit_support.take_me_home()), to_arrival),
      #("the own name", pressed(visit_support.by_name("AB CD")), to_arrival),
      #(
        "the House recall",
        recalled,
        visit_support.gone_with(
          visiting,
          visit_support.arrival(),
          health: health_now,
        ),
      ),
    ],
    fn(row) {
      let #(name, #(after, outs), expected) = row
      assert driver.moves(outs:) == expected
        as { name <> ": the player leaves the visited plot" }
      assert visit_support.joined_maps(after, unit, visit_support.arrival())
        == [visit_support.map_of(visit_support.own_id)]
        as { name <> ": and joins its own map" }
      assert after.visiting == visit.NotVisiting as name
    },
  )
  a_go_from_a_visit_joins_the_own_plot()
}

/// The development command `!go` to a place of the Skyplot, from a visit made as a client makes
/// it: the connection's way home.
fn a_go_from_a_visit_joins_the_own_plot() -> Nil {
  // The player settles and goes to its own plot, where a visit starts.
  let own = visit_support.map_of(visit_support.own_id)
  let settled =
    dev_support.in_world_22(saved_health: None)
    |> dev_support.settled(residence: visit_support.own())
  let #(state, leaving) = dev_support.said(state: settled, text: "!go 17419")
  let #(state, joining) = dev_support.left_the_map(state:, leaving:)
  let #(start, _) = departures_support.joined_in_map(state:, joining:, map: own)
  let assert Ok(body) =
    visit_home_request.encode(VisitHomeRequest(
      unused: 0,
      character_realm: 0,
      character_id: 0,
      character_name: "Bea Owner",
      community_realm: 0,
      community_id: 0,
      community_name: "",
    ))
  let #(state, asking) =
    support.read(
      start,
      support.world_message(message_id: visit_home_request.message_id, body:),
    )
  let #(state, leaving) =
    support.answer(
      state:,
      taken: asking,
      outcome: step.Answer(
        FromStore(
          store.ForHomes(HomeFound(
            home: visit_support.home(visit_support.yard()),
            ignored: False,
          )),
        ),
      ),
    )
  let #(state, joining) = dev_support.left_the_map(state:, leaving:)
  let visited = visit_support.map_of(visit_support.visited_id)
  let assert AskGame(AskMap(map:, ..)) = support.ask_request(joining)
  assert map == visited as "the visit joins the visited map"
  let #(state, _) =
    departures_support.joined_in_map(state:, joining:, map: visited)
  let #(state, leaving) = dev_support.said(state:, text: "!go 17419")
  let #(_, joining) = dev_support.left_the_map(state:, leaving:)
  let assert AskGame(AskMap(map:, ..)) = support.ask_request(joining)
  assert map == visit_support.map_of(visit_support.own_id)
    as "!go to the Skyplot joins the player's own map"
}

pub fn a_visit_ends_with_the_exit_pad_and_lasts_through_the_holocrypt_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, rules) = visit_support.a_resident()
  let left = place_support.left_for_a_plot()
  let visiting =
    visit_support.entering(
      State(
        ..state,
        saves: character.Saves(..state.saves, return_place: Some(left)),
      ),
      visit_support.yard(),
    )
  let visited = visit_support.map_of(visit_support.visited_id)
  let #(after, outs) =
    driver.steps(state: visiting, rules:, messages: [
      character_message.LeavePlot(
        from: visiting.unit,
        health: health_now,
        alive: True,
        map: visited,
      ),
    ])
  assert driver.moves(outs:)
    == visit_support.gone_with(visiting, left, health: health_now)
    as "the pad takes a visitor where an owner goes: the place it left"
  assert after.visiting == visit.NotVisiting
  assert visit_support.joined_maps(after, unit, left)
    == [MapId(world_id: start_place.world_id(left), instance: 0)]
  // A Holocrypt's move on the plot lands on the same home's plot, which is read again.
  let shown =
    State(
      ..visiting,
      visiting: visit_support.shown(residence: visit_support.yard(), decor: []),
    )
  let ordered = fn(state: State, place: Place) {
    driver.steps(state:, rules:, messages: [
      character_message.MapChange(
        from: state.unit,
        move: character_message.Move(
          place:,
          health: Some(health_now),
          told: None,
          kind: character_message.Ordered,
        ),
      ),
    ])
  }
  let #(after, outs) = ordered(shown, visit_support.arrival())
  assert driver.moves(outs:) != []
  assert after.visiting
    == visit.Entering(home: visit_support.home(visit_support.yard()))
  assert visit_support.joined_maps(after, unit, visit_support.arrival())
    == [visited]
  // One that lands off the plots ends the visit.
  let #(after, _) = ordered(shown, left)
  assert after.visiting == visit.NotVisiting
  Nil
}

pub fn a_place_is_saved_with_the_map_it_lies_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit, _) = visit_support.a_resident()
  let dungeon_copy = MapId(world_id: 1336, instance: 5)
  let dungeon =
    place_support.at(world_id: 1336, world_zone_id: 6, x: 1.0, y: 2.0, z: 3.0)
  let joined = fn(state: State, place: Place) {
    let #(joined, _, _) =
      world_entry_support.rejoined_at(
        character: state,
        entered: unit,
        landing: place,
      )
    joined.saves
  }
  let saved = fn(saves, place) { character.copy_beside(saves:, place:) }
  let visiting =
    joined(
      visit_support.entering(state, visit_support.yard()),
      visit_support.arrival(),
    )
  assert saved(visiting, visit_support.arrival())
    == Some(visit_support.visited_id)
    as "a visited plot is saved with the home it is of"
  assert saved(visiting, world_entry_support.landing_place()) == None
    as "a place in another world than the stay's map is not of that map"
  let at_home = joined(state, visit_support.arrival())
  assert saved(at_home, visit_support.arrival()) == None
    as "the own plot is saved with no instance"
  let homeless =
    joined(State(..state, residence: None), visit_support.arrival())
  assert saved(homeless, visit_support.arrival()) == None
    as "instance 0 is no home's map"
  let in_dungeon =
    joined(
      State(
        ..state,
        group: group.State(..state.group, stands: Some(dungeon_copy)),
      ),
      dungeon,
    )
  assert saved(in_dungeon, dungeon) == Some(5)
    as "a dungeon place is saved with its copy"
  assert saved(in_dungeon, visit_support.arrival()) == None
  let outside = joined(state, world_entry_support.landing_place())
  assert saved(outside, world_entry_support.landing_place()) == None
    as "the open world has no copy"
}
