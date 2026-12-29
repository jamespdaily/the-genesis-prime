//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `guild_standard`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/guild_standard_change.{
  type GuildStandardChange,
}

/// A message the feature takes, with what it says.
pub type GuildStandardAsked {
  /// 0x04A6: the client changes its guild's standard: the guild's identity and
  /// the standard the designer window chose.
  GuildStandardChange(message: GuildStandardChange)
}
