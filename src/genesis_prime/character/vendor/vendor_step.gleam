//// The character's buys, buy backs, sales and repairs at a vendor.
////
//// ```
////   Forwarded(seq, Purchase | BuyBack | Sale, facts) ─▶ refused: Settled;
////        accepted: Ask(Buying | Selling | Repairing)
//// ```

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, AsksGuildRepair, Breaks}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/guild/guild
import genesis_prime/character/interaction
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/loot_step
import genesis_prime/character/trade/trade
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_repair
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/vendor_buyback
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/data/message/vendor_repair.{type VendorRepair} as _
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The answer to an ask of this feature (`character_ask.VendorReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.VendorReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadBuying(purchase:, facts:, seq:, answer:) ->
      buy_answered(state:, rules:, now:, purchase:, facts:, seq:, answer:)
    character_ask.ReadSelling(sale:, facts:, seq:, answer:) ->
      sale_answered(state:, rules:, now:, sale:, facts:, seq:, answer:)
    character_ask.ReadRepairing(repair:, facts:, seq:, answer:) ->
      repair_answered(state:, rules:, now:, repair:, facts:, seq:, answer:)
    character_ask.ReadGuildRepair(worn:, facts:, seq:, answer:) ->
      guild_repair_answered(state:, rules:, now:, worn:, facts:, seq:, answer:)
  }
}

/// The client's 0x00BE.
pub fn bought(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  buy buy: vendor_purchase_message.VendorPurchase,
) -> #(State, List(Out)) {
  holding_step.purchase_decided(
    state:,
    rules:,
    facts:,
    seq: Some(seq),
    before: [],
    taken: vendor_purchase.take(
      buy:,
      items: state.items,
      currencies: state.currencies,
      materials: state.materials,
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      refund_window_ms: rules.numbers.refund_window_ms,
      logged: state.logged,
    ),
  )
}

/// The client's 0x00BB.
pub fn bought_back(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  back back: vendor_buyback.VendorBuyback,
) -> #(State, List(Out)) {
  holding_step.purchase_decided(
    state:,
    rules:,
    facts:,
    seq: Some(seq),
    before: [],
    taken: vendor_purchase.take_back(
      back:,
      items: state.items,
      currencies: state.currencies,
      materials: state.materials,
      opened: interaction.vendor_of(window: state.window),
      buyback: state.buyback,
      life: facts.life,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    ),
  )
}

/// The client's 0x0166 or 0x0167.
pub fn sold(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: vendor_sale.Asked,
) -> #(State, List(Out)) {
  // A sale of junk passes over the offered stacks.
  let #(named, items) = case asked {
    vendor_sale.StackAsked(request:) -> #(
      character_step.guid_at(state:, place: request.place),
      state.items,
    )
    vendor_sale.JunkAsked(..) -> #(
      [],
      item_lookup.without(
        items: state.items,
        guids: trade.offered(trade: state.trade, items: state.items),
      ),
    )
  }
  use <- character_step.unless_offered(state:, guids: named, refused: fn(guid) {
    character_step.intent_refused(
      state:,
      seq:,
      frame: character_step.busy_frame(guid),
    )
  })
  case
    vendor_sale.take(
      asked:,
      items:,
      currencies: state.currencies,
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  {
    Ok(vendor_sale.Refused(effects:, logged:)) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      character_step.intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    Ok(vendor_sale.Asks(sale:, logged:)) ->
      character_step.asks_store(
        state: State(..state, logged:),
        request: vendor_sale.request(
          sale:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.Selling(sale:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: vendor_trade.describe(refusal:))])
  }
}

/// The client's 0x14C: a refusal is answered at once, an accepted repair asks the store. An
/// item offered in a trade is repaired as any other, and its offer is then taken back
/// (`items_left`).
pub fn repair_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  repair repair: VendorRepair,
) -> #(State, List(Out)) {
  case
    vendor_repair.take(
      repair:,
      items: state.items,
      currencies: state.currencies,
      guild: guild.bank_asked(
        state: state.guild,
        realm_id: state.guild.realm_id,
        guild_id: repair.guild_id,
      ),
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      logged: state.logged,
    )
  {
    Ok(vendor_repair.AsksGuild(guild: payer, worn:, cost:, logged:)) -> #(
      State(
        ..state,
        logged:,
        // As for a repair of the player's own money: no later save repeats the last one.
        saves: character.forget_acknowledged(saves: state.saves),
        asking: Some(character_ask.BankingGuild(
          guild: payer,
          seq:,
          facts:,
          paying: Some(worn),
        )),
      ),
      [
        AsksGuildRepair(
          connection: rules.connection,
          guild: payer,
          worn:,
          cost:,
          account_id: rules.account_id,
          session_epoch: state.saves.session_epoch,
        ),
      ],
    )
    Ok(vendor_repair.Refused(effects:, logged:)) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      character_step.intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    Ok(vendor_repair.Asks(repair:, logged:)) ->
      character_step.asks_store(
        // The repair writes losses a place save holds, so no later save repeats the last one.
        state: State(
          ..state,
          logged:,
          saves: character.forget_acknowledged(saves: state.saves),
        ),
        request: vendor_repair.request(
          repair:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.Repairing(repair:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: vendor_trade.describe(refusal:))])
  }
}

/// A repair the guild's bank was to pay, whose end nobody knows, is left out of the items the
/// character saves, so no later save undoes it. Every other ask leaves the state.
pub fn unsure_repair(
  state state: State,
  kind kind: character_ask.Kind,
) -> State {
  case character_ask.repair_paid_by_a_guild(kind:) {
    Some(worn) ->
      State(
        ..state,
        items: item_lookup.without(
          items: state.items,
          guids: set.from_list(list.map(worn, fn(change) { change.item_guid })),
        ),
      )
    None -> state
  }
}

/// The store answered a buy, a buy back or the items a command gave.
pub fn buy_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  purchase purchase: vendor_purchase.Purchase,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let vendor_purchase.Answered(
    items:,
    currencies:,
    buyback:,
    satchel:,
    took:,
    effects:,
  ) =
    vendor_purchase.answered(
      tables: rules.tables,
      purchase:,
      items: state.items,
      currencies: state.currencies,
      buyback: state.buyback,
      materials: state.materials,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = character_step.trade_effects(effects:)
  // A purchase the store saved holds the counts it changed in the supply satchel.
  let state = State(..state, materials: satchel)
  // A take the store saved takes the drop out of the holder and tells the looter after the item.
  let #(state, taken, moves) = case took {
    Ok(loot_id) ->
      loot_step.loot_left_holder(
        state:,
        now:,
        loot_id:,
        looter_unit_id: facts.own_unit_id,
      )
    Error(Nil) -> #(state, [], [])
  }
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq:,
    left: ItemsLeft(
      logs:,
      frames: list.append(frames, taken),
      items:,
      currencies:,
      buyback:,
      spend_answered: None,
      timer: fn(held) {
        list.append(
          holding_step.items_timer(before: held_before, after: held, now:),
          moves,
        )
      },
    ),
  )
}

/// The store answered a sale.
pub fn sale_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  sale sale: vendor_sale.Sale,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, currencies, buyback, effects) =
    vendor_sale.answered(
      tables: rules.tables,
      sale:,
      items: state.items,
      currencies: state.currencies,
      buyback: state.buyback,
      answer:,
    )
  let #(logs, frames) = character_step.trade_effects(effects:)
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies:,
      buyback:,
      spend_answered: None,
      timer: fn(held) {
        holding_step.items_timer(before: held_before, after: held, now:)
      },
    ),
  )
}

/// The store answered a repair.
pub fn repair_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  repair repair: vendor_repair.Repair,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let #(items, currencies, effects) =
    vendor_repair.answered(
      tables: rules.tables,
      repair:,
      items: state.items,
      currencies: state.currencies,
      answer:,
    )
  let after = #(items, currencies, effects)
  repair_left(state:, rules:, now:, facts:, seq:, after:)
}

/// The guilds service answered a repair the guild's bank was to pay.
pub fn guild_repair_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  worn worn: List(store.DurabilityChange),
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: Result(Nil, GuildResult),
) -> #(State, List(Out)) {
  let #(items, effects, logged) =
    vendor_repair.guild_answered(
      tables: rules.tables,
      worn:,
      items: state.items,
      answer:,
      logged: state.logged,
    )
  let after = #(items, state.currencies, effects)
  repair_left(
    state: State(..state, logged:),
    rules:,
    now:,
    facts:,
    seq:,
    after:,
  )
}

/// What a repair's answer leaves: its items, amounts held and effects.
fn repair_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  after after: #(List(store.HeldItem), _, List(vendor_trade.Effect)),
) -> #(State, List(Out)) {
  let #(items, currencies, effects) = after
  let held_before = state.items
  let #(logs, frames) = character_step.trade_effects(effects:)
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies:,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) {
        holding_step.items_timer(before: held_before, after: held, now:)
      },
    ),
  )
}
