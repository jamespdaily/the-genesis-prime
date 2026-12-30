//// What the player holds as every change of it ends: the bags, the purchase the bags are asked
//// for, the item expiry timer and the copies for the unit.
////
//// ```
////   ItemsGiven ─▶ refused: a log line; accepted: Draw, then Ask(Buying)
//// ```

import genesis_prime/character/account_currency
import genesis_prime/character/account_inventory
import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/barrier.{type Wait}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{
  type Out, Breaks, Ends, Log, MovesDeadline, OfItems,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/costume/costume
import genesis_prime/character/item/currency
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/quest/quest_progress_step
import genesis_prime/character/reputation_standing
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/buyback.{type Buyback}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/player/place_save
import genesis_prime/shared/unit/copy.{GearChanged, ItemsChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The log lines and the frames of the inventory rule's effects, in order.
pub fn inventory_effects(
  effects effects: List(inventory.Effect),
) -> #(List(Out), List(Frame)) {
  character_step.trade_effects(
    effects: list.map(effects, fn(effect) {
      case effect {
        inventory.Send(frame:) -> vendor_trade.Send(frame:)
        inventory.Log(level:, text:) -> vendor_trade.Log(level:, text:)
      }
    }),
  )
}

/// A development command's `!item`: the items are a purchase of no cost with no vendor; the
/// command's info line is written when the store is asked, and a bag with no room is the
/// rule's one system line with nothing asked.
pub fn given(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  item2_id item2_id: Item2Id,
  count count: Int,
  logged_as logged_as: String,
) -> #(State, List(Out)) {
  let taken =
    vendor_purchase.given(
      item2_id:,
      count:,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  let before = case taken {
    Ok(vendor_purchase.Asks(..)) -> [Log(level: LogInfo, text: logged_as)]
    Ok(vendor_purchase.Refused(..)) | Error(vendor_trade.NoItemRow(..)) -> []
  }
  purchase_decided(state:, rules:, facts:, seq: None, before:, taken:)
}

/// What the rule made of a buy, a buy back or items a command gives, after the log lines
/// `before`: a refusal is answered, an accepted one draws the entropy its made stacks roll from
/// and asks the store, and a refusal that ends the connection ends it.
pub fn purchase_decided(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  before before: List(Out),
  taken taken: Result(vendor_purchase.Taken, vendor_trade.Refusal),
) -> #(State, List(Out)) {
  case taken {
    Ok(vendor_purchase.Refused(effects:, logged:)) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      let state = State(..state, logged:)
      let #(state, outs) =
        character_step.settled_or_written(
          state:,
          seq:,
          before: logs,
          frames:,
          told: character_step.quiet,
          copied: [],
        )
      #(state, list.append(before, outs))
    }
    Ok(vendor_purchase.Asks(purchase:, logged:)) -> {
      let state = State(..state, logged:)
      let #(state, next) =
        character_step.draws_or(
          state:,
          count: vendor_purchase.entropy_needed(purchase:, tables: rules.tables),
          waiting: character.WaitingPurchase(purchase:, facts:, seq:),
          otherwise: fn(state) {
            ask_purchase(state:, rules:, purchase:, facts:, seq:, entropy: <<>>)
          },
        )
      #(state, list.append(before, next))
    }
    Error(refusal) -> #(
      state,
      list.append(before, [Breaks(text: vendor_trade.describe(refusal:))]),
    )
  }
}

/// The store is asked for the purchase, its made stacks rolled from `entropy`.
pub fn ask_purchase(
  state state: State,
  rules rules: Rules,
  purchase purchase: vendor_purchase.Purchase,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let purchase =
    vendor_purchase.rolled(purchase:, tables: rules.tables, entropy:)
  character_step.asks_store(
    state:,
    request: vendor_purchase.request(
      purchase:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.Buying(purchase:, facts:, seq:),
  )
}

/// What the reputation gains reach, for the achievements.
pub fn standings_reached(
  gains: List(reputation_standing.Gain),
) -> List(achievement_earn.Subject) {
  list.map(gains, fn(gain) {
    achievement_stands.standing_reached(
      faction2_id: gain.faction2_id,
      reputation: gain.after,
    )
  })
}

/// The ends of a store answer a path unlock or a path change does not settle on, the state
/// kept. `ItemsNotSaved` found a later login holding the character or `held` not as the server
/// held it, and `SaveRefused` is the database's refusal: the client holds what the character
/// held when it asked and no frame repairs it. Any other answer is none the request `asked` for.
pub fn items_answer_ends(
  state state: State,
  named named: String,
  answer answer: store.ItemsAnswer,
  held held: String,
  asked asked: String,
) -> #(State, List(Out)) {
  #(state, [
    case answer {
      store.ItemsNotSaved ->
        Ends(
          level: LogWarning,
          text: named
            <> ": a later login holds the character, or "
            <> held
            <> " are not as the server held them",
        )
      store.SaveRefused(constraint:) ->
        Ends(
          level: LogError,
          text: named
            <> ": the store refused the change by the constraint "
            <> constraint,
        )
      store.CurrencySet(..)
      | store.ItemsSaved
      | store.ItemMade(..)
      | store.StacksMade(..)
      | store.Bought(..)
      | store.Sold(..)
      | store.TurnedIn(..)
      | store.DailyLoginClaimed(..)
      | store.RewardTrackClaimed(..)
      | store.RewardTrackAlreadyClaimed(..)
      | store.DailyLoginAlreadyClaimed(..) ->
        Ends(
          level: LogError,
          text: named <> ": the answer is none " <> asked <> " asked for",
        )
    },
  ])
}

