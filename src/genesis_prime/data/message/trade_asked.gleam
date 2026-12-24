//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `trade`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/trade_accept.{type TradeAccept}
import genesis_prime/data/message/trade_cancel.{type TradeCancel}
import genesis_prime/data/message/trade_commit.{type TradeCommit}
import genesis_prime/data/message/trade_decline.{type TradeDecline}
import genesis_prime/data/message/trade_invite.{type TradeInvite}
import genesis_prime/data/message/trade_item_add.{type TradeItemAdd}
import genesis_prime/data/message/trade_item_remove.{type TradeItemRemove}
import genesis_prime/data/message/trade_money_set.{type TradeMoneySet}

/// A message the feature takes, with what it says.
pub type TradeAsked {
  /// 0x018D: the client offers a held item in the open trade.
  TradeItemAdd(message: TradeItemAdd)
  /// 0x0190: the client commits its side of the open trade, or takes the commit
  /// back, with an empty body.
  TradeCommit(message: TradeCommit)
  /// 0x0194: the client takes an item it offered back out of the open trade.
  TradeItemRemove(message: TradeItemRemove)
  /// 0x0197: the client sets how many credits its side offers in the open
  /// trade.
  TradeMoneySet(message: TradeMoneySet)
  /// 0x018F: the client cancels the trade it began, with an empty body.
  TradeCancel(message: TradeCancel)
  /// 0x018C: the client accepts the trade invite it holds, with an empty body.
  TradeAccept(message: TradeAccept)
  /// 0x0191: the client declines the trade invite it holds, with an empty body.
  TradeDecline(message: TradeDecline)
  /// 0x0192: the client invites the player at a unit to trade, and holds its
  /// own trade record from then on.
  TradeInvite(message: TradeInvite)
}
