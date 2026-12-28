//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `holomark`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/guild_standard_change.{
  type GuildStandardChange,
}
import genesis_prime/data/message/holomark_visibility.{type HolomarkVisibility}

/// A message the feature takes, with what it says.
pub type HolomarkAsked {
  /// 0x04A6: the client changes its guild's standard: the guild's identity and
  /// the standard the designer window chose.
  GuildStandardChange(message: GuildStandardChange)
  /// 0x010C: the client says which parts of the guild holomark the player
  /// shows: the left, the right and the back one hidden, and the near distance.
  HolomarkVisibility(message: HolomarkVisibility)
}