/// The entries the account's inventory gained while in the world: held, their currencies' totals
/// as the store answered them, and the frames that tell them (`account_inventory.added_frames`).
pub fn account_items_added(
  state state: State,
  rules rules: Rules,
  added added: List(store.HeldAccountItem),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(State, List(Frame)) {
  let state =
    State(
      ..state,
      account_items: list.append(state.account_items, added),
      account_currencies: account_currency.saved(
        account_currencies: state.account_currencies,
        totals: account_currencies,
      ),
    )
  #(
    state,
    account_inventory.added_frames(
      tables: rules.tables,
      added:,
      account_currencies: state.account_currencies,
    ),
  )
}

/// A claim of items the store saved: the stacks that grew and the stacks made join the bags, the
/// client's copy of them is made, `frames` are told and the items' timer is set for what the bags
/// now hold. The intent `seq`, when one asked, is settled with `frames` once the unit holds
/// the new items.
pub fn claim_saved(
  state state: State,
  now now: Now,
  seq seq: Option(Int),
  grow grow: List(store.StackGrowth),
  made made: List(store.HeldItem),
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let before = state.items
  let items = list.append(inventory.grown(items: before, grow:), made)
  let state = State(..state, items:)
  let #(state, copied, waits) = case items != before {
    True -> items_copied(state:, items:, before: [])
    False -> #(state, [], [])
  }
  let #(state, told) =
    character_step.settled_or_written(
      state:,
      seq:,
      before: copied,
      frames:,
      told: character_step.quiet,
      copied: waits,
    )
  #(state, list.append(told, items_timer(before:, after: items, now:)))
}

/// An item of a claim or a take placed in the bags, and `then` told where. No room is answered
/// with the 0x106 code 27 (a full bag) as a quest turn-in is, and nothing changes; an item the
/// tables do not read is logged as an error, and bags not read end the connection. `named` is
/// what the log calls the claim.
pub fn placed_item(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Option(Int),
  item2_id item2_id: Item2Id,
  amount amount: Int,
  item_flags item_flags: Int,
  named named: String,
  then then: fn(store.Placed) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(why) -> bags_not_read(state:, named:, why:)
    Ok(size) ->
      case
        item_placement.place(
          tables: rules.tables,
          items: state.items,
          size:,
          item2_id:,
          amount:,
          item_flags:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Error(item_placement.NoRoom) ->
          character_step.settled_or_written(
            state:,
            seq:,
            before: [],
            frames: [
              character_frame.generic_error_frame(
                code: inventory.inventory_full,
              ),
            ],
            told: character_step.quiet,
            copied: [],
          )
        Error(item_placement.Unread(text:)) ->
          character_step.settled_or_written(
            state:,
            seq:,
            before: [
              Log(
                level: LogError,
                text: named <> ": the item is not read: " <> text,
              ),
            ],
            frames: [],
            told: character_step.quiet,
            copied: [],
          )
        Ok(#(placed, _)) -> then(placed)
      }
  }
}

/// Bags the server cannot read end the connection, as the daily login's claim does.
pub fn bags_not_read(
  state state: State,
  named named: String,
  why why: inventory.Refusal,
) -> #(State, List(Out)) {
  #(state, [
    Ends(
      level: LogError,
      text: named
        <> ", whose bags are not read: "
        <> inventory.describe(refusal: why),
    ),
  ])
}

/// The tracks held with the row of its track put first in place of the one held.
pub fn with_reward_track(
  tracks tracks: List(store.HeldRewardTrack),
  row row: store.HeldRewardTrack,
) -> List(store.HeldRewardTrack) {
  [
    row,
    ..list.filter(tracks, fn(held) {
      held.reward_track_id != row.reward_track_id
    })
  ]
}

/// `timer` set a save period later, after a delete of what ran out that left it held (an item, a
/// rented mount): it is asked again, and cannot spin.
pub fn asked_later(timer timer: character_out.Deadline) -> List(Out) {
  restarted(timer:, started: [
    MovesDeadline(
      timer:,
      move: deadline_timer.StartDeadlineTimer(
        after_ms: place_save.save_period_ms,
      ),
    ),
  ])
}

/// `timer` started again by its firing, with the moves `started`: the timer that fired is not
/// running, but a change made while the firing was held may have started it, so it is cancelled
/// first (starting a timer that runs ends the connection).
pub fn restarted(
  timer timer: character_out.Deadline,
  started started: List(Out),
) -> List(Out) {
  [MovesDeadline(timer:, move: deadline_timer.CancelDeadlineTimer), ..started]
}

