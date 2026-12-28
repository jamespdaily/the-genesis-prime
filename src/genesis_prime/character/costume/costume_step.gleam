//// The character's steps for the client's costume messages: each asks the store for what
//// `character/costume/costume` decided and, on its answer, tells the client and gives the unit
//// what it now wears.
////
//// ```
//// the client's ask ─▶ costume (rule) ─▶ refused: the client's result, or a log line
////                                    └─▶ the store ─▶ kept: the frames, then the unit's new gear
////                                                  └─▶ not kept: the client's failure result
//// ```

import genesis_prime/character/account_currency
import genesis_prime/character/barrier.{type Wait}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/costume/costume
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/item/inventory
import genesis_prime/character/trade/trade
import genesis_prime/data/message/costume_asked.{type CostumeAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type CostumePayment, type CurrencyChange, type HeldItem, HeldItem, ItemWords,
  PaidInCredits, PaidInTokens,
}
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/unit/unit_facts
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// The client asked something of its costumes.
pub fn asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: CostumeAsked,
) -> #(State, List(Out)) {
  case asked {
    costume_asked.CostumeLookUnlockRequest(message:) ->
      judged(
        state:,
        rules:,
        seq:,
        facts:,
        judged: costume.unlock(
          tables: rules.tables,
          wardrobe: state.wardrobe,
          items: state.items,
          offered: trade.offered(trade: state.trade, items: state.items),
          currencies: state.currencies,
          level: state.loaded.level,
          extra_looks: account_entitlement.count(
            counts: character_step.entitlement_counts(state:, rules:),
            id: account_entitlement.additional_costume_unlocks_id,
          ),
          place: message.place,
        ),
      )
    costume_asked.CostumeLookForgetRequest(message:) ->
      judged(
        state:,
        rules:,
        seq:,
        facts:,
        judged: costume.forget(
          wardrobe: state.wardrobe,
          item2_id: message.item2_id,
        ),
      )
    costume_asked.CostumeSaveRequest(message:) ->
      judged(
        state:,
        rules:,
        seq:,
        facts:,
        judged: costume.save(
          tables: rules.tables,
          wardrobe: state.wardrobe,
          wearer: character_step.wearer_of(state:, rules:, place: facts.place),
          items: state.items,
          currencies: state.currencies,
          account_currencies: state.account_currencies,
          open: open_slots(rules:),
          request: message,
        ),
      )
    costume_asked.CostumeWearRequest(message:) ->
      case
        costume.wear(
          wardrobe: state.wardrobe,
          index: message.index,
          open: open_slots(rules:),
          in_combat: facts.life.in_combat,
          now_ms: now.monotonic_ms,
        )
      {
        Ok(#(wardrobe, change)) ->
          judged(
            state: State(..state, wardrobe:),
            rules:,
            seq:,
            facts:,
            judged: Ok(change),
          )
        Error(refusal) ->
          judged(state:, rules:, seq:, facts:, judged: Error(refusal))
      }
  }
}

fn open_slots(rules rules: Rules) -> Int {
  reward_property.costume_slots(
    tables: rules.tables,
    system: reward_property.hybrid_system,
    tier: reward_property.signature_tier,
  )
}

fn judged(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  judged judged: Result(costume.Change, costume.Refusal),
) -> #(State, List(Out)) {
  case judged {
    Ok(change) ->
      character_step.asks_store(
        state:,
        request: store.Costumes(request(state:, rules:, change:)),
        kind: character_ask.Costuming(change:, facts:, seq:),
      )
    Error(refusal) -> {
      let logged = case refusal {
        // The client's own wait and combat checks stop an honest client short of these.
        costume.WearRefused(..)
        | costume.NotSent
        | costume.PieceUnchecked(..) -> [
          Log(
            level: LogWarning,
            text: "a costume ask is refused: " <> string.inspect(refusal),
          ),
        ]
        costume.LookRefused(..)
        | costume.CostumeRefused(..)
        | costume.WornAlready -> []
      }
      character_step.answered_intent(
        state:,
        seq:,
        logged:,
        frames: costume.refusal_frames(refusal:),
      )
    }
  }
}

fn request(
  state state: State,
  rules rules: Rules,
  change change: costume.Change,
) -> store.CostumeRequest {
  let account_id = rules.account_id
  let character_id = state.character_id
  let session_epoch = state.saves.session_epoch
  case change {
    costume.Unlocked(item:, flags_set:, paid:) ->
      store.UnlockLook(
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        flags_set:,
        paid:,
      )
    costume.Forgot(item2_id:) ->
      store.ForgetLook(account_id:, character_id:, session_epoch:, item2_id:)
    costume.Saved(costume:, paid:) ->
      store.SaveCostume(
        account_id:,
        character_id:,
        session_epoch:,
        costume:,
        paid:,
      )
    costume.Wore(index:) ->
      store.WearCostume(account_id:, character_id:, session_epoch:, index:)
  }
}

/// The store answered an ask of the wardrobe.
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  change change: costume.Change,
  answer answer: store.CostumesAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.CostumeSaved -> kept(state:, rules:, now:, facts:, seq:, change:)
    store.CostumeNotSaved ->
      not_kept(
        state:,
        seq:,
        change:,
        constraint: None,
        level: LogWarning,
        why: "a later login holds the character, or what it takes is not as held",
      )
    store.CostumeRefused(constraint:) ->
      not_kept(
        state:,
        seq:,
        change:,
        constraint: Some(constraint),
        level: LogError,
        why: "the store refused it by the constraint " <> constraint,
      )
  }
}

