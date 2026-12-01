//// The unit's hop of a client intent the character decides (genesis_prime/unit/message
//// `Client`): the unit reads the facts the character's rule needs at the moment it takes the
//// intent, and forwards the intent with them.
////
//// ```
//// Client(seq, intent) ─▶ forwarded ─▶ #(unit, [ToCharacter(Forwarded(seq, intent, facts))])
//// ```
////
//// - **The facts are the ones at the take**, not those of a later news: the character judges the
////   intent against the unit as it was when the client sent it (`unit_state.facts_of`).

import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The unit, unchanged, and the one message for the character: the intent with the facts the unit
/// reads now.
pub fn forwarded(
  entered entered: unit_state.State,
  now now: Now,
  seq seq: Int,
  intent intent: intent_character.Intent,
) -> #(unit_state.State, List(Out)) {
  #(entered, [
    out.ToCharacter(message: character_message.Forwarded(
      seq:,
      intent:,
      facts: unit_state.facts_of(entered:, now:),
    )),
  ])
}
