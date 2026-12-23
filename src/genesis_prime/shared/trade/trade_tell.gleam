//// What the inviter's connection tells the invited player's
//// (genesis_prime/character/trade/trade decides when it is told and what each does).

import genesis_prime/platform/trades/trades_rule.{type InviteRef}

/// What one connection tells another about a trade, through the other player's unit, with no
/// answer awaited.
pub type Tell {
  /// The inviter's client sent 0x192 for the receiver and the trades service holds the
  /// invite: the invite, the inviter's unit id as the receiver's client knows it, and the
  /// inviter's character, which an ignore list names.
  Invite(invite: InviteRef, inviter_unit_id: Int, inviter_character_id: Int)
}
