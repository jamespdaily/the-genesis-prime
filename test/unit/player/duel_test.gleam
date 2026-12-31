//// The unit's side of a duel (genesis_prime/unit/player/duel), taken as the unit's rule takes
//// it: what the map is told of a player's challenge and answers, and what a condition reads.
//// Expected values come from these places.
//// - `opcode.0xec`: the message has no body, so the opponent is the player's target.
//// - `enum.DuelFailure`: 3 is the asker in combat and 4 the target, so the two flags the map is
////   told are not alike.
//// - `Prerequisite.prerequisiteTypeId.204`: a condition of type 204 passes for a player in a
////   duel. The client sets its duel at 0x895 and clears it at 0x894 when the result names it
////   (`opcode.0x895`, `opcode.0x894`).
//// - `opcode.0xe8` and `opcode.0xea`: the yes and the give-up have no body. A yes less than
////   1,000 ms after another player's question is dropped, this server's marked guess.

import genesis_prime/data/message/client_request
import genesis_prime/data/message/duel_accept.{DuelAccept}
import genesis_prime/data/message/duel_asked
import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_forfeit.{DuelForfeit}
import genesis_prime/data/message/duel_request.{DuelRequest}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/quest/prerequisite.{Subject}
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/out
import genesis_prime/unit/player/prerequisite_player
import genesis_prime/unit/sight/shown.{ShownPlayer}
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import shared/quest/prerequisite_support
import support/game_connection_support
import support/message_support
import support/path_change_support
import support/player_state_support
import tools/owned_test

/// The unit of the player the asker targets.
const them = 7001

pub fn a_challenge_tells_the_map_who_is_in_combat_test() -> Nil {
  use <- owned_test.run(10_000)
  let calm =
    unit_state.State(
      ..unit_take_support.entered(),
      shown: dict.from_list([
        #(them, ShownPlayer(state: player_state_support.a_player())),
      ]),
      held_target: Some(them),
    )
  let fighting =
    unit_take_support.take(
      state: calm,
      input: unit_input.Sent(
        address: calm.address,
        sent: exchange.SentByFoe(fight: strike_tell.Threatened(
          unit_id: 9,
          life: 3,
        )),
      ),
    ).0
  let at_a_fighter =
    unit_state.State(
      ..calm,
      shown: shown.with_in_combat(
        picture: calm.shown,
        unit_id: them,
        in_combat: True,
      ),
    )
  list.each(
    [
      #(calm, Some(them), False, False, "neither fights"),
      #(fighting, Some(them), True, False, "the asker fights"),
      #(at_a_fighter, Some(them), False, True, "the target fights"),
      #(
        unit_state.State(..calm, held_target: None),
        None,
        False,
        False,
        "no target",
      ),
    ],
    fn(row) {
      let #(state, target, in_combat, target_in_combat, why) = row
      let #(_, outs) =
        unit_take_support.take(
          state:,
          input: unit_input.Intended(
            intent: of_duel(duel_asked.DuelRequest(message: DuelRequest)),
          ),
        )
      assert outs
        == told_to_the_map(map_message.DuelAsked(
          from: state.address,
          target:,
          in_combat:,
          target_in_combat:,
        ))
        as why
    },
  )
}

/// The unit after the map's news of a duel, taken at `at_ms` of its clock.
fn heard(
  state: unit_state.State,
  news: map_message.DuelNews,
  at_ms: Int,
) -> unit_state.State {
  unit_take_support.take_at(
    state:,
    input: unit_input.Sent(
      address: state.address,
      sent: exchange.SentByMap(map_message.Duel(news:)),
    ),
    monotonic_ms: at_ms,
  ).0
}

/// The unit's intent for what the client asks of a duel.
fn of_duel(asked: duel_asked.DuelAsked) -> intent_unit.Intent {
  intent_unit.Asked(request: client_request.Duel(asked:))
}

/// What the unit does with the client's intent at `at_ms`.
fn intends(
  state: unit_state.State,
  intent: intent_unit.Intent,
  at_ms: Int,
) -> List(out.Out) {
  unit_take_support.take_at(
    state:,
    input: unit_input.Intended(intent:),
    monotonic_ms: at_ms,
  ).1
}

