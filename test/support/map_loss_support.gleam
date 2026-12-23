//// What the tests of a lost map share: the unit's `MapLost` given to the connection, the save
//// of its report answered, and the real map's answer to the join that follows.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{Now, OwnEvent, Woken}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{FromMap, SentToCharacter}
import gleam/option.{None, Some}
import gleam/set
import support/connection_rule_support as support
import support/game_connection_support
import unit/life/player_life_support

/// The unit's last report: the test player's place and `health`.
pub fn report_with(health health: option.Option(Int)) -> unit_report.Report {
  unit_report.Report(revision: 1, place: player_life_support.place(), health:)
}

/// The connection's step on the unit's `MapLost` at the monotonic time `ms`.
pub fn map_lost_at(
  state state: game_connection.State,
  address address: UnitAddress,
  ms ms: Int,
  report report: unit_report.Report,
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  let stamp = Now(monotonic_ms: ms, filetime: game_connection_support.filetime)
  game_connection_support.at(
    state:,
    ms:,
    event: OwnEvent(
      Woken(message: SentToCharacter(
        stamp:,
        from: address,
        message: character_message.MapLost(
          from: address,
          carried: unit_carried.Carried(
            move_seq: 0,
            report_seq: 0,
            unrelayed_logged: set.new(),
            sprint_setting: sprint_rule.sprint_setting,
            charges: ability_charges.new(),
            moving: False,
          ),
          report:,
        ),
      )),
    ),
  )
}

/// The connection's step on the answer `outcome` to the ask `taken` ends in, at `ms`.
pub fn answered_at(
  state state: game_connection.State,
  taken taken: step.ConnectionStep(exchange.Request),
  ms ms: Int,
  outcome outcome: step.Outcome(exchange.Answer),
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  game_connection_support.at(
    state:,
    ms:,
    event: OwnEvent(step.Answered(ask: ask.ask, outcome:)),
  )
}

/// The loss of the map of the unit at `address` at `ms`, and the answer to the save of its report:
/// the state and the step that follows.
pub fn saved_loss(
  state state: game_connection.State,
  address address: UnitAddress,
  ms ms: Int,
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  let #(state, saving) =
    map_lost_at(state:, address:, ms:, report: report_with(health: None))
  answered_at(
    state:,
    taken: saving,
    ms:,
    outcome: game_connection_support.place_saved(),
  )
}

/// How a loss of the map went: the player joined the map again as the unit at `address`, or the
/// step ended in what `taken` holds.
pub type Recovery {
  Rejoined(state: game_connection.State, address: UnitAddress)
  Ended(taken: step.ConnectionStep(exchange.Request))
}

/// The loss of the map of the unit at `address` at `ms`, the save of its report answered, and, if
/// the host joins the map again, the real map's answer to that join.
pub fn recovered(
  state state: game_connection.State,
  address address: UnitAddress,
  ms ms: Int,
) -> Recovery {
  let #(state, after) = saved_loss(state:, address:, ms:)
  case support.asked(after) {
    None -> Ended(taken: after)
    Some(_) -> {
      let assert map_message.Joined(address:, ..) as joined =
        game_connection_support.map_answer(after)
        as "the real map takes the player"
      let #(state, _) =
        answered_at(
          state:,
          taken: after,
          ms:,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(joined))),
        )
      Rejoined(state:, address:)
    }
  }
}
