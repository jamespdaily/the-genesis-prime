//// The character's steps for a look bought at a stylist.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/stylist_asked.{type StylistAsked}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts

/// The client asked for a new look.
pub fn asked(
  state state: State,
  rules _rules: Rules,
  seq seq: Int,
  facts _facts: unit_facts.Facts,
  asked _asked: StylistAsked,
) -> #(State, List(Out)) {
  character_step.intent_dropped(state:, seq:, text: "a new look")
}

/// The store answered an ask of a new look.
pub fn answered(
  state state: State,
  rules _rules: Rules,
  seq _seq: Int,
  change _change: stylist.Change,
  answer _answer: store.StylistAnswer,
) -> #(State, List(Out)) {
  #(state, [])
}
