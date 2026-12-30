//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `pvp_flag`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/pvp_flag_set.{type PvpFlagSet}

/// A message the feature takes, with what it says.
pub type PvpFlagAsked {
  /// 0x0173: the client turns its PvP flag on (1) or off (0); while the time
  /// until the flag goes off runs it sends 1, which keeps the flag.
  PvpFlagSet(message: PvpFlagSet)
}
