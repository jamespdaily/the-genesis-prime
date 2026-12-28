//// The character's side of a trade with another player.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, AskBy, AsksReady, Ends, Log, Traded,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{
  AsCarried, AsFrame, AsLine, AsNothing,
}
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/data/message/trade_asked.{type TradeAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{None, Some}

/// The answer to an ask of this feature (`character_ask.TradeReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.TradeReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadSwap(invite:, attempt:, swap:, answer:) ->
      swap_answered(state:, rules:, now:, invite:, attempt:, swap:, answer:)
    character_ask.ReadTrades(delivery:) ->
      trade_delivered(state:, rules:, now:, delivery:)
  }
}

/// The store's answer to the swap this side asked for, or `Error(Nil)` when none says what
/// became of it: the trade feature tells the service and, for a swap that was stored, moves what
/// the character holds.
pub fn swap_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  invite invite: trades_rule.InviteRef,
  attempt attempt: Int,
  swap swap: store.TradeSwap,
  answer answer: Result(store.ItemsAnswer, Nil),
) -> #(State, List(Out)) {
  let #(outcome, lines) = case answer {
    Ok(store.ItemsSaved) -> #(trades_rule.SwapSaved, [])
    Ok(store.ItemsNotSaved) -> #(trades_rule.SwapNotSaved, [])
    Ok(store.SaveRefused(constraint:)) -> #(trades_rule.SwapNotSaved, [
      Log(level: LogError, text: "the swap broke " <> constraint),
    ])
    Error(Nil) -> #(trades_rule.SwapUnknown, [])
    Ok(store.ItemMade(..))
    | Ok(store.StacksMade(..))
    | Ok(store.Bought(..))
    | Ok(store.Sold(..))
    | Ok(store.TurnedIn(..))
    | Ok(store.DailyLoginClaimed(..))
    | Ok(store.DailyLoginAlreadyClaimed(..))
    | Ok(store.RewardTrackClaimed(..))
    | Ok(store.RewardTrackAlreadyClaimed(..))
    | Ok(store.CurrencySet(..)) -> panic as "a swap is answered saved or not"
  }
  let #(state, outs) =
    trade_answered(
      state:,
      now:,
      decided: trade.swap_stored(
        trade: state.trade,
        holdings: trade_holdings(state:, rules:),
        invite:,
        attempt:,
        swap:,
        outcome:,
        now:,
      ),
    )
  #(state, list.append(lines, outs))
}

/// What the trade feature reads of this character beside the facts the unit read: its unit, its
/// character id, the size of its hit circle and the characters it ignores. No character of this
/// server is ever on a taxi or a vehicle: the flight purchase states that gap
/// (genesis_prime/character/flight_purchase), and a mount is not read.
fn trade_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> trade.Player {
  trade.Player(
    connection: rules.connection,
    unit: state.unit,
    character_id: store.character_id_number(id: state.character_id),
    facts:,
    riding: False,
    hit_radius: hit_radius.of_playing(
      tables: rules.tables,
      race_id: state.loaded.race_id,
    ),
    ignored: character_step.ignored_characters(state:),
    faction_id: state.loaded.faction_id,
  )
}

/// What the trade feature reads of what the character holds.
pub fn trade_holdings(
  state state: State,
  rules rules: Rules,
) -> trade.Holdings {
  trade.Holdings(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    items: state.items,
    credits: currency.credits(currencies: state.currencies),
    tables: rules.tables,
    allowed: character_step.allowances_of(state:, rules:),
  )
}

/// The trade feature's new state and what it decided, as outs in the order made.
pub fn trade_decided(
  state state: State,
  decided decided: #(trade.State, List(trade.Effect)),
) -> #(State, List(Out)) {
  let #(trade, effects) = decided
  let #(logs, frames, carried) = trade_outs(effects:)
  let #(state, written) =
    character_step.writing(state: State(..state, trade:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// A delivery of the trades service, the answer to a `Ready` among them.
pub fn trade_delivered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  delivery delivery: trades_rule.Delivery,
) -> #(State, List(Out)) {
  trade_answered(
    state:,
    now:,
    decided: trade.delivered(
      trade: state.trade,
      unit: state.unit,
      holdings: trade_holdings(state:, rules:),
      delivery:,
      now:,
    ),
  )
}

