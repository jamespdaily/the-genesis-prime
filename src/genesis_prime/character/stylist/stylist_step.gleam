//// The character's steps for a look bought at a stylist: the client's 0x144 is judged
//// (`stylist.judged`), the store is asked to keep the change, and the saved look is paid for and
//// copied to the unit. A saved new race or sex ends the play as a camp does.
////
//// ```
//// client ── 0x144 ──▶ unit ── facts ──▶ character ── SaveNewLook ──▶ store
////                                        character ◀── NewLookSaved ──┘
////            the same body: 0x919 and `BodyChanged` ──▶ unit ── 0x933, 0x931
////      another race or sex: the new total, then `save_step` (`Camped`) ──▶ 0x594
//// ```

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/interaction
import genesis_prime/character/save_step
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/stylist_asked.{type StylistAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/appearance
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/copy.{BodyChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/string

/// The client asked for a new look. A request the window could not send, or one of a player on
/// its way out, is logged and dropped.
pub fn asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: StylistAsked,
) -> #(State, List(Out)) {
  let stylist_asked.NewLookRequest(message:) = asked
  use <- bool.lazy_guard(character_step.on_its_way_out(state:), fn() {
    character_step.intent_dropped(
      state:,
      seq:,
      text: "a new look was refused: the player leaves its map, is paused or camps",
    )
  })
  let window_held =
    interaction.unit_window_held(
      window: state.window,
      kind: interaction.stylist_kind,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
    )
  case
    stylist.judged(
      tables: rules.tables,
      window_held:,
      character: state.loaded,
      currencies: state.currencies,
      account_currencies: state.account_currencies,
      request: message,
    )
  {
    Error(refusal) ->
      character_step.intent_dropped(
        state:,
        seq:,
        text: "a new look was refused: " <> string.inspect(refusal),
      )
    Ok(change) ->
      character_step.asks_store(
        state,
        request: store.Stylist(store.SaveNewLook(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          new_body: change.new_body,
          look: change.look,
          bones: change.bones,
          paid: change.paid,
        )),
        kind: character_ask.Styling(change:, seq:),
      )
  }
}

/// The store answered the save of a new look: saved, the character holds it and the credits or
/// tokens are paid; the unit is copied the new look, or a new race or sex ends the play; else
/// nothing changes.
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  change change: stylist.Change,
  answer answer: store.StylistAnswer,
) -> #(State, List(Out)) {
  let nothing = fn(level, text) {
    character_step.intent_settled(
      state:,
      seq:,
      before: [Log(level:, text:)],
      frames: [],
      told: character_step.quiet,
      copied: [],
    )
  }
  case answer {
    store.NewLookSaved -> {
      let loaded =
        store.Character(..state.loaded, look: change.look, bones: change.bones)
      let loaded = case change.new_body {
        Some(store.NewBody(race_id:, sex:)) ->
          store.Character(..loaded, race_id:, gender: sex)
        None -> loaded
      }
      let #(state, frames) =
        character_step.paid_for(
          state: State(..state, loaded:),
          paid: change.paid,
        )
      case change.new_body {
        Some(_) -> left_for_select(state:, rules:, now:, seq:, frames:)
        None -> body_copied(state:, rules:, seq:, change:, frames:)
      }
    }
    store.NewLookNotSaved ->
      nothing(
        LogWarning,
        "the save of a new look saved nothing: a later login holds the character, or what pays is not held",
      )
    store.NewLookRefused(constraint:) ->
      nothing(
        LogError,
        "the save of a new look was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      )
  }
}

/// The unit is copied the body the new look draws; the frames are written once it applied it.
fn body_copied(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  change change: stylist.Change,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, out, wait) =
    character_step.copy_sent(
      state:,
      change: BodyChanged(
        visuals: appearance.character_body_visuals(
          index: appearance.index(tables: rules.tables),
          character: state.loaded,
        ),
        bones: change.bones,
      ),
      before: frames,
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

/// A new race or sex is taken by the next entry alone, so the player leaves for character select
/// by the camp's own finish, at once and in combat too: a marked server guess. A unit, its
/// viewers and the services then never change a race, and the client builds its own frame anew.
fn left_for_select(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, settled) =
    character_step.intent_settled(
      state:,
      seq:,
      before: [],
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  let #(state, camp) =
    save_step.asked(state:, rules:, now:, then: after_save.Camped)
  #(state, list.append(settled, camp))
}