fn not_kept(
  state state: State,
  seq seq: Int,
  change change: costume.Change,
  constraint constraint: Option(String),
  level level: step.LogLevel,
  why why: String,
) -> #(State, List(Out)) {
  character_step.answered_intent(
    state:,
    seq:,
    logged: [
      Log(
        level:,
        text: "a costume change was not saved, so nothing changes: " <> why,
      ),
    ],
    frames: costume.unsaved_frames(change:, constraint:),
  )
}

fn kept(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  change change: costume.Change,
) -> #(State, List(Out)) {
  let state =
    State(..state, wardrobe: costume.applied(wardrobe: state.wardrobe, change:))
  let answered = costume.answer_frames(change:)
  case change {
    costume.Unlocked(item:, flags_set:, paid:) ->
      unlocked(
        state:,
        rules:,
        now:,
        facts:,
        seq:,
        item:,
        flags_set:,
        paid:,
        answered:,
      )
    // The unit's items copy carries the unlocked looks, which type 275 reads.
    costume.Forgot(..) -> {
      let #(state, copied, waits) =
        holding_step.items_copied(state:, items: state.items, before: answered)
      settled(state:, seq:, frames: answered, copied:, waits:)
    }
    // The unit redraws the player when the costume worn now draws something else.
    costume.Saved(paid:, ..) -> {
      let #(state, spent) = paid_for(state:, paid:)
      redrawn(state:, rules:, seq:, frames: list.append(spent, answered))
    }
    costume.Wore(..) -> redrawn(state:, rules:, seq:, frames: answered)
  }
}

/// The intent's end with the unit's new gear, which writes `frames` first.
fn redrawn(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, copied, waits) =
    holding_step.gear_copied(state:, rules:, before: frames)
  settled(state:, seq:, frames:, copied:, waits:)
}

/// The intent's end: a copy writes the frames, and with no copy they are written here.
fn settled(
  state state: State,
  seq seq: Int,
  frames frames: List(Frame),
  copied copied: List(Out),
  waits waits: List(Wait),
) -> #(State, List(Out)) {
  character_step.intent_settled(
    state:,
    seq:,
    before: copied,
    frames: case waits {
      [] -> frames
      _ -> []
    },
    told: character_step.quiet,
    copied: waits,
  )
}

/// The character once a save's dyes are paid, and the frame that tells the client the total.
fn paid_for(
  state state: State,
  paid paid: Option(CostumePayment),
) -> #(State, List(Frame)) {
  case paid {
    None -> #(state, [])
    Some(PaidInCredits(change:)) -> {
      let #(currencies, frames) = spent(currencies: state.currencies, change:)
      #(State(..state, currencies:), frames)
    }
    Some(PaidInTokens(change:)) -> #(
      State(
        ..state,
        account_currencies: account_currency.saved_total(
          account_currencies: state.account_currencies,
          account_currency_type_id: change.currency_type_id,
          amount: change.after,
        ),
      ),
      [
        account_currency.total_frame(
          account_currency_type_id: change.currency_type_id,
          total: change.after,
        ),
      ],
    )
  }
}

/// The currencies after a paid price, and the frame of the new total.
fn spent(
  currencies currencies: currency.Currencies,
  change change: CurrencyChange,
) -> #(currency.Currencies, List(Frame)) {
  #(
    currency.with_amount(
      currencies:,
      currency_type_id: change.currency_type_id,
      total: change.after,
    ),
    [
      currency.changed_frame(
        currency_type_id: change.currency_type_id,
        total: change.after,
      ),
    ],
  )
}

/// A look is kept: the item holds its new flags and the credits are paid, both of which the
/// client is told before the result.
fn unlocked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  item item: HeldItem,
  flags_set flags_set: Int,
  paid paid: Option(CurrencyChange),
  answered answered: List(Frame),
) -> #(State, List(Out)) {
  let item_flags = int.bitwise_or(item.words.item_flags, flags_set)
  let items =
    list.map(state.items, fn(held) {
      case held.item_guid == item.item_guid {
        True -> HeldItem(..held, words: ItemWords(..held.words, item_flags:))
        False -> held
      }
    })
  let flagged = case item_flags == item.words.item_flags {
    True -> []
    False -> [
      inventory.item_flags_changed_frame(guid: item.item_guid, item_flags:),
    ]
  }
  let #(currencies, paid_frames) = case paid {
    Some(change) -> spent(currencies: state.currencies, change:)
    None -> #(state.currencies, [])
  }
  // An item whose flags do not change makes no items copy of its own, and the copy carries the
  // unlocked looks.
  let #(state, looked) = case flagged {
    [] -> {
      let #(state, copied, _) =
        holding_step.items_copied(state:, items: state.items, before: [])
      #(state, copied)
    }
    _ -> #(state, [])
  }
  let #(state, left) =
    holding_step.items_left(
      state:,
      rules:,
      now:,
      facts:,
      seq: Some(seq),
      left: ItemsLeft(
        logs: [],
        frames: list.flatten([flagged, paid_frames, answered]),
        items:,
        currencies:,
        buyback: state.buyback,
        spend_answered: None,
        timer: fn(_) { [] },
      ),
    )
  #(state, list.append(looked, left))
}
