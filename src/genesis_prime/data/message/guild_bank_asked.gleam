//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `guild_bank`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/guild_bank_bag_move.{type GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_move.{type GuildBankItemMove}
import genesis_prime/data/message/guild_bank_money_request.{
  type GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab_open.{type GuildBankTabOpen}

/// A message the feature takes, with what it says.
pub type GuildBankAsked {
  /// 0x04A8: the client moves money between the character and the guild bank:
  /// the guild's identity and a signed amount in two's complement, negative to
  /// put in and positive to take out.
  GuildBankMoneyRequest(message: GuildBankMoneyRequest)
  /// 0x0477: the client asks for the content of a guild bank tab it has not
  /// loaded: the guild's identity and the tab's item location, 100 + tab for a
  /// guild.
  GuildBankTabOpen(message: GuildBankTabOpen)
  /// 0x0471: the client moves an item inside the guild bank: the guild's
  /// identity, the moved item's guid, the guid of the item at the destination
  /// (0 for none), the place it leaves, the place it goes to and a count, 0 for
  /// the whole stack.
  GuildBankItemMove(message: GuildBankItemMove)
  /// 0x0473: the client moves an item between the bags and the guild bank: the
  /// guild's identity, the bank item's guid, the bag item's guid, the bank
  /// item's Item2 id, the destination, the source, one bit that asks for any
  /// free bag slot and a count, 0 for the whole stack.
  GuildBankBagMove(message: GuildBankBagMove)
}
