//// The stay a game connection gives each unit it starts (`UnitStart.stay`): the connection's own
//// count of unit starts, which labels the unit's random stream under the connection's base seed
//// (`unit/state` `stream_label`). The map's incarnation is a counter of the whole VM, so it
//// cannot label a stream a fixed seed fixes. A unit that starts twice on one connection (a play
//// again after a camp here; a map change and a recovery take the same count) never gets the
//// label of its first start.

import genesis_prime/map/message.{Join}
import genesis_prime/platform/socket/exchange.{AskGame, FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{ForSelect, Listed}
import genesis_prime/unit/exchange.{type Request, AskMap, AskMapRun} as _
import genesis_prime/unit/start.{type UnitStart}
import genesis_prime/unit/state as unit_state
import support/game_connection_support as support
import tools/owned_test

/// The start the step's join to the map carries.
fn start_of(taken taken: ConnectionStep(Request)) -> UnitStart {
  case support.ask_request(taken) {
    AskGame(AskMap(message: Join(start:, ..), ..))
    | AskGame(AskMapRun(message: Join(start:, ..), ..)) -> start
    _ -> panic as "the step ends in a join of the map"
  }
}

pub fn a_connections_second_unit_start_gets_a_label_the_first_never_had_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = start_of(taken: support.joining().1)
  assert first.stay == 1 as "the connection's first unit start is its stay 1"
  // The same connection camps and plays again: its second unit start.
  let #(state, _) = support.camped_out()
  let #(state, listing) = support.read(state:, bytes: support.select_start())
  let #(state, _) =
    support.answer(
      state:,
      taken: listing,
      outcome: step.Answer(FromStore(ForSelect(Listed([], [])))),
    )
  let second =
    start_of(
      taken: support.joining_from(
        in_character_select: state,
        character: support.world_character(),
      ).1,
    )
  assert second.stay == 2
    as "the second unit start of the connection is its stay 2"
  assert unit_state.stream_label(stay: first.stay)
    != unit_state.stream_label(stay: second.stay)
    as "the two starts' labels differ"
  // A map change takes the same count: the Holocrypt's rejoin (`world.gleam` `rejoin`) is the
  // dead player's second unit start on its connection.
  assert start_of(taken: support.holocrypt_joining().1).stay == 2
    as "a rejoin after a map change counts as the next unit start"
}
