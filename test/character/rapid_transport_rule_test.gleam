//// How a rapid transport ends at the character (`character_rule`, the unit's `RapidTransport`
//// message): the credits check at the go, the charge, the move and every way the charge fails.
//// Expected values come from these places.
//// - `0x1404af1e0` (the fare) and `0x1404adfe0` (CanRapidTransport): the client prices the ride
////   and checks the distance, and reads no credit total in either; the unit has decided the node
////   and priced the ride at the press, so the character only pays what the `Ride` holds.
//// - The client's own cast check (`0x1403b1f40`, case 0x8b, with `CanAffordRapidTransport`
////   `0x1404adf20`) gives result 331 for a fare the player cannot pay, at the press and nowhere
////   after it, so a player short of the fare at the go is told 331 under the cast's client id and
////   Spell4 id, charged nothing and moved nowhere, with one line logged at the information level,
////   as a flight purchase logs. The refusal at the go is the server's choice (a marked guess), as
////   is the cooldown the unit has already started.
//// - The charge is the flight fare's (`character_ask.PayingFare`): the store is asked to set the
////   credits to the total after the fare, fenced by the credits held, and the answer writes the
////   new total with the currency frame (0x0919 `currency_changed`).
//// - The server's choices, each a marked guess: the fare is charged at the cast's last go, not at
////   its press; a dead rider is refused (the cast starts for the living, and the client's
////   tables give no rule for the dead); the move is an ordered one to the node's place with the
////   health the unit had, as a recall's is; a paused character hands the move back whole to the
////   unit, as any move is; a store that refuses the charge keeps the credits and moves nobody.
//// - A store that gives no answer ends the connection (`Lost`, reason 8): the charge may have
////   committed, and a charge is not asked again.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{
  EndedBeforeAnswer, JoinAt, LeavingMap, NoAnswerInTime, NotRunning, PayingFare,
  RapidTransport,
}
import genesis_prime/character/character_rule.{
  type Out, type Rules, AskMap, Ends, ToUnit,
}
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/game_connection_support as connection_support
import support/path_unlock_support as path_support
import support/place_support
import tools/owned_test

/// TaxiNode 195, a type 2 node of the fixture: the rapid transport's destination in these tests.
const node_id = 195

/// The fare of the ride: node 195 of tier 7 from 1000 units away in its own world
/// (`rapid_transport_test`'s row).
const fare = 38_170

/// The client's id of the transport cast, which the refusal of a last go it cannot pay answers.
const cast_id = 41

/// Spell4 82922, the transport spell the cast was of.
const transport_spell = 82_922

/// The health the unit had at the go.
const health_now = 777

/// The credits a player holds when the fare is not the point.
const plenty = 100_000

/// WorldLocation2 27040, the place of node 195.
fn node_place() -> Place {
  place_support.at(
    world_id: 1061,
    world_zone_id: 1843,
    x: 1650.125,
    y: -952.204345703125,
    z: 3746.7490234375,
  )
}

fn the_ride() -> rapid_transport.Ride {
  rapid_transport.Ride(node_id:, place: node_place(), fare:)
}

/// A medic of the world's start holding these credits.
fn holding(credits credits: Int) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 10)
  #(
    character.State(
      ..player.character,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: credits,
      ),
    ),
    rules,
  )
}

/// The rule's step on the go of the cast of the player's own unit.
fn arrived(
  state state: State,
  rules rules: Rules,
  alive alive: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.RapidTransport(
      from: state.unit,
      ride: the_ride(),
      client_cast_id: cast_id,
      spell4_id: transport_spell,
      health: health_now,
      alive:,
    ),
  )
}

/// The charge the go asks: the credits held and the credits after.
fn charge_of(outs outs: List(Out)) -> #(Int, Int) {
  let assert [
    store.Items(store.SetCurrency(currency_type_id:, held:, after:, ..)),
  ] = path_support.asked(outs:)
    as "the go asks the store to set the credits, once"
  assert currency_type_id == currency.credits_type as "the charge is in credits"
  #(held, after)
}

/// The store's answer that the credits are set to `total`.
fn saved_as(total total: Int) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(
      answer: store.ForItems(answer: store.CurrencySet(amount: total)),
    ),
  )
}