fn told_to_the_map(told: map_message.Told) -> List(out.Out) {
  [
    out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told:))),
  ]
}

pub fn a_player_in_a_duel_passes_a_type_204_condition_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = unit_take_support.entered()
  let own = entered.unit_id
  let condition = prerequisite_support.single(id: 1, condition: #(204, 1, 0, 0))
  let verdict = fn(state) {
    prerequisite.check(
      condition,
      subject: Subject(
        ..prerequisite_support.holding(held: [], second_unit: None),
        checker: Some(prerequisite_player.checker_of(entered: state)),
      ),
    )
  }
  assert verdict(entered) == prerequisite.Fails

  let counting =
    heard(
      entered,
      map_message.DuelCountsDown(
        challenger_unit_id: them,
        opponent_unit_id: own,
      ),
      -9000,
    )
  assert verdict(counting) == prerequisite.Fails as "not in the countdown"

  let started =
    heard(
      counting,
      map_message.DuelStarted(challenger_unit_id: them, opponent_unit_id: own),
      -4000,
    )
  assert verdict(started) == prerequisite.Passes
  assert started.duel_opponent == Some(them) as "asked by the other"
  let asked =
    heard(
      entered,
      map_message.DuelStarted(challenger_unit_id: own, opponent_unit_id: them),
      -4000,
    )
  assert asked.duel_opponent == Some(them) as "asked by this player"
  assert intends(
      started,
      of_duel(duel_asked.DuelForfeit(message: DuelForfeit)),
      -3000,
    )
    == told_to_the_map(map_message.DuelForfeited(from: started.address))

  let assert [out.Log(level: LogDebug, ..)] =
    intends(
      entered,
      of_duel(duel_asked.DuelForfeit(message: DuelForfeit)),
      -9000,
    )
    as "a give-up with no duel"

  // An onlooker's result names two others.
  let watched =
    heard(
      started,
      map_message.DuelEnded(
        winner_unit_id: 8001,
        loser_unit_id: 8002,
        reason: duel_end_reason.Forfeit,
      ),
      -2000,
    )
  assert verdict(watched) == prerequisite.Passes as "another pair's duel"

  list.each([#(them, own), #(own, them)], fn(row) {
    let #(winner_unit_id, loser_unit_id) = row
    let over =
      heard(
        started,
        map_message.DuelEnded(
          winner_unit_id:,
          loser_unit_id:,
          reason: duel_end_reason.Forfeit,
        ),
        -1000,
      )
    assert verdict(over) == prerequisite.Fails
    let assert [out.Log(level: LogDebug, ..)] =
      intends(over, of_duel(duel_asked.DuelForfeit(message: DuelForfeit)), -900)
  })
}

pub fn a_yes_right_after_another_players_question_starts_no_duel_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = unit_take_support.entered()
  let own = entered.unit_id
  let question = fn(challenger_unit_id) {
    map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id: own)
  }
  let yes = fn(state: unit_state.State, at_ms) {
    intends(state, of_duel(duel_asked.DuelAccept(message: DuelAccept)), at_ms)
  }
  let told = fn(challenger_unit_id) {
    told_to_the_map(map_message.DuelAccepted(
      from: entered.address,
      challenger_unit_id:,
    ))
  }
  let ended = fn(state, challenger_unit_id, at_ms) {
    heard(
      state,
      map_message.DuelEnded(
        winner_unit_id: own,
        loser_unit_id: challenger_unit_id,
        reason: duel_end_reason.Cancelled,
      ),
      at_ms,
    )
  }
  // The unit's clock reads below zero here, as a node's monotonic time does.
  let first = heard(entered, question(5001), -10_000)
  assert yes(first, -10_000) == told(5001) as "at once after a first question"

  let over = ended(first, 5001, -5000)
  let second = heard(over, question(6001), -4900)
  let assert [out.Log(level: LogDebug, ..)] = yes(second, -4001)
    as "999 ms after the end of another player's question"
  assert yes(second, -4000) == told(6001) as "1,000 ms after it"

  let late = heard(over, question(6001), -2000)
  assert yes(late, -2000) == told(6001)
    as "the first challenge ended long ago: a yes at once is taken"

  let assert [out.Log(level: LogDebug, ..)] = yes(entered, -20_000)
    as "a yes with no question"

  let again = heard(over, question(5001), -4900)
  assert yes(again, -4900) == told(5001) as "the same player asked again"
}

