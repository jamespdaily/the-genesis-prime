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

import genesis_prime/character/intent/character as intent_character
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/loot_vacuum.{LootVacuum}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as support
import support/game_connection_support
import support/map_loss_support
import support/unit_driver
import tools/owned_test

pub fn a_map_crash_rebuilds_a_player_from_the_last_saved_report_test() -> Nil {
  use <- owned_test.run(20_000)
  // The unit's last report holds health 0, which a join takes as a player that enters dead: it
  // shows the report's health reaches the join and not a full one.
  let report = map_loss_support.report_with(health: Some(0))
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let #(state, saving) =
    map_loss_support.map_lost_at(state:, address:, ms: 1000, report:)
  let assert Some(save) = support.asked(saving)
    as "the loss's report is saved first"
  let assert connection_exchange.AskStore(_) = save.request
    as "the save is a store ask"
  assert game_connection_support.written_ids(saving) == []
    && !support.stops(saving)
    as "the client is told nothing before the save is answered"
  let #(_, joining) =
    map_loss_support.answered_at(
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
  // minute of the last recovery ends the connection, which saves the held report once more
  // before its notice, whether the loss's own save landed or got no answer.
  let rows = [
    #("the loss's save landed", game_connection_support.place_saved()),
    #(
      "the loss's save got no answer",
      step.Answer(connection_exchange.FromStore(store.Unavailable)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, outcome) = row
    let state = game_connection_support.in_world()
    let address = game_connection_support.own_address()
    let #(state, address) =
      map_loss_support.recovered(state:, address:, ms: 1000)
    let #(state, address) =
      map_loss_support.recovered(state:, address:, ms: 2000)
    let #(state, address) =
      map_loss_support.recovered(state:, address:, ms: 3000)
    let report = map_loss_support.report_with(health: None)
    let #(state, saving) =
      map_loss_support.map_lost_at(state:, address:, ms: 4000, report:)
    let #(state, ending) =
      map_loss_support.answered_at(state:, taken: saving, ms: 4000, outcome:)
    assert !support.stops(ending)
      && game_connection_support.written_ids(ending) == []
      as { name <> ": the fourth loss within the minute saves first" }
    let assert Some(save) = support.asked(ending)
      as { name <> ": the end asks the save of the held report" }
    let assert connection_exchange.AskStore(store.Move(store.SavePlace(
      place:,
      ..,
    ))) = save.request
    assert place == report.place as { name <> ": at the held report's place" }
    let #(_, ended) =
      map_loss_support.answered_at(
        state:,
        taken: ending,
        ms: 4000,
        outcome: game_connection_support.place_saved(),
      )
    assert game_connection_support.disconnect(
        ended,
        game_connection_support.keyed(),
      )
      == LostUserServer
      as { name <> ": the client is told reason 8 once the place is saved" }
  })
}

pub fn a_rejoin_whose_save_got_no_answer_saves_the_place_in_the_new_stay_test() -> Nil {
  use <- owned_test.run(20_000)
  // The loss's save gets no answer: the player joins the place all the same, and the new
  // stay's periodic save (`place_save.save_period_ms`) writes it.
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let report = map_loss_support.report_with(health: None)
  let #(state, saving) =
    map_loss_support.map_lost_at(state:, address:, ms: 1000, report:)
  let #(state, joining) =
    map_loss_support.answered_at(
      state:,
      taken: saving,
      ms: 1000,
      outcome: step.Answer(connection_exchange.FromStore(store.Unavailable)),
    )
  let #(state, _) = map_loss_support.rejoined(state:, joining:, ms: 1000)
  let #(_, ticked) =
    game_connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 61_000,
    )
  let assert Some(save) = support.asked(ticked)
    as "the new stay's save timer saves the place"
  let assert connection_exchange.AskStore(store.Move(store.SavePlace(
    place:,
    save_sequence:,
    ..,
  ))) = save.request
  assert place == report.place as "the place the unit's last report held"
  assert save_sequence == 2 as "numbered after the save that got no answer"
}

pub fn a_stay_of_a_minute_after_a_recovery_restores_the_budget_test() -> Nil {
  use <- owned_test.run(20_000)
  let state = game_connection_support.in_world()
  let address = game_connection_support.own_address()
  let #(state, address) = map_loss_support.recovered(state:, address:, ms: 1000)
  let #(state, address) = map_loss_support.recovered(state:, address:, ms: 2000)
  let #(state, address) = map_loss_support.recovered(state:, address:, ms: 3000)
  // A loss 60 s after the last recovery began is a first one again: `recovered` asserts the
  // join.
  let #(_, _) = map_loss_support.recovered(state:, address:, ms: 63_000)
  Nil
}

pub fn unit_ends_when_the_rejoin_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  // A join that fails ends the connection as every other join does: the place is saved already.
  let outcomes = [
    step.Answer(
      connection_exchange.FromGame(
        exchange.FromMap(map_message.UnitFailedToStart(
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
    let #(state, joining) =
      map_loss_support.saved_loss(state:, address:, ms: 1000)
    let assert Some(_) = support.asked(joining)
      as "the saved loss is joined again"
    let #(_, ended) =
      map_loss_support.answered_at(state:, taken: joining, ms: 1000, outcome:)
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
  let #(state, joining) =
    map_loss_support.saved_loss(state:, address:, ms: 1000)
  let assert Some(_) = support.asked(joining)
    as "the saved loss is joined again"
  let #(_, ended) =
    map_loss_support.answered_at(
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

/// The client's messages told to a unit by the step `taken`.
fn told_to_a_unit(
  taken taken: step.ConnectionStep(exchange.Request),
) -> List(unit_message.LinkMessage) {
  let effects = case taken {
    step.Effects(effects:) -> effects
    step.EffectsThenAsk(effects:, ..) -> effects
  }
  list.filter_map(effects, fn(effect) {
    case effect {
      step.OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellUnit(
          told: unit_message.FromLinkTold(message:),
          ..,
        )),
        ..,
      )) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

/// The client's vacuum of its loot, which the unit forwards to the character.
fn read_a_loot_vacuum(
  state state: game_connection.State,
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  game_connection_support.read(
    state:,
    bytes: game_connection_support.world_message(
      message_id: loot_vacuum.message_id,
      body: bit_stream.must(LootVacuum, loot_vacuum.encode),
    ),
  )
}

pub fn a_map_crash_with_a_message_under_way_leaves_the_client_heard_test() -> Nil {
  use <- owned_test.run(20_000)
  let message = fn(seq) {
    [unit_message.Client(seq:, intent: intent_character.LootVacuum)]
  }
  let address = game_connection_support.own_address()
  // The unit stopped for its map's crash, and the connection takes the client's message before
  // the unit's `MapLost`: the message finds no unit to take it.
  let state =
    unit_driver.with_unit(
      state: game_connection_support.in_world(),
      change: fn(unit) { unit_entry.stopped(state: unit) },
    )
  let #(state, taken) = read_a_loot_vacuum(state:)
  assert told_to_a_unit(taken) == message(1)
  let #(state, joining) =
    map_loss_support.saved_loss(state:, address:, ms: 1000)
  let #(state, joined) =
    map_loss_support.answered_at(
      state:,
      taken: joining,
      ms: 1000,
      outcome: step.Answer(
        connection_exchange.FromGame(
          exchange.FromMap(game_connection_support.map_answer(joining)),
        ),
      ),
    )
  assert told_to_a_unit(joined) == message(1)
    as "the unit of the new map is told the message"
  let #(_, next) = read_a_loot_vacuum(state:)
  assert told_to_a_unit(next) == message(2)
    as "and the client's next message is taken"
}
