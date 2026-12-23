//// A game connection through a swap, stepped by the test with no service: what it asks, tells
//// and writes as the deliveries and answers reach it, and the entitlement the trade window
//// waits for. The connection's player is "Ab Cd", which invites the player it shows with the
//// unit id 102, so it is the initiator. Expected values come from these places.
//// - `P2PTrading.P2PTradeResultCode`: 11 FinishedSuccess, with the end flag (`opcode.0x196`).
////   [client]
//// - `trading.lua` line 350: the window offers to trade only while the account holds the
////   entitlement EconomyParticipation (15). [client]
//// - The server's own design: the store ask is made in the step that takes the `Go`, `Done`
////   is told before anything is written, and no answer ends the connection with reason 8.
////   [repo]

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/account_entitlements
import genesis_prime/data/message/disconnect_reason
import genesis_prime/data/message/held_entitlement.{HeldEntitlement}
import genesis_prime/data/message/trade_result
import genesis_prime/platform/socket/exchange.{
  AskGame, AskStore, FromGame, FromStore,
} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, type Outcome, ConnectionId, Effects, OwnEffect, OwnEvent,
  Woken,
}
import genesis_prime/platform/store/store.{type TradeSwap, TradeSide, TradeSwap}
import genesis_prime/platform/trades/trades_rule.{
  type Delivery, type InviteRef, type ReadyAnswer,
}
import genesis_prime/unit/exchange.{type Answer, type Request, FromTrades}
import gleam/list
import map/map_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/trade_table_support as table
import tools/owned_test

/// The connection with an open trade: its invite accepted.
fn open() -> #(game_connection.State, InviteRef) {
  let state =
    table.seeing(
      support.in_world(),
      number: 1,
      other: 2,
      address: map_support.address(number: 2),
    )
  let #(state, taken) =
    support.read(
      state:,
      bytes: support.keyed_world_message(message_id: 0x0192, body: <<
        table.unit_id(2):32-little,
      >>),
    )
  let assert [invite] =
    list.filter_map(told(taken), fn(command) {
      case command {
        trades_rule.Inviting(invite:) -> Ok(invite)
        _ -> Error(Nil)
      }
    })
    as "the service is told of the invite"
  let #(state, _) =
    delivered(
      state,
      trades_rule.Resulted(invite, trades_rule.PlayerAcceptedInvite),
    )
  #(state, invite)
}

fn delivered(
  state: game_connection.State,
  delivery: Delivery,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.feed(state:, event: OwnEvent(Woken(exchange.SentByTrades(delivery:))))
}

/// What the step tells the trades service, in order.
fn told(taken: ConnectionStep(Request)) -> List(trades_rule.Command) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.TellWatched(
        request: AskGame(exchange.TellTrades(message:)),
        ..,
      )) -> Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

fn answered(
  state: game_connection.State,
  taken: ConnectionStep(Request),
  answer: ReadyAnswer,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.answer(
    state:,
    taken:,
    outcome: step.Answer(FromGame(FromTrades(trades_rule.Answered(answer:)))),
  )
}

/// The other side gives 50 credits for nothing, so the swap changes the purse.
fn swap(trader: trades_rule.Trader) -> TradeSwap {
  let side = fn(account_id, character_id, held, given) {
    TradeSide(
      account_id:,
      character_id:,
      session_epoch: trader.session_epoch,
      credits_held: held,
      credits_given: given,
      most_credits: trader.most_credits,
      gives: [],
    )
  }
  TradeSwap(
    inviter: side(trader.account_id, trader.character_id, trader.credits, 0),
    invited: side(store.AccountId(8), store.character_id(number: 43), 50, 50),
  )
}

