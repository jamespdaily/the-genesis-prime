//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `market`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/commodity_info_request.{
  type CommodityInfoRequest,
}
import genesis_prime/data/message/commodity_order_cancel.{
  type CommodityOrderCancel,
}
import genesis_prime/data/message/commodity_order_post.{type CommodityOrderPost}
import genesis_prime/data/message/own_commodity_orders_request.{
  type OwnCommodityOrdersRequest,
}

/// A message the feature takes, with what it says.
pub type MarketAsked {
  /// 0x03EC: the client asks for the player's own commodity orders, with an
  /// empty body.
  OwnCommodityOrdersRequest(message: OwnCommodityOrdersRequest)
  /// 0x0093: the client cancels one of its posted commodity orders.
  CommodityOrderCancel(message: CommodityOrderCancel)
  /// 0x03E6: the client asks for the prices of one commodity.
  CommodityInfoRequest(message: CommodityInfoRequest)
  /// 0x06DA: the client posts a commodity buy or sell order, or buys or sells
  /// at once.
  CommodityOrderPost(message: CommodityOrderPost)
}
