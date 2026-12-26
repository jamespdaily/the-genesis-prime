//// The commodity exchange's actions of a scripted client: each encodes its message with the
//// codec, sends it as a world message, reads what the server wrote up to its pong
//// (`game_client.read_until_pong`) and gives that decoded.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/commodity_info.{type CommodityInfo}
import genesis_prime/data/message/commodity_info_request.{CommodityInfoRequest}
import genesis_prime/data/message/commodity_order.{
  type CommodityOrder, CommodityOrder,
}
import genesis_prime/data/message/commodity_order_cancel.{CommodityOrderCancel}
import genesis_prime/data/message/commodity_order_filled.{
  type CommodityOrderFilled,
}
import genesis_prime/data/message/commodity_order_post.{CommodityOrderPost}
import genesis_prime/data/message/commodity_order_removed.{
  type CommodityOrderRemoved,
}
import genesis_prime/data/message/commodity_order_result.{
  type CommodityOrderResult,
}
import genesis_prime/data/message/mail_entry.{type MailEntry}
import genesis_prime/data/message/mail_inbox
import genesis_prime/data/message/own_commodity_orders.{type OwnCommodityOrders}
import genesis_prime/data/message/own_commodity_orders_request
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list

/// What the server wrote, each message kind decoded in the order it came, and every frame as it
/// came.
pub type Answer {
  Answer(
    frames: List(Frame),
    /// 0x6DB: the result of a post.
    results: List(CommodityOrderResult),
    /// 0x64C: the character's own orders.
    own: List(OwnCommodityOrders),
    /// 0x24C: the prices of one commodity.
    prices: List(CommodityInfo),
    /// 0x24A: a waiting order traded in part.
    filled: List(CommodityOrderFilled),
    /// 0x24B: a waiting order that left the list.
    removed: List(CommodityOrderRemoved),
    /// 0x5A3: every mail of every inbox frame.
    mails: List(MailEntry),
  )
}

/// The answer the frames make, each message decoded as the client's reader reads it.
pub fn answer_in(frames frames: List(Frame)) -> Answer {
  Answer(
    frames:,
    results: bot_frames.decoded(
      frames,
      commodity_order_result.message_id,
      commodity_order_result.decode,
    ),
    own: bot_frames.decoded(
      frames,
      own_commodity_orders.message_id,
      own_commodity_orders.decode,
    ),
    prices: bot_frames.decoded(
      frames,
      commodity_info.message_id,
      commodity_info.decode,
    ),
    filled: bot_frames.decoded(
      frames,
      commodity_order_filled.message_id,
      commodity_order_filled.decode,
    ),
    removed: bot_frames.decoded(
      frames,
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    ),
    mails: list.flat_map(
      bot_frames.decoded(frames, mail_inbox.message_id, mail_inbox.decode),
      fn(inbox) { inbox.mails },
    ),
  )
}

/// The order the client's window makes: no order id, the price written twice and no time.
pub fn order(
  item_id item_id: Int,
  count count: Int,
  price price: Int,
  buy buy: Bool,
  at_once at_once: Bool,
) -> CommodityOrder {
  let flag = fn(set) {
    case set {
      True -> 1
      False -> 0
    }
  }
  CommodityOrder(
    order_id: 0,
    item_id:,
    count:,
    price_per_unit: price,
    price_per_unit_again: price,
    is_buy: flag(buy),
    force_immediate: flag(at_once),
    list_time: 0,
    expiration_time: 0,
  )
}

/// Posts the order (0x06DA).
pub fn post(
  game game: Game,
  have have: BitArray,
  order order: CommodityOrder,
  number number: Int,
) -> #(Answer, BitArray) {
  game_client.send_encoded(
    game:,
    message_id: commodity_order_post.message_id,
    encoded: commodity_order_post.encode(CommodityOrderPost(order:)),
  )
  answered(game:, have:, number:)
}

/// Cancels the order (0x0093).
pub fn cancel(
  game game: Game,
  have have: BitArray,
  order_id order_id: Int,
  item_id item_id: Int,
  is_buy is_buy: Int,
  number number: Int,
) -> #(Answer, BitArray) {
  game_client.send_encoded(
    game:,
    message_id: commodity_order_cancel.message_id,
    encoded: commodity_order_cancel.encode(CommodityOrderCancel(
      order_id:,
      item_id:,
      is_buy:,
    )),
  )
  answered(game:, have:, number:)
}

/// Asks for the prices of a commodity (0x03E6).
pub fn prices(
  game game: Game,
  have have: BitArray,
  item_id item_id: Int,
  number number: Int,
) -> #(Answer, BitArray) {
  game_client.send_encoded(
    game:,
    message_id: commodity_info_request.message_id,
    encoded: commodity_info_request.encode(CommodityInfoRequest(item_id:)),
  )
  answered(game:, have:, number:)
}

/// Asks for the character's own orders (0x03EC, an empty body).
pub fn own_orders(
  game game: Game,
  have have: BitArray,
  number number: Int,
) -> #(Answer, BitArray) {
  game_client.send_world(
    game:,
    message_id: own_commodity_orders_request.message_id,
    body: <<>>,
  )
  answered(game:, have:, number:)
}

fn answered(
  game game: Game,
  have have: BitArray,
  number number: Int,
) -> #(Answer, BitArray) {
  let #(frames, have) = game_client.read_until_pong(game:, have:, number:)
  #(answer_in(frames:), have)
}
