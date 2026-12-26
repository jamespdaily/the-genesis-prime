//// An item auction between two bots on the real tree, over real sockets. Expected values come
//// from these places.
//// - `Creature2.activationFlags.market`: a click of kind 76 on an auctioneer opens the window;
////   the client opens its own, so the click is answered by nothing.
//// - `opcode.0x6dc`, `opcode.0x7dc`, `opcode.0x55e`, `opcode.0x94`, `opcode.0x3ed`,
////   `opcode.0x269`: what the client sends; `opcode.0x6dd`, `opcode.0x563`, `opcode.0x560`,
////   `opcode.0x565`, `opcode.0x55f`, `opcode.0x564`, `opcode.0x64d` and `opcode.0x26a`: what
////   answers and what is pushed.
//// - `0x1406b1300`, `MailSystemLib.EmailType`: goods and money come as mail of sender type 5;
////   sold's body is `auction:item:bid:fee`, won's `auction:item:bid`.
//// - GameFormula 1075 `dataint0`: the seller's fee is 12 percent.
//// The auctioneer is the world database's spawn 19062 (`test/fixture/world_data_auction`), and
//// the item the client's 1139.

import bots/bot_frames
import bots/game_client
import bots/market_bot
import genesis_prime/character/interaction
import genesis_prime/data/message/auction_post_result
import genesis_prime/data/message/credd_exchange_info
import genesis_prime/data/message/item_auction_bid.{ItemAuctionBid}
import genesis_prime/data/message/item_auction_bid_posted
import genesis_prime/data/message/item_auction_bid_result
import genesis_prime/data/message/item_auction_cancel.{ItemAuctionCancel}
import genesis_prime/data/message/item_auction_cancel_result
import genesis_prime/data/message/item_auction_post.{ItemAuctionPost}
import genesis_prime/data/message/item_auction_post_result
import genesis_prime/data/message/item_auction_search.{ItemAuctionSearch}
import genesis_prime/data/message/item_auction_search_results
import genesis_prime/data/message/item_auction_won
import genesis_prime/data/message/owned_item_auctions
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

/// The world database's spawn 19062, an auctioneer of World 51, area 122.
const auctioneer_folder = "test/fixture/world_data_auction"

const auctioneer = 45_058

/// Two metres from the auctioneer.
const beside_the_auctioneer = #(4036.251, -842.4113, -1834.534)

const item = 1139

/// An Exile at the auctioneer, whose faction is Hostile to the support's Dominion character.
fn beside(pool pool: pog.Connection, character character: Int) -> Nil {
  character_support.exile_at(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 122,
    position: beside_the_auctioneer,
  )
}

/// The auctioneer's unit id among the units the frames create.
fn auctioneer_unit(frames: List(Frame)) -> Int {
  let assert [unit] =
    game_client.creatures_created_in(frames:)
    |> list.filter(fn(creature) { creature.creature_id == auctioneer })
    as "opcode.0x262: the entry creates the auctioneer"
  unit.unit_id
}

/// Plays the character, reads until the world has settled and opens the auctioneer's window.
fn entered(
  time: driven_time.Time,
  game: game_client.Game,
  character: Int,
) -> BitArray {
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(settled, have) = read_settled(time:, game:, have:)
  game_client.click(
    game:,
    unit_id: auctioneer_unit(list.append(entry, settled)),
    kind: interaction.auction_kind,
  )
  have
}

/// Sends the message and reads until the frame that answers it has come.
fn asked(
  time: driven_time.Time,
  game: game_client.Game,
  have: BitArray,
  message_id: Int,
  body: Result(BitArray, error),
  answer: Int,
) -> #(List(Frame), BitArray) {
  game_client.send_encoded(game:, message_id:, encoded: body)
  pushed(time, game, have, answer)
}

/// The frames seen with, when they hold no mail, those of the settled read, which holds one.
fn mailed(
  time: driven_time.Time,
  game: game_client.Game,
  have: BitArray,
  seen: List(Frame),
) -> #(List(Frame), BitArray) {
  case market_bot.answer_in(frames: seen).mails {
    [] -> {
      let #(frames, have) =
        game_wire_support.await_settled(
          time:,
          game:,
          have:,
          what: "the letter",
          found: fn(frames) { market_bot.answer_in(frames:).mails != [] },
        )
      #(list.append(seen, frames), have)
    }
    _ -> #(seen, have)
  }
}

/// Reads until the frame of the message has come, pushed by another's request or answering one.
fn pushed(
  time: driven_time.Time,
  game: game_client.Game,
  have: BitArray,
  message_id: Int,
) -> #(List(Frame), BitArray) {
  game_wire_support.await_settled(
    time:,
    game:,
    have:,
    what: "message " <> int.to_string(message_id),
    found: fn(frames) {
      list.any(frames, fn(sent) { sent.message_id == message_id })
    },
  )
}

fn one(
  frames: List(Frame),
  message_id: Int,
  decode: fn(BitArray) -> Result(a, e),
) -> a {
  let assert [message] = bot_frames.decoded(frames, message_id, decode)
    as { "one frame of " <> int.to_string(message_id) }
  message
}

