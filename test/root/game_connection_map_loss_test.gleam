//// What the host does when its player's unit reports that the map was lost (layer: the host's
//// rule with the messages a unit sends it; no process): it saves the unit's last report and
//// joins the player to the map again at that place, so the client stays connected, and it ends
//// the connection with reason 8 once the recoveries of a short time are used up or a join of the
//// recovery fails. The unit's own message is `unit_process_test`'s, the character's rule is
//// `character_rule_test`'s. Expected values come from these places.
//// - The failure table of the game connection (`connection/world`): a map that crashes is a
////   recovery, a world's restart is reason 8, and a join that fails ends the connection with
////   reason 8 as every other join does.
//// - The budget is this project's guess: 3 recoveries, restarting once 60 s have passed since the
////   last recovery began.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{Now, OwnEvent, Woken}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{FromMap, SentToCharacter}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test
import unit/life/player_life_support

/// The unit's last report: the test player's place and `health`.
fn report_with(health health: option.Option(Int)) -> unit_report.Report {
  unit_report.Report(revision: 1, place: player_life_support.place(), health:)
}

/// The connection's step on the unit's `MapLost` at the monotonic time `ms`.
fn map_lost_at(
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
            moving: False,
          ),
          report:,
        ),
      )),
    ),
  )
}

/// The connection's step on the answer `outcome` to the ask `taken` ends in, at `ms`.
fn answered_at(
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

/// How a loss of the map went: the player joined the map again as the unit at `address`, or the
/// step ended in what `taken` holds.
type Recovery {
  Rejoined(state: game_connection.State, address: UnitAddress)
  Ended(taken: step.ConnectionStep(exchange.Request))
}

/// The loss of the map of the unit at `address` at `ms`, the save of its report answered, and, if
/// the host joins the map again, the real map's answer to that join.
fn recovered(
  state state: game_connection.State,
  address address: UnitAddress,
  ms ms: Int,
) -> Recovery {
  let #(state, saving) =
    map_lost_at(state:, address:, ms:, report: report_with(health: None))
  let assert Some(_) = support.asked(saving)
    as "the loss is saved before anything else"
  let #(state, after) =
    answered_at(
      state:,
      taken: saving,
      ms:,
      outcome: game_connection_support.place_saved(),
    )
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

pub fn a_map_crash_rebuilds_a_player_from_the_last_saved_report_test() -> Nil {
  use <- owned_test.run(20_000)
  // The unit's last report holds health 0, which a join takes as a player that enters dead: it
  // shows the report's health reaches the join and not a full one.
  let report = report_with(health: Some(0))
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let #(state, saving) = map_lost_at(state:, address:, ms: 1000, report:)
  let assert Some(save) = support.asked(saving)
    as "the loss's report is saved first"
  let assert connection_exchange.AskStore(_) = save.request
    as "the save is a store ask"
  assert game_connection_support.written_ids(saving) == []
    && !support.stops(saving)
    as "the client is told nothing before the save is answered"
  let #(_, joining) =
    answered_at(
      state:,
      taken: saving,
      ms: 1000,
      outcome: game_connection_support.place_saved(),
    )
  let assert Some(join) = support.asked(joining)
    as "the saved loss goes on to a join, not an end"
  let assert connection_exchange.AskGame(exchange.AskMap(
    message: map_message.Join(place:, alive:, ..),
    ..,
  )) = join.request
    as "the ask is a join of the player's map"
  assert place == report.place
    as "the player is joined at the place of the unit's last report"
  assert !alive
    as "the player is joined with the health of the unit's last report"
}

pub fn a_player_whose_map_keeps_crashing_ends_with_reason_8_after_the_budget_test() -> Nil {
  use <- owned_test.run(20_000)
  // 3 recoveries are given in a minute, each answered by a new join; the 4th loss within the
  // minute of the last recovery ends the connection, after its save.
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 1000)
    as "the first loss is recovered"
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 2000)
    as "the second loss is recovered"
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 3000)
    as "the third loss is recovered"
  let assert Ended(taken:) = recovered(state:, address:, ms: 4000)
    as "the fourth loss within the minute is not"
  assert game_connection_support.disconnect(
      taken,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the client is told reason 8 once the place is saved"
}

pub fn a_stay_of_a_minute_after_a_recovery_restores_the_budget_test() -> Nil {
  use <- owned_test.run(20_000)
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 1000)
    as "the first loss is recovered"
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 2000)
    as "the second loss is recovered"
  let assert Rejoined(state:, address:) = recovered(state:, address:, ms: 3000)
    as "the third loss is recovered"
  let assert Rejoined(..) = recovered(state:, address:, ms: 63_000)
    as "a loss 60 s after the last recovery began is a first one again"
  Nil
}

pub fn unit_ends_when_the_rejoin_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  // A join that fails ends the connection as every other join does: the place is saved already.
  let outcomes = [
    step.Answer(
      connection_exchange.FromGame(
        FromMap(map_message.UnitFailedToStart(
          reason: "the unit supervisor is down",
        )),
      ),
    ),
    step.NotRunning,
    step.NoAnswerInTime,
  ]
  list.each(outcomes, fn(outcome) {
    let state = game_connection_support.in_world()
    let address = game_connection_support.own_address()
    let #(state, saving) =
      map_lost_at(state:, address:, ms: 1000, report: report_with(health: None))
    let #(state, joining) =
      answered_at(
        state:,
        taken: saving,
        ms: 1000,
        outcome: game_connection_support.place_saved(),
      )
    let assert Some(_) = support.asked(joining)
      as "the saved loss is joined again"
    let #(_, ended) = answered_at(state:, taken: joining, ms: 1000, outcome:)
    assert game_connection_support.disconnect(
        ended,
        game_connection_support.keyed(),
      )
      == LostUserServer
      as "a recovery join that fails ends the connection with reason 8"
  })
}

pub fn a_map_killed_during_a_rejoin_ends_the_connection_with_reason_8_test() -> Nil {
  use <- owned_test.run(20_000)
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let #(state, saving) =
    map_lost_at(state:, address:, ms: 1000, report: report_with(health: None))
  let #(state, joining) =
    answered_at(
      state:,
      taken: saving,
      ms: 1000,
      outcome: game_connection_support.place_saved(),
    )
  let assert Some(_) = support.asked(joining)
    as "the saved loss is joined again"
  let #(_, ended) =
    answered_at(
      state:,
      taken: joining,
      ms: 1000,
      outcome: step.EndedBeforeAnswer,
    )
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the map ended before its answer to the join: the connection ends with reason 8"
}
