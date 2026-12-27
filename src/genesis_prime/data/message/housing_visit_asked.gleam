//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `housing_visit`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/random_homes_request.{type RandomHomesRequest}
import genesis_prime/data/message/residence_privacy_request.{
  type ResidencePrivacyRequest,
}
import genesis_prime/data/message/take_me_home_request.{type TakeMeHomeRequest}
import genesis_prime/data/message/visit_home_request.{type VisitHomeRequest}

/// A message the feature takes, with what it says.
pub type HousingVisitAsked {
  /// 0x0531: asks to visit a home: a 64-bit value every sender leaves 0, then
  /// four targets of which a sender fills one, a character identity, a
  /// character name, a community identity and a community name (opcode.0x531).
  VisitHomeRequest(message: VisitHomeRequest)
  /// 0x00C9: the player sets the privacy of its own home, from any map; the
  /// message names no residence (opcode.0xc9).
  ResidencePrivacyRequest(message: ResidencePrivacyRequest)
  /// 0x052D: asks for the list of random homes, with an empty body; the client
  /// sends it at most once a second (opcode.0x52d).
  RandomHomesRequest(message: RandomHomesRequest)
  /// 0x052E: the client's take-me-home request, with an empty body:
  /// HousingLib.RequestTakeMeHome sends it, only when the player unit exists
  /// and has unit type 20, from the Teleport Home button of the Remodel panel;
  /// the client has no case for a reply and waits for none, the move is all the
  /// server's (opcode.0x52e).
  TakeMeHomeRequest(message: TakeMeHomeRequest)
}
