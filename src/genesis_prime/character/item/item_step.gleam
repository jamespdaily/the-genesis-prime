//// The character's items: moves, splits and deletes, a conversion, a use that spends an item,
//// the rune slots, a generic unlock, the items that run out and the wear of a death.
////
//// ```
////   Forwarded(seq, Inventory | SatchelMove, facts) ─▶ refused: Settled;
////        accepted: Ask(MovingItem | MovingSatchel)
////   Expiring(facts) ─▶ Ask(MovingItem) for a held item that has run out
////   Forwarded(seq, Conversion, facts) ─▶ refused: Settled; accepted: Ask(Converting), one save of
////        every holding it takes and gives (genesis_prime/character/item/conversion); saved:
////        Copy(Items, before: the conversion's frames); refused by the store: DbFailure
////        Answered(ItemsSaved ...) ─▶ Copy(Items, before: the answer's frames), the objectives
////        the items open, Copy(Gear) when the worn items give other gear, the expiry timer's moves
////   Spend(from, ref, item, facts, gives) ─▶ Ask(Spending) (one store request: the spend and
////        what the item gives); its answer, saved or refused (a saved one also owes the item's use to the
////        type 80 slots that list it, as a saved generic unlock does): Copy(Items, answered: ref, before: one 0x085F
////        for each recipe the set lacked, the set having gained them), the objectives, the timer
////        (genesis_prime/shared/item/item_charge)
////   Event(from, facts, Died) ─▶ the seat left, and wear.death: the worn items lose durability
////        at once (0x1A7 each, the 0x247 of the loss, the copies), no store request: the next
////        place save holds the wear (genesis_prime/character/item/wear)
//// ```

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Breaks, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/generic_unlock
import genesis_prime/character/guild/guild
import genesis_prime/character/interaction
import genesis_prime/character/item/conversion
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/rune_edit
import genesis_prime/character/item/rune_install
import genesis_prime/character/item/satchel_move
import genesis_prime/character/item/wear
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/resource_convert.{type ResourceConvert}
import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/item_gives.{type ItemGives, ItemGives}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/copy.{BarsChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The answer to an ask of this feature (`character_ask.ItemReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.ItemReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadMovingItem(moving:, facts:, seq:, answer:) ->
      move_answered(state:, rules:, now:, moving:, facts:, seq:, answer:)
    character_ask.ReadMovingSatchel(moving:, facts:, seq:, answer:) ->
      satchel_move_answered(
        state:,
        rules:,
        now:,
        moving:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadChangingRunes(change:, facts:, seq:, answer:) ->
      runes_answered(state:, rules:, now:, change:, facts:, seq:, answer:)
    character_ask.ReadConverting(converting:, facts:, seq:, answer:) ->
      conversion_answered(
        state:,
        rules:,
        now:,
        converting:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadSpending(ref:, item:, spend:, facts:, gives:, answer:) ->
      spend_answered(
        state:,
        rules:,
        now:,
        ref:,
        item:,
        spend:,
        facts:,
        gives:,
        answer:,
      )
    character_ask.ReadUnlockingGeneric(item:, spend:, entries:, answer:) ->
      generic_unlock_answered(
        state:,
        rules:,
        now:,
        item:,
        spend:,
        entries:,
        answer:,
      )
    character_ask.ExpiryUnanswered(text:) -> #(state, [
      Log(level: LogWarning, text:),
      ..holding_step.items_asked_later()
    ])
  }
}

/// The client's 0x0182, 0x017D, 0x0149 or 0x00B6: a refusal is answered at once, an accepted
/// change asks the store, and the intent stays unsettled until the answer.
pub fn moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: inventory.Asked,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let named = case asked {
    inventory.MoveRequested(request:) ->
      list.append(
        character_step.guid_at(state:, place: request.from),
        character_step.guid_at(state:, place: request.to),
      )
    inventory.SplitRequested(request:) -> [request.item_guid]
    inventory.DeleteRequested(request:) ->
      character_step.guid_at(state:, place: request.place)
    inventory.BankMoveRequested(request:) -> [request.item_guid]
  }
  use <- character_step.unless_offered(state:, guids: named, refused: fn(guid) {
    character_step.intent_refused(
      state:,
      seq:,
      frame: character_step.busy_frame(guid),
    )
  })
  case
    inventory.take(
      items: state.items,
      life: facts.life,
      tables:,
      wearer: character_step.wearer_of(state:, rules:, place: facts.place),
      allowed: character_step.allowances_of(state:, rules:),
      bank: interaction.bank_held(
        window: state.window,
        player: character_step.standing_of(state:, place: facts.place),
        facts:,
        tables:,
      ),
      now_unix_ms: step.unix_milliseconds(now:),
      asked:,
    )
  {
    Ok(inventory.Refused(effects:)) -> {
      let #(logs, frames) = holding_step.inventory_effects(effects:)
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    Ok(inventory.Asks(moving:)) ->
      character_step.asks_store(
        state:,
        request: inventory.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingItem(moving:, facts:, seq: Some(seq)),
      )
    Error(refusal) -> #(state, [Breaks(text: inventory.describe(refusal:))])
  }
}

/// The client's 0x012A or 0x0184: a refusal is answered at once, an accepted move asks the store,
/// and the intent stays unsettled until the answer.
pub fn satchel_moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: satchel_move.Asked,
) -> #(State, List(Out)) {
  let named = case asked {
    satchel_move.MoveInAsked(request:) -> [request.item_guid]
    satchel_move.MoveOutAsked(..) -> []
  }
  use <- character_step.unless_offered(state:, guids: named, refused: fn(guid) {
    character_step.intent_refused(
      state:,
      seq:,
      frame: character_step.busy_frame(guid),
    )
  })
  case
    satchel_move.take(
      items: state.items,
      materials: state.materials,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      asked:,
    )
  {
    Ok(satchel_move.Refused(effects:)) -> {
      let #(logs, frames) = holding_step.inventory_effects(effects:)
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    Ok(satchel_move.Asks(moving:)) ->
      character_step.asks_store(
        state:,
        request: satchel_move.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingSatchel(moving:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: inventory.describe(refusal:))])
  }
}

/// The client's 0x00D7: a refusal is logged, a full bag is told as Item_InventoryFull, and a
/// conversion that passes is one save of the store. A stack offered in the open trade is not
/// taken.
pub fn conversion_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: ResourceConvert,
) -> #(State, List(Out)) {
  case
    conversion.decide(
      request:,
      window: interaction.converter_held(
        window: state.window,
        player: character_step.standing_of(state:, place: facts.place),
        facts:,
        tables: rules.tables,
      ),
      holdings: conversion_holdings(state:, rules:, now:),
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    Error(conversion.NoRoom(item_guid: Some(guid), ..) as refusal) ->
      character_step.answered_intent(
        state:,
        seq:,
        logged: [
          Log(level: LogWarning, text: conversion.describe(refusal:)),
        ],
        frames: [inventory.failed(guid:, code: inventory.inventory_full)],
      )
    Error(refusal) ->
      character_step.intent_dropped(
        state:,
        seq:,
        text: conversion.describe(refusal:),
      )
    Ok(converting) -> {
      let state = State(..state, logged: converting.logged)
      character_step.unless_offered(
        state:,
        guids: list.map(converting.taken, fn(stack) { stack.item_guid }),
        refused: fn(guid) {
          character_step.intent_refused(
            state:,
            seq:,
            frame: character_step.busy_frame(guid),
          )
        },
        taken: fn() {
          character_step.asks_store(
            state:,
            request: store.Items(store.ConvertResource(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              taken: converting.taken,
              satchel: converting.satchel,
              placed: converting.placed,
              currencies: converting.currencies,
              account_currencies: converting.account_currencies,
              reputations: converting.reputations,
            )),
            kind: character_ask.Converting(converting:, facts:, seq:),
          )
        },
      )
    }
  }
}

/// What the character holds that a conversion reads and changes.
fn conversion_holdings(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> conversion.Holdings {
  conversion.Holdings(
    items: state.items,
    materials: state.materials,
    currencies: state.currencies,
    account_currencies: state.account_currencies,
    standings: state.standings,
    base_faction: state.loaded.faction_id,
    logged: state.logged,
    bonus: guild.bonus(
      state: state.guild,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
  )
}

/// The player died: each worn item that holds durability loses a share of it at once, the
/// client is told and the unit is given the items and, when one broke, its gear
/// (`items_left`). The store is asked nothing, so a death never waits for it: the next place
/// save writes the wear, and a move of the item before that writes it with the place
/// (`store.ItemMove`). Nothing worn with durability left does nothing.
pub fn worn_by_death(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let percent = rules.numbers.gear_death_loss_percent
  case wear.taken(tables: rules.tables, items: state.items, percent:) {
    [] -> #(state, [])
    worn -> {
      let held_before = state.items
      let #(items, effects) =
        wear.death(
          tables: rules.tables,
          items: held_before,
          worn:,
          amount: int.to_float(percent) /. 100.0,
          unit_id: facts.own_unit_id,
        )
      let #(logs, frames) = character_step.trade_effects(effects:)
      holding_step.items_left(
        state:,
        rules:,
        now:,
        facts:,
        seq: None,
        left: ItemsLeft(
          logs:,
          frames:,
          items:,
          currencies: state.currencies,
          buyback: state.buyback,
          spend_answered: None,
          timer: fn(held) {
            holding_step.items_timer(before: held_before, after: held, now:)
          },
        ),
      )
    }
  }
}

/// The item expiry timer fired: the first held item whose moment has come is deleted as the
/// player's own delete is, with the reason Expired. A firing before the earliest moment, or
/// after the item left, only starts the timer again. A paused player is asked nothing, as the
/// claim made again starts the timer, and neither is one who camps or leaves, from the pull of the
/// unit's report on: the delete would take its time from the end's, and the next entry's load
/// deletes the item (`delete_expired_character_items.sql`).
pub fn expiring(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: character_step.stay_held(state:),
    return: #(state, []),
  )
  case
    item_expiry.due(
      items: state.items,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    [] -> refunds_closed(state:, now:)
    [item, ..] -> {
      let moving = inventory.expiring(items: state.items, item:)
      character_step.asks_store(
        state:,
        request: inventory.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingItem(moving:, facts:, seq: None),
      )
    }
  }
}

/// The item timer fired with no item run out: each stack whose refund window has ended and
/// whose bit 3 is clear gets bit 3, held in memory only, and the unit is given the items with
/// one 0x567 for each (`item_refund.closed_at`); nothing is written, since the sale and the
/// load read the end moment. A firing that finds none only starts the timer again.
fn refunds_closed(state state: State, now now: Now) -> #(State, List(Out)) {
  let #(items, closed) =
    item_refund.closed_at(
      items: state.items,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  case closed {
    [] -> #(state, holding_step.items_restarted(items: state.items, now:))
    _ -> {
      let #(state, copied, _) =
        holding_step.items_copied(
          state: State(..state, items:),
          items:,
          before: list.map(closed, fn(item) {
            inventory.item_flags_changed_frame(
              guid: item.item_guid,
              item_flags: item.words.item_flags,
            )
          }),
        )
      #(state, list.append(copied, holding_step.items_restarted(items:, now:)))
    }
  }
}

/// The unit's `Spend`: the character looks up the item it holds under `item_guid`, applies
/// the spend rule to it (`item_charge.spend`) and asks the store (`Spending`). An item it no
/// longer holds, or one the rule spends nothing from, is answered with the true copy at once
/// (the unit writes the item's true frame): nothing is charged. A `ref` at or below
/// `spend_answered` is a bug of the unit and ends the connection.
pub fn spend_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  ref ref: Int,
  item_guid item_guid: Int,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
) -> #(State, List(Out)) {
  let held = item_lookup.held_with_guid(items: state.items, guid: item_guid)
  case ref > state.spend_answered, held {
    False, _ -> #(state, [
      Breaks(
        text: "the unit numbered a spend "
        <> int.to_string(ref)
        <> " at or below the last one answered, "
        <> int.to_string(state.spend_answered),
      ),
    ])
    True, None ->
      spend_unwritten(
        state:,
        ref:,
        why: "the character no longer holds the item "
          <> int.to_string(item_guid)
          <> ": its use is not charged",
      )
    True, Some(item) -> spend_asked(state:, rules:, ref:, item:, facts:, gives:)
  }
}

/// The spend of the item the character holds: the store is asked, unless the row takes nothing
/// or the character holds every spell the item gives (mounts, vanity pets, riding licences). The
/// unit refuses such an item at its press; one pressed before the unit heard of the spell arrives
/// here, and stays. No item gives a mount the character holds beside one it lacks, or one mount
/// twice: each of the 314 item spells that give a mount gives one (`mount_unlock_rows_test`). No
/// test reads the pet items' rows for that; one character uses them all in the item sweep.
fn spend_asked(
  state state: State,
  rules rules: Rules,
  ref ref: Int,
  item item: HeldItem,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(
    when: ability_book.holds_every(
      collected: state.collected,
      spell4_ids: gives.collected,
    ),
    return: fn() {
      spend_unwritten(
        state:,
        ref:,
        why: "the item "
          <> int.to_string(item.item_guid)
          <> " gives only spells the character holds: its use is not charged",
      )
    },
  )
  case spend_of_row(tables: rules.tables, item:) {
    Error(error) -> #(state, [
      Breaks(
        text: "the item row of the spend of the item "
        <> int.to_string(item.item_guid)
        <> " is missing: "
        <> string.inspect(error),
      ),
    ])
    Ok(spend) -> {
      case
        item_charge.request(
          spend:,
          item:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          gives:,
        )
      {
        Some(request) ->
          character_step.asks_store(
            state:,
            request:,
            kind: character_ask.Spending(ref:, item:, spend:, facts:, gives:),
          )
        None ->
          spend_unwritten(
            state:,
            ref:,
            why: "the item "
              <> int.to_string(item.item_guid)
              <> " spends nothing: its use is not charged",
          )
      }
    }
  }
}

/// What one use of `item` spends, by the item's row.
fn spend_of_row(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Result(item_charge.Spend, item_property.ItemPropertyError) {
  use stack_limit <- result.try(item_property.stack_limit(
    tables:,
    item2_id: item.item2_id.value,
  ))
  use max_charges <- result.map(item_property.max_charges(
    tables:,
    item2_id: item.item2_id.value,
  ))
  item_charge.spend(item:, stack_limit:, max_charges:)
}

/// A spend the character answers without a write: the items as they are, in a copy that names
/// `ref`, and a warning with `why`.
fn spend_unwritten(
  state state: State,
  ref ref: Int,
  why why: String,
) -> #(State, List(Out)) {
  let state = State(..state, spend_answered: ref)
  let #(state, copied, _) =
    holding_step.items_copied(state:, items: state.items, before: [])
  #(state, [Log(level: LogWarning, text: why), ..copied])
}

/// The store's answer to the spend of `ref`: `ItemsSaved` lowers or removes the item in the
/// character's items; `ItemsNotSaved` and `SaveRefused` leave them and log. Each sets
/// `spend_answered` to `ref` and sends the items copy that names it (no frame of its own), then
/// what the held items now open for the objectives, the gear copy and the item expiry timer.
/// An answer that is none of a spend's ends the connection; a store that failed never reaches
/// here, the table ends the connection with reason 8 and the charge stays.
pub fn spend_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  ref ref: Int,
  item item: HeldItem,
  spend spend: item_charge.Spend,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what =
    "the spend of a charge of the item " <> int.to_string(item.item_guid)
  let answered = fn(state, items, logs, frames) {
    holding_step.items_left(
      state:,
      rules:,
      now:,
      facts:,
      seq: None,
      left: ItemsLeft(
        logs:,
        frames:,
        items:,
        currencies: state.currencies,
        buyback: state.buyback,
        spend_answered: Some(ref),
        timer: fn(held) {
          holding_step.items_timer(before: state.items, after: held, now:)
        },
      ),
    )
  }
  case answer {
    store.ItemsSaved -> {
      let #(taught, logs, frames) =
        recipes_taught(state:, rules:, teaches: gives.recipes, because: what)
      let #(given, broken, gained) =
        collected_gained(
          state: taught,
          rules:,
          spell4_ids: gives.collected,
          because: what,
        )
      let #(spent, outs) =
        answered(
          character_step.achievements_owed_by(state: given, rules:, subjects: [
            achievement_earn.ItemUsed(item.item2_id.value),
          ]),
          item_charge.spent(items: state.items, item:, spend:).0,
          list.append(logs, broken),
          list.append(frames, gained),
        )
      let #(opened, told) =
        action_sets_opened(state: spent, rules:, sets: gives.action_sets)
      #(opened, list.append(outs, told))
    }
    store.ItemsNotSaved ->
      answered(
        state,
        state.items,
        [
          Log(
            level: LogWarning,
            text: what
              <> ": a later login holds the character, or the item is not as the server holds it",
          ),
        ],
        [],
      )
    store.SaveRefused(constraint:) ->
      answered(
        state,
        state.items,
        [
          Log(
            level: LogError,
            text: what
              <> ": the store refused the change by the constraint "
              <> constraint,
          ),
        ],
        [],
      )
    store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) -> #(state, [
      Ends(
        level: LogError,
        text: what <> ": the answer is none a spend asked for",
      ),
    ])
  }
}

/// The action sets a stored spend opened: the character holds them, and each that was not open
/// goes to the unit with its 0x019D, in the copy of the bars its prerequisites read. None
/// that is new: nothing.
fn action_sets_opened(
  state state: State,
  rules rules: Rules,
  sets sets: List(Int),
) -> #(State, List(Out)) {
  let class_bar = rules.loadout.abilities
  case limited_action_set.with_opened(saved: state.action_sets, sets:) {
    #(_, []) -> #(state, [])
    #(saved, new) -> {
      let #(state, out, _) =
        character_step.copy_sent(
          state: State(..state, action_sets: saved),
          change: BarsChanged(bars: limited_action_set.held_bars(
            saved:,
            class_bar:,
          )),
          before: limited_action_set.opened_frames(
            saved:,
            sets: new,
            class_bar:,
          ),
        )
      #(state, [out])
    }
  }
}

/// The set with the recipes a saved spend taught, the log lines of any the table has no row for
/// (the unit judged them, so one is a fault of the tables), and one 0x085F for each recipe the
/// set lacked before the answer, in order: a recipe the set holds is told nothing
/// (`schematic_book`). Each recipe told is owed to the achievements whose slots name it
/// (`achievements_owed_by`), so the end of the input ticks them in one ask.
pub fn recipes_taught(
  state state: State,
  rules rules: Rules,
  teaches teaches: List(Int),
  because because: String,
) -> #(State, List(Out), List(Frame)) {
  let taught =
    schematic_book.taught(
      known: state.schematics,
      tables: rules.tables,
      recipes: teaches,
      places: places_of(state:),
    )
  let logs = case taught.dropped {
    [] -> []
    dropped -> [
      Log(
        level: LogWarning,
        text: because
          <> " taught recipes: "
          <> schematic_book.dropped_text(dropped:),
      ),
    ]
  }
  #(
    character_step.achievements_owed_by(
      state: State(..state, schematics: taught.known),
      rules:,
      subjects: list.map(taught.told, fn(message) {
        achievement_earn.Schematic(
          tradeskill_schematic2_id: message.tradeskill_schematic2_id,
        )
      }),
    ),
    logs,
    list.map(taught.told, fn(message) { schematic_book.frame(message:) }),
  )
}

/// The collected spells a saved item use gave: the character holds them from here on, and the
/// client is told them (`ability_book_frame.collected`), then the chat line of each mount and
/// vanity pet, so that the Mount key and the collection window find it in the book. A riding
/// licence has no chat line.
fn collected_gained(
  state state: State,
  rules rules: Rules,
  spell4_ids spell4_ids: List(Int),
  because because: String,
) -> #(State, List(Out), List(Frame)) {
  case
    ability_book.collected_added(
      tables: rules.tables,
      held: state.collected,
      spell4_ids:,
    )
  {
    Error(spell4_id) -> #(
      state,
      [
        Breaks(
          text: because
          <> " gave the spell "
          <> int.to_string(spell4_id)
          <> ", which has no Spell4 row",
        ),
      ],
      [],
    )
    Ok(gained) -> #(
      State(..state, collected: list.append(state.collected, gained)),
      [],
      list.append(
        ability_book_frame.collected(
          character_number: store.character_id_number(state.loaded.character_id),
          collected: gained,
        ),
        list.filter_map(gained, ability_book_frame.unlocked),
      ),
    )
  }
}

/// The store answered a move, a merge, a split or a delete. An item that ran out is deleted by
/// the timer's own ask: the timer goes on to the next moment, or tries again later when the
/// store refused the delete (`inventory.answered` says what each answer leaves).
pub fn move_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  moving moving: inventory.Moving,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, effects) =
    inventory.answered(
      tables: rules.tables,
      items: state.items,
      moving:,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = holding_step.inventory_effects(effects:)
  let timer = case moving.change {
    inventory.Deleted(by: inventory.RemovedByExpiry, ..) ->
      case answer {
        store.ItemsSaved | store.ItemsNotSaved -> fn(held) {
          holding_step.items_restarted(items: held, now:)
        }
        store.SaveRefused(..)
        | store.ItemMade(..)
        | store.StacksMade(..)
        | store.Bought(..)
        | store.Sold(..)
        | store.TurnedIn(..)
        | store.DailyLoginClaimed(..)
        | store.RewardTrackClaimed(..)
        | store.RewardTrackAlreadyClaimed(..)
        | store.DailyLoginAlreadyClaimed(..)
        | store.CurrencySet(..) -> fn(_) { holding_step.items_asked_later() }
      }
    inventory.Moved(..)
    | inventory.Merged(..)
    | inventory.Split(..)
    | inventory.Deleted(by: inventory.RemovedByPlayer, ..) -> fn(held) {
      holding_step.items_timer(before: held_before, after: held, now:)
    }
  }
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
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer:,
    ),
  )
}

/// The store answered a move of crafting material: the items and the satchel's counts it left
/// are held, and the client is told.
pub fn satchel_move_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  moving moving: satchel_move.Moving,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, materials, effects) =
    satchel_move.answered(
      tables: rules.tables,
      items: state.items,
      materials: state.materials,
      moving:,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = holding_step.inventory_effects(effects:)
  holding_step.items_left(
    state: State(..state, materials:),
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) {
        holding_step.items_timer(before: held_before, after: held, now:)
      },
    ),
  )
}

/// 0x085B: the runes put into the slots of an item. A request the rule accepts is saved by
/// the store before anything is told; any other is answered at once with its 0x085D and
/// changes nothing. An item offered in the open trade is refused as busy.
pub fn rune_fill_requested(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  message message: RuneInstallRequest,
) -> #(State, List(Out)) {
  use <- character_step.unless_offered(
    state:,
    guids: [message.item_guid],
    refused: fn(guid) {
      character_step.intent_refused(
        state:,
        seq:,
        frame: character_step.busy_frame(guid),
      )
    },
  )
  rune_change_judged(
    state:,
    rules:,
    facts:,
    seq:,
    judged: rune_install.plan(
      tables: rules.tables,
      items: state.items,
      offered: trade.offered(trade: state.trade, items: state.items),
      wearer: character_step.wearer_of(state:, rules:, place: facts.place),
      guid: message.item_guid,
      ids: message.rune_item_ids,
    ),
  )
}

/// 0x0859, 0x085A and 0x085C: a slot added to an item, emptied or rerolled. A request that
/// rolls an element draws it first; then it goes as a fill does (`rune_fill_requested`).
pub fn rune_slot_asked(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  asked asked: rune_edit.Asked,
) -> #(State, List(Out)) {
  character_step.draws_or(
    state:,
    count: rune_edit.entropy_needed(asked:),
    waiting: character.WaitingRuneSlot(asked:, facts:, seq:),
    otherwise: rune_slot_drawn(
      state: _,
      rules:,
      asked:,
      facts:,
      seq:,
      entropy: <<>>,
    ),
  )
}

pub fn rune_slot_drawn(
  state state: State,
  rules rules: Rules,
  asked asked: rune_edit.Asked,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  use <- character_step.unless_offered(
    state:,
    guids: [asked.item_guid],
    refused: fn(guid) {
      character_step.intent_refused(
        state:,
        seq:,
        frame: character_step.busy_frame(guid),
      )
    },
  )
  rune_change_judged(
    state:,
    rules:,
    facts:,
    seq:,
    judged: rune_edit.plan(
      tables: rules.tables,
      items: state.items,
      currencies: state.currencies,
      asked:,
      entropy:,
    ),
  )
}

/// A judged rune request: an accepted change is asked of the store, and a refusal answered.
fn rune_change_judged(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  judged judged: Result(rune_install.Change, rune_install.Refusal),
) -> #(State, List(Out)) {
  case judged {
    Ok(change) ->
      character_step.asks_store(
        state:,
        request: rune_install.request(
          change:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.ChangingRunes(change:, facts:, seq:),
      )
    Error(refusal) ->
      case rune_install.reply(refusal:) {
        rune_install.Told(frame:) ->
          character_step.intent_refused(state:, seq:, frame:)
        rune_install.Broke(text:) -> #(state, [Breaks(text:)])
      }
  }
}

/// The store answered a rune request's change: what the answer leaves is held and told
/// (`rune_install.answered`). An answer no rune change settles on ends the connection, the
/// state kept.
pub fn runes_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  change change: rune_install.Change,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  case
    rune_install.answered(
      tables: rules.tables,
      change:,
      items: state.items,
      currencies: state.currencies,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    Error(Nil) ->
      holding_step.items_answer_ends(
        state:,
        named: rune_install.named(change:),
        answer:,
        held: "the item, the runes and the credits",
        asked: "a rune change",
      )
    Ok(rune_install.Answered(items:, currencies:, effects:)) -> {
      let #(logs, frames) = holding_step.inventory_effects(effects:)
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
  }
}

/// The store answered a conversion's save. A save it did not make changes nothing: the client
/// is told DbFailure of the stack taken, when an item was, and the log says why.
pub fn conversion_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  converting converting: conversion.Converting,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let not_saved = fn(why) {
    character_step.answered_intent(
      state:,
      seq:,
      logged: [
        Log(
          level: LogWarning,
          text: "the conversion was not saved, so nothing changes: " <> why,
        ),
      ],
      frames: case conversion.source_guid(converting:) {
        Some(guid) -> [inventory.failed(guid:, code: inventory.db_failure)]
        None -> []
      },
    )
  }
  case answer {
    store.StacksMade(made:) ->
      conversion_saved(state:, rules:, now:, converting:, facts:, seq:, made:)
    store.ItemsNotSaved ->
      not_saved(
        "a later login holds the character, or what it takes and gives is not as held",
      )
    store.SaveRefused(constraint:) ->
      not_saved("the store refused it by the constraint " <> constraint)
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the conversion",
        answer:,
        held: "what it takes and gives",
        asked: "a conversion",
      )
  }
}

/// The saved conversion: every holding changes together and the client is told.
fn conversion_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  converting converting: conversion.Converting,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let held_before = state.items
  let after =
    conversion.applied(
      holdings: conversion_holdings(state:, rules:, now:),
      converting:,
      made:,
    )
  let state =
    character_step.achievements_owed_by(
      state: State(
        ..state,
        materials: after.materials,
        account_currencies: after.account_currencies,
        standings: after.standings,
      ),
      rules:,
      subjects: holding_step.standings_reached(converting.gains),
    )
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs: [],
      frames: conversion.frames(
        converting:,
        made:,
        tables: rules.tables,
        now_unix_ms: step.unix_milliseconds(now:),
      ),
      items: after.items,
      currencies: after.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) {
        holding_step.items_timer(before: held_before, after: held, now:)
      },
    ),
  )
}

/// What the character's hidden circles are read from.
pub fn places_of(state state: State) -> discovery.Places {
  discovery.Places(
    character_id: store.character_id_number(state.character_id),
    stored: state.hidden_centres,
  )
}

/// The client's unlock request for an item (0x0400), decided by `generic_unlock.decide`. A place
/// the client's own lookup never finds an item at is logged and answered with nothing. An item
/// with no set, and one whose entries the account holds, are answered with the result 2 and 0.
/// Any other asks the store to use up one of the item and give the account its entries together;
/// the frames wait for the answer.
pub fn generic_unlock_requested(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  request request: GenericUnlockRequest,
) -> #(State, List(Out)) {
  let place = request.place
  let answered = generic_unlock_result_told(state:, result: _)
  use <- character_step.unless_offered(
    state:,
    guids: character_step.guid_at(state:, place:),
    refused: fn(guid) {
      character_step.writing(state:, frames: [character_step.busy_frame(guid)])
    },
  )
  case
    generic_unlock.decide(
      tables: rules.tables,
      items: state.items,
      held: state.generic_unlocks,
      place:,
    )
  {
    generic_unlock.NotSent -> #(state, [
      Log(
        level: LogWarning,
        text: "the generic unlock request names the location "
          <> int.to_string(place.location)
          <> ", where the client's lookup of a held item finds none, so the client never sends it",
      ),
    ])
    generic_unlock.Invalid -> answered(generic_unlock.result_invalid)
    generic_unlock.AlreadyHeld ->
      answered(generic_unlock.result_already_acquired)
    generic_unlock.Grants(item:, entries:) ->
      generic_unlock_asked(state:, rules:, item:, entries:)
  }
}

/// The frame of a 0x0985 with `result`, told to the client alone.
fn generic_unlock_result_told(
  state state: State,
  result result: Int,
) -> #(State, List(Out)) {
  character_step.event_outs(
    state:,
    told: Told(..character_step.quiet, frames: [
      generic_unlock.result_frame(result:),
    ]),
  )
}

/// The store is asked to use up one of `item` and give the account `entries`. An item whose row
/// takes nothing to use up is a gap: the grant is not saved without a use, so it is answered as
/// invalid and logged.
fn generic_unlock_asked(
  state state: State,
  rules rules: Rules,
  item item: HeldItem,
  entries entries: List(Int),
) -> #(State, List(Out)) {
  case spend_of_row(tables: rules.tables, item:) {
    Error(error) -> #(state, [
      Breaks(
        text: "the item row of the generic unlock of the item "
        <> int.to_string(item.item_guid)
        <> " is missing: "
        <> string.inspect(error),
      ),
    ])
    Ok(spend) -> {
      case
        item_charge.request(
          spend:,
          item:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          gives: ItemGives(..item_gives.nothing, account_unlocks: entries),
        )
      {
        Some(request) ->
          character_step.asks_store(
            state:,
            request:,
            kind: character_ask.UnlockingGeneric(item:, spend:, entries:),
          )
        None -> {
          let #(state, told) =
            generic_unlock_result_told(
              state:,
              result: generic_unlock.result_invalid,
            )
          #(state, [
            Log(
              level: LogWarning,
              text: "the item "
                <> int.to_string(item.item_guid)
                <> " has a generic unlock but its row holds no charges to use up, so the unlock is not given",
            ),
            ..told
          ])
        }
      }
    }
  }
}

/// The store answered the generic unlock of `item`. Saved: the item is lowered or removed in the
/// character's items, the account holds the entries, and the client is told the item's change,
/// each entry (0x0982) and the result 1, in that order, and the use of the item is owed to the
/// achievements whose type 80 slots list it. Any other answer ends the connection, the state kept.
pub fn generic_unlock_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  item item: HeldItem,
  spend spend: item_charge.Spend,
  entries entries: List(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ItemsSaved -> {
      let before = state.items
      let #(items, item_frame) = item_charge.spent(items: before, item:, spend:)
      let held =
        list.append(
          state.generic_unlocks,
          list.filter(entries, fn(entry) {
            !list.contains(state.generic_unlocks, entry)
          }),
        )
      let state =
        character_step.achievements_owed_by(
          state: State(..state, items:, generic_unlocks: held),
          rules:,
          subjects: [achievement_earn.ItemUsed(item.item2_id.value)],
        )
      let #(state, copied, _) =
        holding_step.items_copied(state:, items:, before: [])
      let #(state, told) =
        character_step.event_outs(
          state:,
          told: Told(
            ..character_step.quiet,
            frames: list.append(
              option.values([item_frame]),
              generic_unlock.granted_frames(entries:),
            ),
          ),
        )
      #(
        state,
        list.flatten([
          copied,
          told,
          holding_step.items_timer(before:, after: items, now:),
        ]),
      )
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the generic unlock of the item "
          <> int.to_string(item.item_guid),
        answer:,
        held: "the item or the account's unlocks",
        asked: "a generic unlock",
      )
  }
}
