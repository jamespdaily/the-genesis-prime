//// The commodity exchange between two bots on the real tree, over real sockets. Expected values
//// come from these places.
//// - `Creature2.activationFlags.market`: a click of kind 75 on a commodity broker opens the
////   window; `0x1403a71f0`: the client opens its own, so the click is answered by nothing.
//// - `opcode.0x6da`, `0x140099940`: the client posts an order with no order id, its price
////   written twice and no time; `opcode.0x6db` answers with the result, the order and the cost.
//// - `opcode.0x24c`, `opcode.0x24a`, `opcode.0x24b`, `opcode.0x64c`: the prices, a part fill, an
////   order that left the list and the own orders.
//// - `opcode.0x5a3`, `0x1406b1300`, `MailSystemLib.EmailType`: goods and money come as mail of
////   sender type 4, whose body is `order id:item id:count:price:fifth`.
//// - GameFormula 1075 `dataint01`: the seller's fee is 12 percent.
//// The broker is the world database's spawn 19064 (`test/fixture/world_data_broker`), and the
//// item the client's 3908.

import bots/game_client
import bots/item_bot
import bots/market_bot
import genesis_prime/data/message/auction_event_type
import genesis_prime/data/message/auction_post_result
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import support/mail_store_support
import support/mail_support
import tools/owned_test

/// The world database's spawn 19064, a commodity broker of World 51, area 122.
const broker_folder = "test/fixture/world_data_broker"

const broker = 45_060

/// Two metres from the broker.
const beside_the_broker = #(4036.909, -842.4113, -1833.162)

const item = 3908

/// An Exile at the broker, whose faction is Hostile to the support's Dominion character.
fn beside(pool pool: pog.Connection, character character: Int) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is an Exile"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 122,
    position: beside_the_broker,
  )
}

/// The broker's unit id among the units the frames create.
fn broker_unit(frames: List(Frame)) -> Int {
  let assert [unit_id] =
    list.filter_map(frames, fn(frame) {
      case
        frame.message_id == 0x0262,
        game_client.created_unit(body: frame.body)
      {
        True, Ok(game_client.CreatureCreated(unit:))
          if unit.creature_id == broker
        -> Ok(unit.unit_id)
        _, _ -> Error(Nil)
      }
    })
    as "opcode.0x262: the entry creates the broker"
  unit_id
}

/// Plays the character and reads until the world has settled.
fn entered(
  time: driven_time.Time,
  game: game_client.Game,
  character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(settled, have) = read_settled(time:, game:, have:)
  #(list.append(entry, settled), have)
}

/// Reads until the frames hold a mail.
fn mailed(
  game: game_client.Game,
  have: BitArray,
  seen: List(Frame),
) -> #(market_bot.Answer, BitArray) {
  case market_bot.answer_in(frames: seen).mails {
    [] -> {
      let #(frames, have) =
        game_client.read_until(game:, have:, found: fn(frames) {
          market_bot.answer_in(frames:).mails != []
        })
      #(market_bot.answer_in(frames: list.append(seen, frames)), have)
    }
    _ -> #(market_bot.answer_in(frames: seen), have)
  }
}