fn answered_with(
  answer answer: store.ItemsAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForItems(answer:)),
  )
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

/// The outs that end the connection.
fn ends(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      Ends(..) -> True
      _ -> False
    }
  })
}

fn the_move() -> character_message.Move {
  character_message.Move(
    place: node_place(),
    health: Some(health_now),
    told: None,
    kind: character_message.Ordered,
  )
}

pub fn rapid_transport_cannot_pay_at_completion_charges_and_moves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the credits, whether the rider lives, the level of the one line and its words, and
  // the results of the cast refusals the client is told: the short rider is refused with 331
  // (`ServiceTokens_InsufficentFunds`, `0x1403b1f40` case 0x8b, which the client's own press check
  // gives for a fare it counts unaffordable), the dead rider is told nothing.
  let rows = [
    #("one credit short of the fare", fare - 1, True, LogInfo, "credits", [331]),
    #("no credits at all", 0, True, LogInfo, "credits", [331]),
    #(
      "a dead rider with credits to spare",
      plenty,
      False,
      LogWarning,
      "dead",
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(who, credits, alive, level, words, told) = row
    let #(state, rules) = holding(credits:)
    let #(after, outs) = arrived(state:, rules:, alive:)
    assert after == state as { who <> ": nothing changes" }
    assert path_support.asked(outs:) == []
      as { who <> ": nothing is asked of the store, so nothing is charged" }
    assert moves(outs:) == [] as { who <> ": no move starts" }
    let refusals =
      connection_support.decoded(
        driver.link_frames(outs:),
        spell_cast_refused.message_id,
        spell_cast_refused.decode,
      )
    assert list.map(refusals, fn(refused) {
        cast_result.to_value(refused.result)
      })
      == told
      as { who <> ": the client is told the result of its cast" }
    assert list.all(refusals, fn(refused) {
      refused.client_cast_id == cast_id && refused.spell4_id == transport_spell
    })
      as {
        who <> ": the refusal names the client's cast and the transport spell"
      }
    assert list.length(driver.link_frames(outs:)) == list.length(told)
      as { who <> ": no other frame is written" }
    let assert [#(logged_level, line)] = driver.logs(outs:)
      as { who <> ": one line is logged" }
    assert logged_level == level
      as { who <> ": the line is logged at the level of its cause" }
    assert string.contains(line, "rapid transport")
      as { who <> ": the line says which go it was, it is: " <> line }
    assert string.contains(line, words)
      as { who <> ": the line names its cause, " <> words }
  })
  // The control: a player holding exactly the fare can pay it.
  let #(state, rules) = holding(credits: fare)
  let #(_, outs) = arrived(state:, rules:, alive: True)
  assert charge_of(outs:) == #(fare, 0)
    as "exactly the fare in credits is enough, and leaves none"
}

pub fn rapid_transport_fare_saved_sends_currency_and_moves_to_node_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(credits: plenty)
  let #(asked, outs) = arrived(state:, rules:, alive: True)
  assert charge_of(outs:) == #(plenty, plenty - fare)
    as "the ask is fenced by the credits held and takes the fare"
  assert asked.asking
    == Some(PayingFare(
      fare:,
      for: RapidTransport(place: node_place(), health: health_now),
    ))
    as "the character waits for the store's answer to the payment"
  assert moves(outs:) == [] as "no move starts before the store has saved"
  assert driver.link_frames(outs:) == []
    as "the client is told nothing before the store has saved"
  assert currency.credits(currencies: asked.currencies) == plenty
    as "the credits are kept until the store answers"
  // The store saved: the total is written to the client and the player is moved to the node's
  // place with the health the unit had.
  let #(done, outs) =
    driver.steps(state: asked, rules:, messages: [
      saved_as(total: plenty - fare),
    ])
  assert currency.credits(currencies: done.currencies) == plenty - fare
    as "the credits the store holds are the player's"
  let assert [changed] =
    connection_support.decoded(
      driver.link_frames(outs:),
      currency_changed.message_id,
      currency_changed.decode,
    )
    as "the answer writes the new total, once"
  assert changed.total == plenty - fare
    as "the total written is the credits left"
  assert driver.written_ids(outs:) == [currency_changed.message_id]
    as "a spend writes the total and no notice of a gain"
  let join = JoinAt(place: node_place(), health: Some(health_now), told: None)
  assert moves(outs:)
    == [
      AskMap(
        message: map_message.Leave(unit: state.unit),
        kind: LeavingMap(then: join),
      ),
    ]
    as "the map is asked to take the player out, to join at the node's place with the health held"
  assert done.asking == Some(LeavingMap(then: join))
    as "the character waits for the map's answer to the leave"
  assert driver.logs(outs:) == []
    as "a ride that moved is no gap: nothing is logged"
}

