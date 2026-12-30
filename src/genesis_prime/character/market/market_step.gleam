//// The commodity exchange and the auction house: the client's requests, the store's answers and
//// the end timers.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Deadline, type Out, Chatted, Ends, MovesDeadline, OfAuction, OfMarket,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{
  AsCarried, AsFrame, AsLine, AsNothing,
}
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/mail/mail_step
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/trade/trade
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{type Option, None, Some}

/// The answer to an ask of this feature (`character_ask.MarketReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.MarketReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadMarket(asking:, intent:, answer:) ->
      market_answered(state:, rules:, now:, asking:, intent:, answer:)
    character_ask.ReadAuction(asking:, intent:, answer:) ->
      auction_answered(state:, rules:, now:, asking:, intent:, answer:)
    character_ask.MarketUnanswered(asking:, intent:, text:) ->
      market_unanswered(state:, now:, asking:, intent:, text:)
    character_ask.AuctionUnanswered(asking:, intent:, text:) ->
      auction_unanswered(state:, now:, asking:, intent:, text:)
  }
}

/// What the commodity rule reads of the player now: the broker's window is held only for a
/// request that came with the unit's facts.
fn market_player(
  state state: State,
  rules rules: Rules,
  facts facts: Option(unit_facts.Facts),
) -> commodity.Player {
  commodity.Player(
    character_id: state.character_id,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    credits: currency.credits(currencies: state.currencies),
    items: state.items,
    materials: state.materials,
    offered: trade.offered(trade: state.trade, items: state.items),
    allowed: character_step.allowances_of(state:, rules:),
    order_limit: reward_property.commodity_order_limit(
      tables: rules.tables,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    ),
    broker: case facts {
      None -> False
      Some(facts) ->
        interaction.unit_window_held(
          window: state.window,
          kind: interaction.commodity_kind,
          player: character_step.standing_of(state:, place: facts.place),
          facts:,
          tables: rules.tables,
        )
    },
  )
}

/// The client's commodity request: a refusal is answered at once, any other asks the store, and
/// the intent stays unsettled until the answer.
pub fn market_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: MarketAsked,
) -> #(State, List(Out)) {
  let player = market_player(state:, rules:, facts: Some(facts))
  case commodity.asked(asked:, player:, tables: rules.tables) {
    commodity.Settled(effects:) ->
      market_told(state:, timer: OfMarket, seq: Some(seq), effects:)
    commodity.Ask(request:, asking:) ->
      character_step.asks_store(
        state:,
        request: store.Market(request:),
        kind: character_ask.Marketing(asking:, intent: Some(#(seq, facts))),
      )
  }
}

/// The expiry timer: the orders are settled (`commodity.due`).
pub fn market_due(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  let #(market, request, asking) =
    commodity.due(
      state: state.market,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    )
  character_step.asks_store(
    state: State(..state, market:),
    request: store.Market(request:),
    kind: character_ask.Marketing(asking:, intent: None),
  )
}

/// The store's answer to a commodity ask (`commodity.answered`): what it leaves of the items,
/// the satchel and the credits is taken as any item change is, and the letters made for the
/// player have its mail listed again.
pub fn market_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asking asking: commodity.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  answer answer: store.MarketAnswer,
) -> #(State, List(Out)) {
  let held =
    commodity.Held(
      items: state.items,
      materials: state.materials,
      credits: currency.credits(currencies: state.currencies),
    )
  case
    commodity.answered(
      asking:,
      character_id: state.character_id,
      state: state.market,
      held:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      answer:,
    )
  {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "a commodity ask was answered with none it asks for",
      ),
    ])
    Ok(left) ->
      market_left(
        state: State(
          ..state,
          market: left.state,
          materials: left.held.materials,
        ),
        rules:,
        now:,
        intent:,
        changed: case left.held == held {
          True -> None
          False -> Some(#(left.held.items, left.held.credits))
        },
        timer: OfMarket,
        effects: left.effects,
      )
  }
}

/// A market's answer carried out, `state` already holding what the market itself keeps: the
/// items and the credits it `changed` are taken as any item change is, and the letters made for
/// the player have its mail listed again.
fn market_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  intent intent: Option(#(Int, unit_facts.Facts)),
  changed changed: Option(#(List(store.HeldItem), Int)),
  timer timer: Deadline,
  effects effects: List(commodity.Effect),
) -> #(State, List(Out)) {
  let seq = option.map(intent, fn(intent) { intent.0 })
  let #(state, outs) = case intent, changed {
    Some(#(_, facts)), Some(#(items, credits)) -> {
      let #(logs, frames, carried) = market_parts(effects:, timer:)
      let held_before = state.items
      let #(state, outs) =
        holding_step.items_left(
          state:,
          rules:,
          now:,
          facts:,
          seq:,
          left: ItemsLeft(
            logs:,
            frames:,
            items:,
            currencies: currency.with_amount(
              currencies: state.currencies,
              currency_type_id: currency.credits_type,
              total: credits,
            ),
            buyback: state.buyback,
            spend_answered: None,
            timer: fn(after) {
              holding_step.items_timer(before: held_before, after:, now:)
            },
          ),
        )
      #(state, list.append(outs, carried))
    }
    _, _ -> market_told(state:, timer:, seq:, effects:)
  }
  let #(state, listed) = case list.contains(effects, commodity.ListMail) {
    True -> mail_step.mail_waiting(state:, rules:)
    False -> #(state, [])
  }
  #(state, list.append(outs, listed))
}

/// A read or a settlement that got no answer: the intent is settled with nothing.
pub fn market_unanswered(
  state state: State,
  now now: Now,
  asking asking: commodity.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  text text: String,
) -> #(State, List(Out)) {
  let #(market, effects) =
    commodity.unanswered(
      asking:,
      state: state.market,
      text:,
      now_ms: now.monotonic_ms,
    )
  market_told(
    state: State(..state, market:),
    timer: OfMarket,
    seq: option.map(intent, fn(intent) { intent.0 }),
    effects:,
  )
}

