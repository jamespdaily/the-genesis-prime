//// The character's action sets and AMPs: the builder's save, the switch of a set and the reset
//// of the AMPs.
////
//// ```
////   Forwarded(seq, ActionSetSaved, facts) ─▶ the builder's rule judges it
////        bars changed ─▶ ToUnit(Copy(r+1, BarsChanged, before: the answer's frames)); Settled
////                        at the unit's Applied
////        unchanged    ─▶ ToLink(Settled(seq, the answer's frames)) at once
////   Forwarded(seq, AmpReset, facts) ─▶ amp_reset.take: a refusal ─▶ a log line, Settled with no
////        frame; allowed ─▶ Ask(ResettingAmps) (one store request: the whole place save with the
////        remaining lists, and the credits); its answer: CurrencySet ─▶ Copy(Bars, before:
////        0x0152, 0x01A3, the lock's 0x019D, 0x01A0 and 0x0169, 0x0919), then at the unit's
////        Applied Settled; ItemsNotSaved and SaveRefused ─▶ a log line, Settled with no frame,
////        the state kept
////   Forwarded(seq, ActionSetSwitched, facts) ─▶ limited_action_set.switch: a refusal ─▶ a log
////        line, Settled(0x0175); allowed ─▶ Copy(Bars, before: 0x0175, 0x019D, 0x01A0, 0x0169,
////        0x01A3), then at the unit's Applied Settled; a set whose bar, tiers and AMPs are the
////        old set's ─▶ Settled with those frames and no copy
//// ```

import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/amp_reset
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/ability/rental_step
import genesis_prime/character/barrier
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsFrame, AsLine}
import genesis_prime/character/item/currency
import genesis_prime/character/save_step
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  type ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/unit/copy.{BarsChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{Some}

/// The answer to an ask of this feature (`character_ask.AbilityReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.AbilityReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadResettingAmps(saved:, frames:, seq:, answer:) ->
      amp_reset_answered(state:, rules:, saved:, frames:, seq:, answer:)
    character_ask.ReadEndingRentals(spell4_ids:, answer:) ->
      rental_step.ended(state:, now:, spell4_ids:, answer:)
    character_ask.RentalsUnanswered(text:) ->
      rental_step.unended(state:, why: text)
  }
}

/// The client's 0x0151, judged by `amp_reset.take` against the level, the credits, the life and
/// the fight and the AMPs the active set holds. A refusal is logged and answered with nothing. An
/// accepted reset asks the store to save the lists it leaves and the credits left as one change:
/// the whole place save, numbered above every save before it so that an older one retried does
/// not write the removed AMPs back. The lists wait in the ask and enter the state once saved.
pub fn amp_reset_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: AmpResetRequest,
) -> #(State, List(Out)) {
  let held_credits = currency.credits(currencies: state.currencies)
  let player =
    amp_reset.Player(
      level: state.loaded.level,
      class_id: state.loaded.class_id,
      credits: held_credits,
      dead: facts.life.dead,
      in_combat: facts.life.in_combat,
      active_set: limited_action_set.active_set(saved: state.action_sets),
    )
  case
    amp_reset.take(
      specs: amp_spec.specs(tables: rules.tables),
      player:,
      request:,
      held: limited_action_set.held_amps(
        saved: state.action_sets,
        set: player.active_set,
      ),
    )
  {
    Error(refusal) ->
      character_step.intent_dropped(
        state:,
        seq:,
        text: "an AMP reset is refused: " <> amp_reset.describe(refusal:),
      )
    Ok(reset) -> {
      let #(saved, locks) =
        limited_action_set.reset(
          tiers: spell_tier.tiers(tables: rules.tables),
          player: builder_player(state:, rules:, facts:),
          saved: state.action_sets,
          class_bar: rules.loadout.abilities,
          remaining: reset.remaining,
        )
      let report =
        save_step.written_report(
          state:,
          place: facts.place,
          health: Some(facts.life.saved_health),
        )
      let #(saves, place_save) =
        save_step.report_save(
          state: State(..state, action_sets: saved),
          rules:,
          now:,
          report:,
        )
      let kind =
        character_ask.ResettingAmps(
          saved:,
          frames: list.append(amp_reset.answer(reset:), locks),
          seq:,
        )
      let request =
        store.Items(store.ResetAmps(
          place_save:,
          credits_held: held_credits,
          credits_after: held_credits - reset.cost,
        ))
      #(
        State(
          ..state,
          saves: character.forget_acknowledged(saves:),
          asking: Some(kind),
          report: Some(report),
        ),
        [Ask(request:, kind:)],
      )
    }
  }
}

