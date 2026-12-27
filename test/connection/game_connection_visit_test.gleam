//// A visit of another player's home by the game connection's rule with the player's unit beside
//// it. Expected values come from these places.
//// - The issue's failure table: a visited map that crashes shows a new loading screen, and the
////   rejoin holds the same home and reads it.
//// - `housing.entry_order` and `0x1403e8000`: the loading screen stays until the residence
////   arrives, so the stay reads the home at once.
//// - The issue's failure table: a login with no answer about the home goes to the player's own
////   plot, or off the plots with no home.

import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, OwnEffect, OwnEvent, StartTimer, TimerFired,
}
import genesis_prime/platform/store/store
import genesis_prime/unit/exchange.{type Request}
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/place_support
import support/visit_support
import tools/owned_test

pub fn a_visited_map_that_is_lost_is_joined_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let visited = visit_support.map_of(visit_support.visited_id)
  let #(state, joining) = visit_support.a_connection_joining_a_visit()
  assert departures_support.join_asked(joining).0 == visited
  let #(state, _) =
    departures_support.joined_in_map(state:, joining:, map: visited)
  let #(state, joining) =
    departures_support.map_lost(state:, place: visit_support.arrival())
  assert departures_support.join_asked(joining).0 == visited
    as "the rejoin holds the same home"
  let #(state, joined) =
    departures_support.joined_in_map(state:, joining:, map: visited)
  assert list.contains(
    rule_support.effects_of(joined),
    OwnEffect(StartTimer(timer: connection_state.visit_timer, after_ms: 0)),
  )
    as "the new stay reads the home at once"
  let #(_, reading) =
    support.feed(
      state:,
      event: OwnEvent(TimerFired(connection_state.visit_timer)),
    )
  let assert AskStore(request: store.Homes(store.ReadHome(residence_id:, ..))) =
    support.ask_request(reading)
    as "the store is asked for the home"
  assert residence_id == visit_support.visited_id as "of the home visited"
}

/// The tests' settings with a bind place for BindPoint 56, the Dominion capital's terminal,
/// where a character with no home and no kept place goes.
fn with_a_capital() -> connection_state.Settings {
  connection_state.Settings(
    ..support.settings(),
    bind_places: dict.from_list([#(56, capital())]),
  )
}

fn capital() -> Place {
  place_support.at(world_id: 22, world_zone_id: 7, x: 5.0, y: 3.0, z: 4.0)
}

/// A login of the tests' character, holding `residence`, saved on the plot of the home it
/// visited.
fn login_on_a_visit(
  residence: Option(store.HeldResidence),
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.joining_in_copy_holding(
    in_character_select: support.in_select_from(
      support.accepted(with_a_capital()).0,
    ),
    character: store.Character(
      ..support.world_character(),
      place: Some(world_entry_support.skyplot_place()),
    ),
    copy: Some(visit_support.visited_id),
    residence:,
  )
}

pub fn a_login_on_a_visited_plot_with_no_answer_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "a home of its own",
        Some(visit_support.own()),
        visit_support.map_of(visit_support.own_id),
        visit_support.arrival(),
      ),
      #("no home", None, MapId(world_id: 22, instance: 0), capital()),
    ],
    fn(player) {
      let #(who, residence, map, place) = player
      let asking = login_on_a_visit(residence)
      let assert AskStore(request: store.Homes(store.FindHome(by:, ..))) =
        support.ask_request(asking.1)
        as "the store is asked whose home the place lies in"
      assert by == store.ByResidence(residence_id: visit_support.visited_id)
      list.each(
        [
          #("the store unavailable", step.Answer(FromStore(store.Unavailable))),
          #("the store not running", step.NotRunning),
          #("the store ended before it answered", step.EndedBeforeAnswer),
          #("no answer in time", step.NoAnswerInTime),
        ],
        fn(row) {
          let #(why, outcome) = row
          let entering =
            support.answer(state: asking.0, taken: asking.1, outcome:)
          assert #(who, why, departures_support.join_asked(entering.1))
            == #(who, why, #(map, place))
        },
      )
      let #(_, stopped) =
        support.answer(
          state: asking.0,
          taken: asking.1,
          outcome: step.StoppedWaiting,
        )
      assert support.disconnect(stopped, support.keyed()) == LostUserServer
        as "the server stopping: nothing is entered"
    },
  )
}
