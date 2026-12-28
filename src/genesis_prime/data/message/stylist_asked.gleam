//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `stylist`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/new_look_request.{type NewLookRequest}

/// A message the feature takes, with what it says.
pub type StylistAsked {
  /// 0x0144: the client buys a new look at a stylist: the race, the sex, the
  /// whole look as its labels and their values, the bone values and whether to
  /// pay in service tokens.
  NewLookRequest(message: NewLookRequest)
}
