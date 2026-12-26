//// The trade actions of a scripted client (invite, accept, offer an item and credits, commit,
//// cancel): each encodes its message with the codec and sends it as a world message. It reads
//// nothing, so a caller waits for the answer by its own rule.

import bots/game_client.{type Game}
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}

/// Invites the player whose unit has this id.
pub fn invite(game game: Game, partner_unit_id partner_unit_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_invite.message_id,
    encoded: trade_invite.encode(TradeInvite(partner_unit_id:)),
  )
}

/// Accepts the invite the client was shown.
pub fn accept(game game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_accept.message_id,
    encoded: trade_accept.encode(TradeAccept),
  )
}

/// Offers the stack of this guid.
pub fn add_item(game game: Game, item_guid item_guid: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_item_add.message_id,
    encoded: trade_item_add.encode(TradeItemAdd(item_guid:)),
  )
}

/// Offers this many credits in all.
pub fn set_money(game game: Game, amount amount: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_money_set.message_id,
    encoded: trade_money_set.encode(TradeMoneySet(amount:)),
  )
}

/// Commits to the trade as it stands.
pub fn commit(game game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_commit.message_id,
    encoded: trade_commit.encode(TradeCommit),
  )
}

/// Cancels the invite or the open trade.
pub fn cancel(game game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: trade_cancel.message_id,
    encoded: trade_cancel.encode(TradeCancel),
  )
}
