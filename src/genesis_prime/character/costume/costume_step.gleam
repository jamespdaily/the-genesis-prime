//// The character's steps for the client's costume messages: each asks the store for what
//// `character/costume/costume` decided and, on its answer, tells the client and gives the unit
//// what it now wears.
////
//// ```
//// the client's ask ─▶ costume (rule) ─▶ refused: the client's result, or a log line
////                                    └─▶ the store ─▶ kept: the frames, then the unit's new gear
////                                                  └─▶ not kept: the client's failure result
//// ```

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
  type CurrencyChange, type HeldItem, HeldItem, ItemWords,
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
  let frames = costume.answer_frames(change:)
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
        answered: frames,
      )
    costume.Forgot(..) ->
      character_step.answered_intent(state:, seq:, logged: [], frames:)
    // The unit redraws the player when the costume worn now draws something else.
    costume.Saved(..) | costume.Wore(..) -> {
      let #(state, geared, waits) =
        holding_step.gear_copied(state:, rules:, before: frames)
      character_step.intent_settled(
        state:,
        seq:,
        before: geared,
        frames: case waits {
          [] -> frames
          _ -> []
        },
        told: character_step.quiet,
        copied: waits,
      )
    }
  }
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
  let #(currencies, spent) = case paid {
    Some(change) -> #(
      currency.with_amount(
        currencies: state.currencies,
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
    None -> #(state.currencies, [])
  }
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs: [],
      frames: list.flatten([flagged, spent, answered]),
      items:,
      currencies:,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(_) { [] },
    ),
  )
}
