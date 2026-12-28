//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `guild_bank`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/guild_bank_money_request.{
  type GuildBankMoneyRequest,
}

/// A message the feature takes, with what it says.
pub type GuildBankAsked {
  /// 0x04A8: the client moves money between the character and the guild bank:
  /// the guild's identity and a signed amount in two's complement, negative to
  /// put in and positive to take out.
  GuildBankMoneyRequest(message: GuildBankMoneyRequest)
}