/// The store answered an AMP reset. Saved: the lists and the credits are the ones it wrote, and
/// the unit gets the bars with the reset's frames to write first, 0x0919 last; the intent is
/// settled when the unit applied them. Not saved: a line, nothing changes or is sent, and the
/// intent is settled at once.
pub fn amp_reset_answered(
  state state: State,
  rules rules: Rules,
  saved saved: limited_action_set.Saved,
  frames frames: List(Frame),
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.CurrencySet(amount:) -> {
      let state =
        State(
          ..state,
          action_sets: saved,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: currency.credits_type,
            total: amount,
          ),
        )
      let bars =
        limited_action_set.held_bars(saved:, class_bar: rules.loadout.abilities)
      let #(state, out, wait) =
        character_step.copy_sent(
          state:,
          change: BarsChanged(bars:),
          before: list.append(frames, [
            currency.changed_frame(
              currency_type_id: currency.credits_type,
              total: amount,
            ),
          ]),
        )
      character_step.intent_settled(
        state:,
        seq:,
        before: [out],
        frames: [],
        told: character_step.quiet,
        copied: [wait],
      )
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) -> {
      let #(state, lines) =
        character_step.currency_set_missed(
          state:,
          what: "the AMP reset",
          answer:,
        )
      character_step.intent_settled(
        state:,
        seq:,
        before: lines,
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
    }
  }
}

/// The ability builder's save, judged against the level, the points, the book, and the life
/// and combat the facts hold.
pub fn bars_saved(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  save save: ActionSetSave,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let tables = rules.tables
  limited_action_set.take(
    unlocks: limited_action_set.unlocks(tables:),
    tiers: spell_tier.tiers(tables:),
    amps: amp_spec.specs(tables:),
    player: builder_player(state:, rules:, facts:),
    saved: state.action_sets,
    class_bar: rules.loadout.abilities,
    save:,
  )
  |> sets_answered(state:, rules:, seq:, judged: _)
}

/// The client's 0x0174, judged against the open sets and the life and combat the facts hold.
pub fn set_switched(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  request request: ActionSetSwitchRequest,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  limited_action_set.switch(
    tiers: spell_tier.tiers(tables: rules.tables),
    player: builder_player(state:, rules:, facts:),
    saved: state.action_sets,
    class_bar: rules.loadout.abilities,
    index: request.action_set_index,
  )
  |> sets_answered(state:, rules:, seq:, judged: _)
}

/// The end of a save and of a switch of the action sets, from what the rule `judged`. The answer
/// goes with the copy of the bars when what the unit reads changes, so it is written before the
/// standing spells the new AMPs start; when that does not change, it settles the intent at once.
fn sets_answered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  judged judged: #(limited_action_set.Saved, List(limited_action_set.Effect)),
) -> #(State, List(Out)) {
  let #(saved, effects) = judged
  let #(logs, answer, _) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        limited_action_set.Send(frame:) -> AsFrame(frame:)
        limited_action_set.Log(level:, text:) -> AsLine(level:, text:)
      }
    })
  let class_bar = rules.loadout.abilities
  let bars = limited_action_set.held_bars(saved:, class_bar:)
  let changed =
    bars != limited_action_set.held_bars(saved: state.action_sets, class_bar:)
  let state = State(..state, action_sets: saved)
  case changed {
    False -> {
      let #(barrier, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: [],
          frames: answer,
        )
      #(
        State(..state, barrier:),
        list.append(logs, character_step.released(release:)),
      )
    }
    True -> {
      let #(state, out, wait) =
        character_step.copy_sent(
          state:,
          change: BarsChanged(bars:),
          before: answer,
        )
      let #(barrier, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: [wait],
          frames: [],
        )
      #(
        State(..state, barrier:),
        list.flatten([logs, [out], character_step.released(release:)]),
      )
    }
  }
}

/// The player the action sets' rules read: the level with its points, book and gates, and the
/// life and fight of the facts.
fn builder_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> limited_action_set.Player {
  let tables = rules.tables
  let level = state.loaded.level
  limited_action_set.Player(
    level:,
    class_id: state.loaded.class_id,
    points_total: ability_points.total(tables:, level:),
    book: ability_book.book(tables:, loadout: rules.loadout, level:),
    gates: ability_book.gates(loadout: rules.loadout, level:),
    dead: facts.life.dead,
    in_combat: facts.life.in_combat,
  )
}
