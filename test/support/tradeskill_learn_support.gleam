//// A character's learn of a tradeskill as the link and the shell would hand it to the rule: the
//// client's click with its intent number, the store's answer, and a whole learn that the store
//// saves.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/platform/store/store.{
  type HeldTradeskill, ForTradeskills, HeldTradeskill, TradeskillsSaved,
}
import gleam/dict
import gleam/option.{None, Some}
import support/facts_support

/// What the profession records say of a character with no talent point and no pick.
pub fn no_talents() -> tradeskill_book.Talents {
  tradeskill_book.Talents(points: dict.new(), picks: dict.new())
}

/// The client's learn of `learn_id` (dropping `replaced_id`, 0 for none), as the link hands it
/// to the character with its intent number, from a trainer window that lists `learn_id`: the
/// learn rule's own refusals are what the caller's rows reach, and the window's gate has rows
/// of its own (`tradeskill_trainer_gate_test`).
pub fn clicked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  learn_id learn_id: Int,
  replaced_id replaced_id: Int,
) -> #(State, List(Out)) {
  clicked_from(
    state: character.State(
      ..state,
      window: Some(
        interaction.Trainer(
          tradeskill_trainer.Opened(unit_id: 0, listed: [
            TradeskillId(learn_id),
          ]),
        ),
      ),
    ),
    rules:,
    seq:,
    learn_id:,
    replaced_id:,
  )
}

/// The client's learn of `learn_id` (dropping `replaced_id`, 0 for none), judged with the window
/// `state` holds.
pub fn clicked_from(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  learn_id learn_id: Int,
  replaced_id replaced_id: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq:,
      intent: intent_character.TradeskillLearn(
        learn: TradeskillId(learn_id),
        replaced: case replaced_id {
          0 -> None
          id -> Some(TradeskillId(id))
        },
      ),
      facts: facts_support.none(),
    ),
  )
}

/// What the shell tells the character when its ask ended in `outcome`.
pub fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome),
  )
}

/// The character after a learn the store saved: the click, then the answer `TradeskillsSaved`.
pub fn learned(
  state state: State,
  rules rules: Rules,
  learn_id learn_id: Int,
  replaced_id replaced_id: Int,
) -> State {
  let #(asking, _) = clicked(state:, rules:, seq: 1, learn_id:, replaced_id:)
  let #(after, _) =
    answered(
      state: asking,
      rules:,
      outcome: Answered(ForTradeskills(TradeskillsSaved)),
    )
  after
}

/// A book entry of tradeskill `id` with `experience` that is active.
pub fn held_active(id: Int, experience: Int) -> HeldTradeskill {
  HeldTradeskill(tradeskill_id: id, experience:, active: True)
}

/// A book entry of tradeskill `id` with `experience` that is not active.
pub fn held_inactive(id: Int, experience: Int) -> HeldTradeskill {
  HeldTradeskill(tradeskill_id: id, experience:, active: False)
}
