//// The unit's hop of a client intent the character decides (genesis_prime/unit/message
//// `Client`): the unit reads the facts the character's rule needs at the moment it takes the
//// intent, and forwards the intent with them. A stub: it forwards nothing.

import genesis_prime/game/intent/character as intent_character
import genesis_prime/step.{type Now}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The unit, unchanged, and the one message for the character: the intent with the facts the unit
/// reads now.
pub fn forwarded(
  entered entered: unit_state.State,
  now _now: Now,
  seq _seq: Int,
  intent _intent: intent_character.Intent,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}
