//// The commodity exchange's messages against the client's own readers and writers: the cancel
//// 0x0093, the price request 0x03E6, the post 0x06DA, and the server's 0x024A, 0x024B, 0x024C,
//// 0x064C and 0x06DB. Expected values come from these places.
//// - `0x140099940` and `0x140099bb0.fields`: one order is the order id (64 bits), the item id
////   (18), the count (32), the price per unit and its second word (64 each), the buy flag and
////   the force-immediate flag (1 each) and the list and expiration times (64 each). It is the
////   body of 0x06DA.
//// - `opcode.0x93`: the order id (64), the item id (18) and the buy flag (1). `opcode.0x3e6`:
////   the item id (18).
//// - `opcode.0x24a`: an order and the number traded (32). `opcode.0x24b`: an order and the
////   event (32). `opcode.0x24c`: the item id (18), then for the buy orders and then the sell
////   orders the number of orders (32) and the three prices (64 each), and a counted list of
////   orders. `opcode.0x64c`: a counted list of orders. `opcode.0x6db`: the result (8), an
////   order and the cost (64).
//// The bodies below are the widths of the client's code in its order
//// (`message_support.packed`), so their bytes owe nothing to the codec under test.

import genesis_prime/data/message/auction_event_type
import genesis_prime/data/message/auction_post_result
import genesis_prime/data/message/commodity_info.{CommodityInfo}
import genesis_prime/data/message/commodity_info_request.{CommodityInfoRequest}
import genesis_prime/data/message/commodity_order.{
  type CommodityOrder, CommodityOrder,
}
import genesis_prime/data/message/commodity_order_cancel.{CommodityOrderCancel}
import genesis_prime/data/message/commodity_order_filled.{CommodityOrderFilled}
import genesis_prime/data/message/commodity_order_post.{CommodityOrderPost}
import genesis_prime/data/message/commodity_order_removed.{CommodityOrderRemoved}
import genesis_prime/data/message/commodity_order_result.{CommodityOrderResult}
import genesis_prime/data/message/own_commodity_orders.{OwnCommodityOrders}
import gleam/list
import support/message_support
import tools/coverage/sent_message
import tools/owned_test

/// An order of every field's own value: the highest the item id's 18 bits hold, and a price
/// past 32 bits.
fn order() -> CommodityOrder {
  CommodityOrder(
    order_id: 0x0102030405060708,
    item_id: 262_143,
    count: 200,
    price_per_unit: 45_035_996_273_704,
    price_per_unit_again: 45_035_996_273_704,
    is_buy: 1,
    force_immediate: 0,
    list_time: 134_000_000_000_000_001,
    expiration_time: 134_000_006_048_000_001,
  )
}

/// The widths of the client's writer of one order, in its order.
fn order_bits(order: CommodityOrder) -> List(#(Int, Int)) {
  [
    #(64, order.order_id),
    #(18, order.item_id),
    #(32, order.count),
    #(64, order.price_per_unit),
    #(64, order.price_per_unit_again),
    #(1, order.is_buy),
    #(1, order.force_immediate),
    #(64, order.list_time),
    #(64, order.expiration_time),
  ]
}

pub fn commodity_messages_match_the_clients_readers_test() -> Nil {
  use <- owned_test.run(10_000)
  let order = order()
  let second = CommodityOrder(..order, order_id: 9, is_buy: 0, count: 1)
  message_support.assert_codec(
    name: "0x93",
    body: message_support.packed([#(64, 77), #(18, 3908), #(1, 1)]),
    value: CommodityOrderCancel(order_id: 77, item_id: 3908, is_buy: 1),
    encode: commodity_order_cancel.encode,
    decode: commodity_order_cancel.decode,
  )
  message_support.assert_codec(
    name: "0x3E6",
    body: message_support.packed([#(18, 262_143)]),
    value: CommodityInfoRequest(item_id: 262_143),
    encode: commodity_info_request.encode,
    decode: commodity_info_request.decode,
  )
  message_support.assert_codec(
    name: "0x6DA",
    body: message_support.packed(order_bits(order)),
    value: CommodityOrderPost(order:),
    encode: commodity_order_post.encode,
    decode: commodity_order_post.decode,
  )
  message_support.assert_codec(
    name: "0x24A",
    body: message_support.packed(
      list.append(order_bits(order), [#(32, 4_294_967_295)]),
    ),
    value: CommodityOrderFilled(order:, filled_count: 4_294_967_295),
    encode: commodity_order_filled.encode,
    decode: commodity_order_filled.decode,
  )
  message_support.assert_codec(
    name: "0x24B",
    body: message_support.packed(list.append(order_bits(order), [#(32, 4)])),
    value: CommodityOrderRemoved(
      order:,
      event_type: auction_event_type.Cancelled,
    ),
    encode: commodity_order_removed.encode,
    decode: commodity_order_removed.decode,
  )
  message_support.assert_codec(
    name: "0x24C",
    body: message_support.packed(
      list.flatten([
        [
          #(18, 3908),
          #(32, 2),
          #(64, 11),
          #(64, 12),
          #(64, 13),
          #(32, 3),
          #(64, 21),
          #(64, 22),
          #(64, 23),
          #(32, 1),
        ],
        order_bits(second),
      ]),
    ),
    value: CommodityInfo(
      item_id: 3908,
      buy_order_count: 2,
      buy_price_top_1: 11,
      buy_price_top_10: 12,
      buy_price_top_50: 13,
      sell_order_count: 3,
      sell_price_top_1: 21,
      sell_price_top_10: 22,
      sell_price_top_50: 23,
      orders: [second],
    ),
    encode: commodity_info.encode,
    decode: commodity_info.decode,
  )
  message_support.assert_codec(
    name: "0x64C",
    body: message_support.packed(
      list.flatten([[#(32, 2)], order_bits(order), order_bits(second)]),
    ),
    value: OwnCommodityOrders(orders: [order, second]),
    encode: own_commodity_orders.encode,
    decode: own_commodity_orders.decode,
  )
  message_support.assert_codec(
    name: "0x6DB",
    body: message_support.packed(
      list.flatten([[#(8, 94)], order_bits(order), [#(64, 600)]]),
    ),
    value: CommodityOrderResult(
      result: auction_post_result.TooManyOrders,
      order:,
      cost: 600,
    ),
    encode: commodity_order_result.encode,
    decode: commodity_order_result.decode,
  )
  // Every message taken here is one the coverage measure lists as sent by the client.
  list.each([0x93, 0x3E6, 0x3EC, 0x6DA], fn(id) {
    assert list.contains(sent_message.all(), id)
  })
}