/// The message ids and bodies the unit writes.
fn written(outs: List(out.Out)) -> List(#(Int, BitArray)) {
  list.map(path_change_support.written(outs:), fn(frame) {
    #(frame.message_id, frame.body)
  })
}

fn flags(unit_id: Int, flagged: Int) -> #(Int, BitArray) {
  #(0x08BD, message_support.packed([#(32, unit_id), #(3, flagged)]))
}

/// The unit's writes of the map's news, and the unit after it.
fn told(
  state: unit_state.State,
  news: map_message.DuelNews,
) -> #(unit_state.State, List(Int), List(#(Int, BitArray))) {
  let #(after, outs) =
    unit_take_support.take(
      state:,
      input: unit_input.Sent(
        address: state.address,
        sent: exchange.SentByMap(map_message.Duel(news:)),
      ),
    )
  let writes = written(outs)
  #(after, list.map(writes, fn(write) { write.0 }), writes)
}

/// The client refuses an attack on its opponent until it holds both as PvP flagged
/// (`0x1403b4560.in_duel`), so both flags go before the start (0x895) and the true ones, 0
/// here, after the end (0x894), to the two alone. The opponent's 0x262 carries its true
/// flags, so it is flagged again when it comes back into sight.
pub fn the_flags_come_before_the_start_and_go_after_the_end_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = unit_take_support.entered()
  let own = entered.unit_id
  let other = game_connection_support.another_unit()
  let them = other.unit_id
  let appears = fn(state, generation) {
    let #(after, outs) =
      unit_take_support.take(
        state:,
        input: unit_input.Sent(
          address: entered.address,
          sent: exchange.SentByPeer(news: PeerNews(
            unit_id: them,
            news: game_connection_support.appeared(unit: other, generation:),
          )),
        ),
      )
    #(after, written(outs))
  }
  let #(seeing, shown) = appears(entered, generation.first())
  assert list.map(shown, fn(write) { write.0 }) == [0x0262]
    as "no flag before a duel"

  let #(started, ids, writes) =
    told(
      seeing,
      map_message.DuelStarted(challenger_unit_id: them, opponent_unit_id: own),
    )
  assert list.take(writes, 2) == [flags(own, 1), flags(them, 1)]
  assert ids == [0x08BD, 0x08BD, 0x0895, 0x089A] as "then the start and combat"

  // Out of sight and back.
  let #(gone, _) =
    unit_take_support.take(
      state: started,
      input: unit_input.Sent(
        address: entered.address,
        sent: exchange.SentByMap(map_message.PlayerUnseen(
          unit_id: them,
          generation: generation.first(),
        )),
      ),
    )
  let #(_, shown) =
    appears(gone, generation.after(generation: generation.first()))
  assert list.map(shown, fn(write) { write.0 }) == [0x0262, 0x08BD]
  assert list.last(shown) == Ok(flags(them, 1))

  let over = fn(winner_unit_id, loser_unit_id) {
    map_message.DuelEnded(
      winner_unit_id:,
      loser_unit_id:,
      reason: duel_end_reason.Defeated,
    )
  }
  let #(_, ids, _) = told(started, over(8001, 8002))
  assert ids == [0x0894] as "another pair's result changes no flag"
  let #(ended, ids, writes) = told(started, over(them, own))
  assert ids == [0x0894, 0x08BD, 0x08BD, 0x089A]
  assert list.take(list.drop(writes, 1), 2) == [flags(own, 0), flags(them, 0)]
  let #(gone, _) =
    unit_take_support.take(
      state: ended,
      input: unit_input.Sent(
        address: entered.address,
        sent: exchange.SentByMap(map_message.PlayerUnseen(
          unit_id: them,
          generation: generation.first(),
        )),
      ),
    )
  let #(_, shown) =
    appears(gone, generation.after(generation: generation.first()))
  assert list.map(shown, fn(write) { write.0 }) == [0x0262]
    as "no flag after the duel"
}