/// A trade step after a `Ready` or a store ask, which may ask or may have moved items and
/// credits: the character holds what the step says, the unit gets the items with the step's
/// frames before them, and what the change opens is counted.
fn trade_answered(
  state state: State,
  now now: Now,
  decided decided: #(trade.State, List(trade.Effect)),
) -> #(State, List(Out)) {
  let #(trade, effects) = decided
  let #(asking, held) =
    list.fold(effects, #(state.asking, None), fn(done, effect) {
      let #(asking, held) = done
      case effect {
        trade.AskReady(..) -> #(Some(character_ask.Readying), held)
        trade.AskSwap(invite:, attempt:, swap:, ..) -> #(
          Some(character_ask.Swapping(invite:, attempt:, swap:)),
          held,
        )
        trade.Holds(items:, credits:) -> #(asking, Some(#(items, credits)))
        trade.Log(..) | trade.Send(..) | trade.Shell(..) | trade.Ends(..) ->
          done
      }
    })
  let state = State(..state, asking:)
  case held {
    None -> trade_decided(state:, decided:)
    Some(#(items, credits)) -> {
      let #(logs, frames, carried) = trade_outs(effects:)
      let held_before = state.items
      let currencies =
        currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total: credits,
        )
      let state = State(..state, trade:, items:, currencies:)
      let #(state, copied, _) =
        holding_step.items_copied(state:, items:, before: frames)
      let #(state, counted) =
        character_step.fired(state:, trigger: character_message.HeldChange)
      let timer =
        holding_step.items_timer(before: held_before, after: state.items, now:)
      #(state, list.flatten([logs, carried, copied, timer, counted]))
    }
  }
}

/// The client's trade message the unit forwarded: what the feature writes is the answer the
/// link waits for.
pub fn trade_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: TradeAsked,
) -> #(State, List(Out)) {
  let #(trade, effects) =
    trade.asked(
      trade: state.trade,
      player: trade_player(state:, rules:, facts:),
      holdings: trade_holdings(state:, rules:),
      asked:,
      now:,
    )
  let #(logs, frames, carried) = trade_outs(effects:)
  character_step.intent_settled(
    state: State(..state, trade:),
    seq:,
    before: list.append(logs, carried),
    frames:,
    told: character_step.quiet,
    copied: [],
  )
}

/// The trade feature's effects as log lines, frames and what the connection carries out. What
/// the character holds (`Holds`) is no out.
fn trade_outs(
  effects effects: List(trade.Effect),
) -> #(List(Out), List(Frame), List(Out)) {
  character_step.sorted(effects:, by: fn(effect) {
    case effect {
      trade.Log(level:, text:) -> AsLine(level:, text:)
      trade.Send(frame:) -> AsFrame(frame:)
      trade.Shell(effect:) -> AsCarried(Traded(effect:))
      trade.AskReady(connection:, invite:, attempt:, trader:) ->
        AsCarried(AsksReady(connection:, invite:, attempt:, trader:))
      trade.AskSwap(invite:, attempt:, swap:, by_ms:) ->
        AsCarried(AskBy(
          request: store.Items(store.SwapTrade(swap:)),
          kind: character_ask.Swapping(invite:, attempt:, swap:),
          by_ms:,
        ))
      trade.Ends(level:, text:) -> AsCarried(Ends(level:, text:))
      trade.Holds(..) -> AsNothing
    }
  })
}

/// What the other player's connection told this one about the trade.
pub fn trade_told(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  facts facts: unit_facts.Facts,
  tell tell: trade_tell.Tell,
) -> #(State, List(Out)) {
  trade_decided(
    state:,
    decided: trade.told(
      trade: state.trade,
      player: trade_player(state:, rules:, facts:),
      tell:,
    ),
  )
}
