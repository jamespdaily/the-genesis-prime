//// A visit of another player's home by the game connection's rule with the player's unit beside
//// it. Expected values come from these places.
//// - The issue's failure table: a visited map that crashes shows a new loading screen, and the
////   rejoin holds the same home and reads it.
//// - `housing.entry_order` and `0x1403e8000`: the loading screen stays until the residence
////   arrives, so the stay reads the home at once.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/map/message.{Join} as _
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/socket/exchange.{AskGame, AskStore} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, OwnEffect, OwnEvent, StartTimer, TimerFired, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{
  type Request, AskMap, AskMapRun, SentToCharacter,
}
import gleam/list
import gleam/option.{Some}
import gleam/set
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/unit_driver
import support/visit_support
import tools/owned_test

fn join_asked(taken: ConnectionStep(Request)) -> MapId {
  case support.ask_request(taken) {
    AskGame(AskMap(map:, message: Join(..))) -> map
    AskGame(AskMapRun(map:, message: Join(..), ..)) -> map
    _ -> panic as "the step asks a map to take the player"
  }
}

/// The map lost under the unit: it sends its last report, which the character saves before it
/// joins the map again.
fn map_lost(
  state: game_connection.State,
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
        moving: False,
      ),
      report: unit_report.Report(
        revision: 1000,
        place: visit_support.arrival(),
        health: Some(100),
      ),
    )
  let #(state, asking) =
    support.feed(
      state:,
      event: OwnEvent(
        Woken(SentToCharacter(
          stamp: step.Now(monotonic_ms: 0, filetime: 0),
          from: unit.address,
          message:,
        )),
      ),
    )
  support.answer(state:, taken: asking, outcome: support.place_saved())
}

pub fn a_visited_map_that_is_lost_is_joined_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let visited = visit_support.map_of(visit_support.visited_id)
  let #(state, joining) = visit_support.a_connection_joining_a_visit()
  assert join_asked(joining) == visited
  let #(state, _) =
    departures_support.joined_in_map(state:, joining:, map: visited)
  let #(state, joining) = map_lost(state)
  assert join_asked(joining) == visited as "the rejoin holds the same home"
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