// Whole server: the commodity exchange: no layer below holds the sockets, the broker the content load places, the store's transactions, the watch that tells the seller and both players' mail together
pub fn two_players_trade_through_the_exchange_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: broker_folder,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(seller, seller_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 10,
    )
  let #(buyer, buyer_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  beside(pool:, character: seller_id)
  beside(pool:, character: buyer_id)
  mail_store_support.set_credits_in(
    pool:,
    character_id: seller_id,
    amount: 1000,
  )
  mail_store_support.set_credits_in(pool:, character_id: buyer_id, amount: 5000)
  let stack =
    mail_store_support.give_item_in(
      pool:,
      character_id: seller_id,
      item2_id: item,
      bag_index: 5,
      stack_count: 10,
    )
  let #(seller_seen, seller_have) = entered(time, seller, seller_id)
  let #(buyer_seen, buyer_have) = entered(time, buyer, buyer_id)
  // The client asks for its own orders at entry.
  let #(listed, seller_have) =
    market_bot.own_orders(game: seller, have: seller_have, number: 101)
  assert list.map(listed.own, fn(own) { own.orders }) == [[]]
  // The seller posts 10 at 100 at the broker.
  game_client.click(
    game: seller,
    unit_id: broker_unit(seller_seen),
    kind: market_bot.broker_kind,
  )
  let #(posted, seller_have) =
    market_bot.post(
      game: seller,
      have: seller_have,
      order: market_bot.order(
        item_id: item,
        count: 10,
        price: 100,
        buy: False,
        at_once: False,
      ),
      number: 102,
    )
  let assert [result] = posted.results
  assert result.result == auction_post_result.PostOk && result.cost == 0
  let order_id = result.order.order_id
  assert order_id > 0 && result.order.count == 10
  assert list.map(item_bot.answer_in(frames: posted.frames).removed, fn(gone) {
      gone.item_guid
    })
    == [stack.item_guid]
    as "0x0148 takes the stack"
  // The buyer sees the price and buys 4 at once.
  game_client.click(
    game: buyer,
    unit_id: broker_unit(buyer_seen),
    kind: market_bot.broker_kind,
  )
  let #(offered, buyer_have) =
    market_bot.prices(game: buyer, have: buyer_have, item_id: item, number: 201)
  let assert [info] = offered.prices
  assert info.sell_order_count == 1
    && info.sell_price_top_1 == 100
    && info.sell_price_top_10 == 100
    && info.sell_price_top_50 == 100
    && info.buy_order_count == 0
  let #(bought, buyer_have) =
    market_bot.post(
      game: buyer,
      have: buyer_have,
      order: market_bot.order(
        item_id: item,
        count: 4,
        price: 100,
        buy: True,
        at_once: True,
      ),
      number: 202,
    )
  let assert [result] = bought.results
  assert result.result == auction_post_result.PostOk
    && result.order.order_id == 0
  assert mail_support.credit_totals_in(frames: bought.frames) == [4600]
  let #(goods, buyer_have) = mailed(buyer, buyer_have, bought.frames)
  let assert [letter] = goods.mails
  assert letter.sender_type == 4
    && letter.text_value == 1
    && letter.body == "0:3908:4:100:100"
  assert list.map(letter.attachments, fn(held) {
      #(held.item_id, held.stack_count)
    })
    == [#(item, 4)]
  // The seller, in the world, is told of the part fill and gets the money by letter.
  let #(told, seller_have) = mailed(seller, seller_have, [])
  assert list.map(told.filled, fn(sent) {
      #(sent.order.order_id, sent.order.count, sent.filled_count)
    })
    == [#(order_id, 6, 4)]
  let assert [money] = told.mails
  assert money.sender_type == 4
    && money.text_value == 27
    && money.gift_amount == 352
    && money.body == int.to_string(order_id) <> ":3908:4:100:48"
  // The seller cancels what is left.
  let #(cancelled, seller_have) =
    market_bot.cancel(
      game: seller,
      have: seller_have,
      order_id:,
      item_id: item,
      is_buy: 0,
      number: 103,
    )
  assert list.map(cancelled.removed, fn(sent) {
      #(sent.order.order_id, sent.order.count, sent.event_type)
    })
    == [#(order_id, 6, auction_event_type.Cancelled)]
  let #(returned, _) = mailed(seller, seller_have, cancelled.frames)
  let assert [letter] = returned.mails
  assert letter.text_value == 28
  assert list.map(letter.attachments, fn(held) { held.stack_count }) == [6]
  let _ = buyer_have
  game_client.close(game: seller)
  game_client.close(game: buyer)
  login_support.stop(started)
}