/// The timer for the earliest moment of `items`, started again by a firing (`restarted`).
pub fn items_restarted(items items: List(HeldItem), now now: Now) -> List(Out) {
  restarted(
    timer: OfItems,
    started: items_timer(before: [], after: items, now:),
  )
}

/// The moves of the item expiry timer for the items going from `before` to `after`.
pub fn items_timer(
  before before: List(HeldItem),
  after after: List(HeldItem),
  now now: Now,
) -> List(Out) {
  list.map(
    item_expiry.timer_moved(
      before:,
      after:,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
    fn(move) { MovesDeadline(timer: OfItems, move:) },
  )
}

/// The unit is given the items the character holds, with the frames `before` for it to write
/// first.
pub fn items_copied(
  state state: State,
  items items: List(HeldItem),
  before before: List(Frame),
) -> #(State, List(Out), List(Wait)) {
  let state =
    State(..state, trade: trade.offered_sent(trade: state.trade, items:))
  let #(state, out, wait) =
    character_step.copy_sent(
      state:,
      change: ItemsChanged(
        items:,
        answered: state.spend_answered,
        schematics: state.schematics,
        generic_unlocks: state.generic_unlocks,
        looks: state.wardrobe.looks,
        collected: state.collected,
        offered: trade.offered(trade: state.trade, items:),
      ),
      before:,
    )
  #(state, [out], [wait])
}

/// The set with the recipes the client learns for itself at the book's tiers, after the book
/// changed, and whether that added one: the set is derived from the book and never stored, and
/// the unit's copy of it must follow (`items_copied`).
pub fn auto_recipes_joined(
  state state: State,
  rules rules: Rules,
) -> #(State, Bool) {
  let held =
    set.union(
      state.schematics,
      tradeskill_book.auto_recipes(
        book: state.tradeskills,
        tables: rules.tables,
      ),
    )
  #(
    State(..state, schematics: held),
    set.size(held) != set.size(state.schematics),
  )
}

/// The unit is given what the worn items give at the character's level, drawn under the costume
/// worn, when that is not what it was last given, with the frames `before` for it to write first.
/// With no copy to make the frames are the caller's to write, and no wait is returned.
pub fn gear_copied(
  state state: State,
  rules rules: Rules,
  before before: List(Frame),
) -> #(State, List(Out), List(Wait)) {
  let worn =
    gear.of_dressed(
      tables: rules.tables,
      items: state.items,
      level: state.loaded.level,
      costume: costume.worn_costume(wardrobe: state.wardrobe),
    )
  case worn == state.gear {
    True -> #(state, [], [])
    False -> {
      let #(state, out, wait) =
        character_step.copy_sent(
          state:,
          change: GearChanged(gear: worn),
          before:,
        )
      #(State(..state, gear: worn), [out], [wait])
    }
  }
}

/// What a move, a buy or a sale left of the held items, in the order the client reads it: the
/// log lines, the unit is given the items with the answer's frames to write first, what the
/// items now held open for the objectives, the gear the worn items give, and the timer. The
/// client's intent that asked is settled when the unit applied each copy.
pub fn items_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  left left: ItemsLeft,
) -> #(State, List(Out)) {
  let held_before = state.items
  let state =
    State(
      ..state,
      items: left.items,
      currencies: left.currencies,
      buyback: left.buyback,
      spend_answered: option.unwrap(left.spend_answered, state.spend_answered),
    )
  let changed = left.items != held_before
  let #(state, copied, copy_waits) = case
    changed || left.spend_answered != None
  {
    True -> items_copied(state:, items: left.items, before: left.frames)
    False -> #(state, [], [])
  }
  // A copy writes the frames of the answer; an answer that changed no item writes them itself.
  let unwritten = case changed {
    True -> []
    False -> left.frames
  }
  let #(state, told) =
    quest_progress_step.settled_by(state:, rules:, now:, facts:)
  let #(state, written) = character_step.writing(state:, frames: told.frames)
  let #(state, tail, quest_waits) =
    character_step.tail_outs(state:, told: Told(..told, frames: []))
  let #(state, geared, gear_waits) = gear_copied(state:, rules:, before: [])
  let timer = left.timer(state.items)
  let #(state, own) = case seq {
    Some(seq) -> {
      let #(counted, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: list.flatten([copy_waits, quest_waits, gear_waits]),
          frames: unwritten,
        )
      #(State(..state, barrier: counted), character_step.released(release:))
    }
    None -> character_step.writing(state:, frames: unwritten)
  }
  #(state, list.flatten([left.logs, copied, written, tail, geared, timer, own]))
}

/// What a store's answer left of the held items: their log lines and frames, the items, the
/// currencies and the buyback list, and the moves of the item expiry timer for the items it
/// leaves. `spend_answered` is the `ref` of the spend this answers: the unit is given a copy
/// naming it even when no item changed.
pub type ItemsLeft {
  ItemsLeft(
    logs: List(Out),
    frames: List(Frame),
    items: List(HeldItem),
    currencies: currency.Currencies,
    buyback: Buyback,
    spend_answered: Option(Int),
    timer: fn(List(HeldItem)) -> List(Out),
  )
}
