//// The character's steps for the client's costume messages: each asks the store for what
//// `character/costume/costume` decided and, on its answer, tells the client and the unit.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/costume/costume
import genesis_prime/data/message/costume_asked.{type CostumeAsked}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts

/// The client asked something of its costumes.
pub fn asked(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  seq seq: Int,
  facts _facts: unit_facts.Facts,
  asked _asked: CostumeAsked,
) -> #(State, List(Out)) {
  character_step.intent_dropped(state:, seq:, text: "a costume ask")
}

/// The store answered an ask of the wardrobe.
pub fn answered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  facts _facts: unit_facts.Facts,
  seq _seq: Int,
  change _change: costume.Change,
  answer _answer: store.CostumesAnswer,
) -> #(State, List(Out)) {
  #(state, [])
}
