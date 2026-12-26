//// A visit of another player's home by the game connection's rule with the player's unit beside
//// it. Expected values come from these places.
//// - The issue's failure table: a visited map that crashes shows a new loading screen, and the
////   rejoin holds the same home and reads it.
//// - `housing.entry_order` and `0x1403e8000`: the loading screen stays until the residence
////   arrives, so the stay reads the home at once.

import genesis_prime/connection/state as connection_state
import genesis_prime/platform/socket/exchange.{AskStore} as _
import genesis_prime/platform/step/step.{
  OwnEffect, OwnEvent, StartTimer, TimerFired,
}
import genesis_prime/platform/store/store
import gleam/list
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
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