/// A market rule's effects carried out, settling the client's intent `seq` when they answer
/// one; its timer is `timer`.
fn market_told(
  state state: State,
  timer timer: Deadline,
  seq seq: Option(Int),
  effects effects: List(commodity.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) = market_parts(effects:, timer:)
  let #(state, outs) = case seq {
    Some(seq) ->
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    None -> {
      let #(state, written) = character_step.writing(state:, frames:)
      #(state, list.append(logs, written))
    }
  }
  #(state, list.append(outs, carried))
}

/// The log lines, the frames and what the connection carries out of a market rule's effects,
/// each in order.
fn market_parts(
  effects effects: List(commodity.Effect),
  timer timer: Deadline,
) -> #(List(Out), List(Frame), List(Out)) {
  character_step.sorted(effects:, by: fn(effect) {
    case effect {
      commodity.Log(level:, text:) -> AsLine(level:, text:)
      commodity.Send(frame:) -> AsFrame(frame:)
      commodity.Chat(effect:) -> AsCarried(carried: Chatted(effect:))
      commodity.Timer(move:) -> AsCarried(carried: MovesDeadline(timer:, move:))
      commodity.ListMail -> AsNothing
    }
  })
}

/// What the auction rule reads of the player now: the auctioneer's window is held only for a
/// request that came with the unit's facts.
fn auction_player(
  state state: State,
  rules rules: Rules,
  facts facts: Option(unit_facts.Facts),
) -> auction.Player {
  let system = reward_property.hybrid_system
  let tier = reward_property.signature_tier
  auction.Player(
    character_id: state.character_id,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    credits: currency.credits(currencies: state.currencies),
    items: state.items,
    offered: trade.offered(trade: state.trade, items: state.items),
    allowed: character_step.allowances_of(state:, rules:),
    listing_limit: reward_property.auction_listing_limit(
      tables: rules.tables,
      system:,
      tier:,
    ),
    bid_limit: reward_property.auction_bid_limit(
      tables: rules.tables,
      system:,
      tier:,
    ),
    auctioneer: case facts {
      None -> False
      Some(facts) ->
        interaction.unit_window_held(
          window: state.window,
          kind: interaction.auction_kind,
          player: character_step.standing_of(state:, place: facts.place),
          facts:,
          tables: rules.tables,
        )
    },
  )
}

/// The client's auction request: what needs no store is answered at once, any other asks the
/// store, and the intent stays unsettled until the answer.
pub fn auction_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: AuctionAsked,
) -> #(State, List(Out)) {
  let player = auction_player(state:, rules:, facts: Some(facts))
  case auction.asked(asked:, player:, tables: rules.tables) {
    auction.Settled(effects:) ->
      market_told(state:, timer: OfAuction, seq: Some(seq), effects:)
    auction.Ask(request:, asking:) ->
      character_step.asks_store(
        state:,
        request: store.AuctionHouse(request:),
        kind: character_ask.Auctioning(asking:, intent: Some(#(seq, facts))),
      )
  }
}

/// The end timer: the auctions are settled (`auction.due`).
pub fn auction_due(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  let #(auction, request, asking) =
    auction.due(
      state: state.auction,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      tables: rules.tables,
    )
  character_step.asks_store(
    state: State(..state, auction:),
    request: store.AuctionHouse(request:),
    kind: character_ask.Auctioning(asking:, intent: None),
  )
}

/// The store's answer to an auction ask (`auction.answered`), carried out as the exchange's.
pub fn auction_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asking asking: auction.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  answer answer: store.AuctionAnswer,
) -> #(State, List(Out)) {
  let held =
    auction.Held(
      items: state.items,
      credits: currency.credits(currencies: state.currencies),
    )
  case
    auction.answered(
      asking:,
      character_id: state.character_id,
      state: state.auction,
      held:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      answer:,
    )
  {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "an auction ask was answered with none it asks for",
      ),
    ])
    Ok(left) ->
      market_left(
        state: State(..state, auction: left.state),
        rules:,
        now:,
        intent:,
        changed: case left.held == held {
          True -> None
          False -> Some(#(left.held.items, left.held.credits))
        },
        timer: OfAuction,
        effects: left.effects,
      )
  }
}

/// A search or a settlement that got no answer: the intent is settled with what the rule
/// answers without the store.
pub fn auction_unanswered(
  state state: State,
  now now: Now,
  asking asking: auction.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  text text: String,
) -> #(State, List(Out)) {
  let #(auction, effects) =
    auction.unanswered(
      asking:,
      state: state.auction,
      text:,
      now_ms: now.monotonic_ms,
    )
  market_told(
    state: State(..state, auction:),
    timer: OfAuction,
    seq: option.map(intent, fn(intent) { intent.0 }),
    effects:,
  )
}

/// The market's word that an order of the character's was filled.
pub fn order_filled(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  order order: CommodityOrder,
  filled filled: Int,
) -> #(State, List(Out)) {
  let #(market, effects) = commodity.told(state: state.market, order:, filled:)
  market_told(
    state: State(..state, market:),
    timer: OfMarket,
    seq: None,
    effects:,
  )
}

/// The auction house's push about an auction of the character's.
pub fn auctioned(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  push push: chat_tell.AuctionPush,
  auction sent: AuctionItem,
) -> #(State, List(Out)) {
  let #(held, effects) =
    auction.told(state: state.auction, push:, auction: sent)
  market_told(
    state: State(..state, auction: held),
    timer: OfAuction,
    seq: None,
    effects:,
  )
}