/// The connection with its `Ready` asked, and the trader it named.
fn asked_ready() -> #(
  game_connection.State,
  ConnectionStep(Request),
  InviteRef,
  trades_rule.Trader,
) {
  let #(state, invite) = open()
  let #(state, taken) = delivered(state, trades_rule.Settle(invite, 1))
  let assert AskGame(exchange.AskTrades(message:)) = support.ask_request(taken)
    as "the Settle makes the connection ask"
  let assert trades_rule.Message(
    ConnectionId(1),
    trades_rule.Ready(invite: named, attempt: 1, trader:, ..),
  ) = message
  assert named == invite
  #(state, taken, invite, trader)
}

pub fn the_ready_of_the_inviter_is_answered_with_go_and_asks_the_store_in_that_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, taken, invite, trader) = asked_ready()
  assert support.written(taken:) == []
  let swap = swap(trader)
  let #(state, taken) =
    answered(
      state,
      taken,
      trades_rule.Go(swap:, settle_by_ms: 1_000_000_000_000),
    )
  // Nothing is written or told before the store is asked.
  assert support.ask_request(taken)
    == AskStore(store.Items(store.SwapTrade(swap:)))
  assert support.written(taken:) == []
  assert told(taken) == []

  let #(_, taken) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromStore(store.ForItems(store.ItemsSaved))),
    )
  assert told(taken)
    == [trades_rule.Done(invite:, attempt: 1, outcome: trades_rule.SwapSaved)]
  // `Done` is told before the first frame.
  let before_done =
    list.take_while(rule_support.effects_of(taken), fn(effect) {
      case effect {
        OwnEffect(step.TellWatched(..)) -> False
        _ -> True
      }
    })
  assert rule_support.written_frames(Effects(before_done)) == []
  assert support.decoded(
      support.written(taken:),
      trade_result.message_id,
      trade_result.decode,
    )
    == [trade_result.TradeResult(result: 11, ended: 1)]
}

/// A connection that ends while it holds a player saves the place first, and writes 0x036A once
/// the save is answered.
fn ends_once_the_place_is_saved(
  state: game_connection.State,
  taken: ConnectionStep(Request),
) -> Nil {
  let #(_, taken) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromStore(store.ForMove(store.PlaceSaved))),
    )
  assert support.disconnect(taken:, cipher: support.keyed())
    == disconnect_reason.LostUserServer
}

pub fn a_side_with_an_unknown_outcome_disconnects_test() -> Nil {
  use <- owned_test.run(60_000)
  // The invited player's `Ready` answered Unknown, and a `Ready` with no answer.
  let ready_ends: List(Outcome(Answer)) = [
    step.Answer(
      FromGame(FromTrades(trades_rule.Answered(answer: trades_rule.Unknown))),
    ),
    step.NoAnswerInTime,
    step.EndedBeforeAnswer,
  ]
  list.each(ready_ends, fn(outcome) {
    let #(state, taken, _, _) = asked_ready()
    let #(state, taken) = support.answer(state:, taken:, outcome:)
    ends_once_the_place_is_saved(state, taken)
  })
  // The inviter's store ask with no answer: the service is told first.
  list.each([step.NoAnswerInTime, step.EndedBeforeAnswer], fn(outcome) {
    let #(state, taken, invite, trader) = asked_ready()
    let #(state, taken) =
      answered(
        state,
        taken,
        trades_rule.Go(swap: swap(trader), settle_by_ms: 1_000_000_000_000),
      )
    let #(state, taken) = support.answer(state:, taken:, outcome:)
    assert told(taken)
      == [
        trades_rule.Done(invite:, attempt: 1, outcome: trades_rule.SwapUnknown),
      ]
    ends_once_the_place_is_saved(state, taken)
  })
}

pub fn the_account_is_sent_economy_participation_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, taken) = support.listed([support.world_character()])
  let assert [sent] =
    support.decoded(
      support.written(taken:),
      account_entitlements.message_id,
      account_entitlements.decode,
    )
    as "the character list is told the account's entitlements"
  assert list.contains(
    sent.entitlements,
    HeldEntitlement(entitlement_id: 15, count: 1),
  )
}