// Whole server: the item auction: no layer below holds the sockets, the auctioneer the content load places, the store's transactions, the watch that tells the seller and both players' mail together
pub fn two_players_run_an_auction_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: auctioneer_folder,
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
    amount: 2000,
  )
  mail_store_support.set_credits_in(pool:, character_id: buyer_id, amount: 5000)
  let give = fn(bag_index) {
    mail_store_support.give_item_in(
      pool:,
      character_id: seller_id,
      item2_id: item,
      bag_index:,
      stack_count: 1,
    )
  }
  let sold = give(5)
  let kept = give(6)
  let seller_have = entered(time, seller, seller_id)
  let buyer_have = entered(time, buyer, buyer_id)
  // Entering, the client asks its own auctions and the CREDD exchange's price.
  let #(frames, seller_have) =
    asked(
      time,
      seller,
      seller_have,
      0x03ED,
      Ok(<<>>),
      owned_item_auctions.message_id,
    )
  assert one(frames, owned_item_auctions.message_id, owned_item_auctions.decode).auctions
    == []
  let #(frames, seller_have) =
    asked(
      time,
      seller,
      seller_have,
      0x0269,
      Ok(<<>>),
      credd_exchange_info.message_id,
    )
  assert one(frames, credd_exchange_info.message_id, credd_exchange_info.decode).sell_order_count
    == 0
  // The seller posts both pieces.
  let post = fn(have, guid) {
    let #(frames, have) =
      asked(
        time,
        seller,
        have,
        item_auction_post.message_id,
        item_auction_post.encode(ItemAuctionPost(
          item_guid: guid,
          min_bid: 100,
          buyout: 1000,
        )),
        item_auction_post_result.message_id,
      )
    let sent =
      one(
        frames,
        item_auction_post_result.message_id,
        item_auction_post_result.decode,
      )
    assert sent.result == auction_post_result.PostOk
    #(sent.auction, have)
  }
  let #(first, seller_have) = post(seller_have, sold.item_guid)
  let #(second, seller_have) = post(seller_have, kept.item_guid)
  // The buyer finds them.
  let #(frames, buyer_have) =
    asked(
      time,
      buyer,
      buyer_have,
      item_auction_search.message_id,
      item_auction_search.encode(ItemAuctionSearch(
        family_id: 0,
        category_id: 0,
        type_id: 0,
        item_ids: [item],
        filters: [],
        flags: 0,
        sort: 0,
        sort_property: 0,
        page: 0,
      )),
      item_auction_search_results.message_id,
    )
  let found =
    one(
      frames,
      item_auction_search_results.message_id,
      item_auction_search_results.decode,
    )
  assert found.total == 2
  assert list.map(found.auctions, fn(sent) { sent.auction_id })
    == [first.auction_id, second.auction_id]
  // The buyer bids, and the seller, in the world, is told.
  let bid = fn(have, amount) {
    let #(frames, have) =
      asked(
        time,
        buyer,
        have,
        item_auction_bid.message_id,
        item_auction_bid.encode(ItemAuctionBid(
          item_id: item,
          auction_id: first.auction_id,
          bid: amount,
        )),
        item_auction_bid_result.message_id,
      )
    let sent =
      one(
        frames,
        item_auction_bid_result.message_id,
        item_auction_bid_result.decode,
      )
    assert sent.result == auction_post_result.PostOk
    #(frames, have)
  }
  let #(frames, buyer_have) = bid(buyer_have, 100)
  assert mail_support.credit_totals_in(frames:) == [4900]
  let #(told, seller_have) =
    pushed(time, seller, seller_have, item_auction_bid_posted.message_id)
  assert one(
      told,
      item_auction_bid_posted.message_id,
      item_auction_bid_posted.decode,
    ).auction.current_bid
    == 100
  // The buyer, leading, buys it out and pays the difference.
  let #(bought, buyer_have) = bid(buyer_have, 1000)
  assert mail_support.credit_totals_in(frames: bought) == [4000]
  assert one(bought, item_auction_won.message_id, item_auction_won.decode).auction.auction_id
    == first.auction_id
  let #(goods, _) = mailed(time, buyer, buyer_have, bought)
  let letters = market_bot.answer_in(frames: goods).mails
  let assert [won] = list.take(letters, 1)
  assert won.sender_type == 5
    && won.text_value == 5
    && won.body == int.to_string(first.auction_id) <> ":1139:1000"
  assert list.map(won.attachments, fn(held) { held.item_id }) == [item]
  let #(sale, seller_have) =
    pushed(time, seller, seller_have, item_auction_won.message_id)
  let #(sale, seller_have) = mailed(time, seller, seller_have, sale)
  let assert [money] = market_bot.answer_in(frames: sale).mails
  assert money.sender_type == 5
    && money.text_value == 4
    && money.gift_amount == 880
    && money.body == int.to_string(first.auction_id) <> ":1139:1000:120"
  // The seller cancels the other one and gets the piece back.
  let #(cancelled, seller_have) =
    asked(
      time,
      seller,
      seller_have,
      item_auction_cancel.message_id,
      item_auction_cancel.encode(ItemAuctionCancel(
        item_id: item,
        auction_id: second.auction_id,
      )),
      item_auction_cancel_result.message_id,
    )
  assert one(
      cancelled,
      item_auction_cancel_result.message_id,
      item_auction_cancel_result.decode,
    ).result
    == auction_post_result.PostOk
  let #(returned, _) = mailed(time, seller, seller_have, cancelled)
  let assert Ok(back) =
    market_bot.answer_in(frames: returned).mails
    |> list.find(fn(mail) { mail.text_value == 8 })
    as "the letter that brings the piece back"
  assert list.map(back.attachments, fn(held) { held.item_id }) == [item]
  game_client.close(game: seller)
  game_client.close(game: buyer)
  login_support.stop(started)
}
