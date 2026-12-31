//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `pet_bar`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/pet_button_pressed.{type PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{type PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{type PetStanceChosen}

/// A message the feature takes, with what it says.
pub type PetBarAsked {
  /// 0x068E: the player picks a pet stance: the pet's unit id, 0 for all the
  /// player's pets, then the stance as one bit, 0x01 Assist, 0x02 Stay, 0x04
  /// Passive, 0x08 Defensive or 0x10 Aggressive; the client changes its stance
  /// text before any answer.
  PetStanceChosen(message: PetStanceChosen)
  /// 0x0073: a press of a pet command button on an action bar: the bar, then
  /// the slot on it, 0 to 11; the command is not sent, the server reads it from
  /// the set it put on the bar.
  PetCommandPressed(message: PetCommandPressed)
  /// 0x068A: a press of one pet's own command button: the bar, then the slot on
  /// it, 0 to 11; neither the unit nor the command is sent, the server knows
  /// both from the bar.
  PetButtonPressed(message: PetButtonPressed)
}
