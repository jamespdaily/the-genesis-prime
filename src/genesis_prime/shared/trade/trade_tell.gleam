//// What a trade's invite is called, what the server can tell a player about it, and what the
//// inviter's connection tells the invited player's (genesis_prime/character/trade/trade decides
//// what each does).

import genesis_prime/platform/address/unit_address.{type UnitAddress}

/// One invite: the unit of the player who sent it and that player's own number of it. A unit
/// address is never issued twice on a node and a camp or a map change takes a new one, so no
/// two invites share a name. Every refusal and ending carries it, and a connection writes it to
/// its client only while it names the client's record.
pub type InviteRef {
  InviteRef(inviter: UnitAddress, number: Int)
}

/// The results of 0x196 an invite or an open trade uses (`P2PTrading.P2PTradeResultCode`).
pub type TradeResult {
  ErrorInitiating
  PlayerLoggedOut
  PlayerCanceled
  PlayerAcceptedInvite
  PlayerDeclinedInvite
  MissingPlayer
  DbFailed
  TargetBusy
  TargetNotAllowedToTrade
  InviteFailedNoTrading
}

/// The result's number in 0x196 (`P2PTrading.P2PTradeResultCode`).
pub fn code(result result: TradeResult) -> Int {
  case result {
    ErrorInitiating -> 0
    PlayerLoggedOut -> 1
    PlayerCanceled -> 2
    PlayerAcceptedInvite -> 3
    PlayerDeclinedInvite -> 4
    MissingPlayer -> 5
    DbFailed -> 13
    TargetBusy -> 16
    TargetNotAllowedToTrade -> 17
    InviteFailedNoTrading -> 18
  }
}

/// What one connection tells another about a trade, through the other player's unit, with no
/// answer awaited.
pub type Tell {
  /// The inviter's client sent 0x192 for the receiver: the invite, the inviter's unit id as
  /// the receiver's client knows it, and the inviter's character, which an ignore list names.
  Invite(invite: InviteRef, inviter_unit_id: Int, inviter_character_id: Int)
}