pub fn rapid_transport_store_refusal_keeps_credits_and_no_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(
      "a store that saved nothing",
      store.ItemsNotSaved,
      LogWarning,
      "later login",
    ),
    #(
      "a store that refused by a constraint",
      store.SaveRefused(constraint: "a_check"),
      LogError,
      "a_check",
    ),
  ]
  list.each(rows, fn(row) {
    let #(who, answer, level, words) = row
    let #(state, rules) = holding(credits: plenty)
    let #(asked, _) = arrived(state:, rules:, alive: True)
    let #(after, outs) =
      driver.steps(state: asked, rules:, messages: [answered_with(answer:)])
    assert currency.credits(currencies: after.currencies) == plenty
      as { who <> ": the credits are kept" }
    assert after.asking == None as { who <> ": the ask is over" }
    assert moves(outs:) == [] as { who <> ": no move starts" }
    assert driver.link_frames(outs:) == []
      as { who <> ": the client is told nothing" }
    let assert [#(logged_level, line)] = driver.logs(outs:)
      as { who <> ": one line is logged" }
    assert logged_level == level
      as { who <> ": the line is logged at the level of its cause" }
    assert string.contains(line, "rapid transport fare of 38170")
      as { who <> ": the line names the payment, it is: " <> line }
    assert string.contains(line, words)
      as { who <> ": the line names its cause, " <> words }
  })
}

pub fn rapid_transport_store_no_answer_ends_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(
      "the store unavailable",
      character_ask.Answered(answer: store.Unavailable),
      "the store is unavailable",
    ),
    #("the store not running", NotRunning, "the store was not running"),
    #(
      "the store ended before it answered",
      EndedBeforeAnswer,
      "the store ended before it answered",
    ),
    #("no answer in time", NoAnswerInTime, "the store gave no answer in time"),
  ]
  list.each(rows, fn(row) {
    let #(who, outcome, cause) = row
    let #(state, rules) = holding(credits: plenty)
    let #(asked, _) = arrived(state:, rules:, alive: True)
    let #(after, outs) =
      driver.steps(state: asked, rules:, messages: [
        character_message.Answered(outcome:),
      ])
    assert currency.credits(currencies: after.currencies) == plenty
      as { who <> ": the credits are not taken before the store says so" }
    assert moves(outs:) == [] as { who <> ": no move starts" }
    let assert [Ends(level: LogError, text:)] = ends(outs:)
      as { who <> ": the connection ends with one error line" }
    assert string.contains(
      text,
      "the payment of the rapid transport fare of 38170",
    )
      as { who <> ": the line names the payment, it is: " <> text }
    assert string.contains(text, cause)
      as { who <> ": the line says what went wrong, " <> cause }
  })
}

pub fn rapid_transport_paused_character_move_is_handed_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(credits: plenty)
  let paused = character.State(..state, paused: True)
  let #(asked, _) = arrived(state: paused, rules:, alive: True)
  let #(done, outs) =
    driver.steps(state: asked, rules:, messages: [
      saved_as(total: plenty - fare),
    ])
  assert currency.credits(currencies: done.currencies) == plenty - fare
    as "the charge is taken as for any player: the credits are the store's"
  assert moves(outs:)
    == [
      ToUnit(unit_message.DepartureHeld(from: state.address, move: the_move())),
    ]
    as "a paused character hands the move back as an ordered one: the unit sends it again as it was"
  assert done.asking == None
    as "no map leave is asked: the unit sends the move again after the resume"
}
