//// The commodity exchange's rule (`genesis_prime/character/market/commodity`) and how the ask
//// table and the character's rule carry it. Expected values come from these places.
//// - `0x1403e0290`: the tax of a buy order is count x price as a 32-bit float, times
////   GameFormula 1130 datafloat0 (0.02), cut to a whole number, and at least its dataint0 (500).
//// - `MarketplaceLib.AuctionPostResult`: the codes of 0x06DB. `MarketplaceLib.AuctionEventType`:
////   2 filled, 3 expired, 4 cancelled in 0x024B.
//// - `0x1406a0940`, `0x1406a0fe0`: an order the client sends has order id 0, a count of at least
////   1, a price of at least 1 written twice and both times 0.
//// - GameFormula 1081 dataint02: an order holds at most 200. 1074 datafloat01: it lasts 7 days.
////   1075 dataint01: the seller's fee is 12 percent.
//// - `Item.CodeEnumItemUpdateReason`: 13 is Auction.
//// - The design: only plain stacks are sold, from the bags first and then the supply satchel; a
////   lost answer to a post or a cancel ends the connection, a lost settlement does not; the
////   owner of a waiting order is told of each fill and then that mail came.
//// - `MarketplaceListings.lua` `OnCommodityAuctionUpdated`: the client adds an order of a 0x024A
////   that its list does not hold, so a trade told late must not be sent.
//// The items are the client's: 3908 (stacks to 250), 4685 (one charge), 50536 (five charges),
//// 78089 (held by the supply satchel) and 11539 (bound on pickup).

import bots/bot_frames
import bots/market_bot
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime,
}
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/mail/mail
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/data/message/auction_event_type
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/commodity_order.{
  type CommodityOrder, CommodityOrder,
}
import genesis_prime/data/message/commodity_order_cancel.{CommodityOrderCancel}
import genesis_prime/data/message/commodity_order_filled
import genesis_prime/data/message/commodity_order_post.{CommodityOrderPost}
import genesis_prime/data/message/commodity_order_removed
import genesis_prime/data/message/commodity_order_result
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/market_asked
import genesis_prime/data/message/own_commodity_orders
import genesis_prime/data/message/own_commodity_orders_request
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/market/order_book
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/reward_property
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import platform/store/stack_store_support
import support/character_rule_driver_support as driver
import support/character_support
import support/character_tables
import support/facts_support
import support/item_builder
import support/mail_support
import support/market_support
import tools/owned_test

const character_number = 5

const stack_item = 3908

const charged_item = 4685

const five_charges = 50_536

const material_item = 78_089

const bound_item = 11_539

/// Seven days (GameFormula 1074).
const lifetime_seconds = 604_800

/// The FILETIME of unix time 0, and the FILETIME units of a millisecond.
const filetime_of_unix = 11_644_473_600_000

fn filetime(unix_ms: Int) -> Int {
  { unix_ms + filetime_of_unix } * 10_000
}

fn tables() {
  character_tables.shared()
}

fn epoch() {
  character_support.epoch(number: 3)
}

/// The player of the tests: at a broker, with 100,000 credits and a limit of 30 orders.
fn player() -> commodity.Player {
  commodity.Player(
    character_id: store.character_id(number: character_number),
    account_id: store.AccountId(7),
    session_epoch: epoch(),
    credits: 100_000,
    items: [],
    materials: [],
    offered: set.new(),
    allowed: reward_property.item_allowances(
      tables: tables(),
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
      extra_realm_bank_slots: 0,
    ),
    order_limit: 30,
    broker: True,
  )
}

fn held(
  guid guid: Int,
  item item: Int,
  slot slot: Int,
  count count: Int,
  words words: store.ItemWords,
) -> store.HeldItem {
  item_builder.made(
    item_guid: guid,
    item2_id: Item2Id(item),
    stack: store.NewStack(
      location: 1,
      bag_index: slot,
      stack_count: count,
      words:,
    ),
  )
}

fn plain(guid: Int, item: Int, slot: Int, count: Int) -> store.HeldItem {
  held(guid:, item:, slot:, count:, words: store.plain_words)
}

fn material_id() -> Int {
  let assert Ok(id) =
    supply_satchel.material_of(
      tables: tables(),
      item2_id: Item2Id(material_item),
    )
  id
}

fn sell(item: Int, count: Int, price: Int) -> CommodityOrder {
  market_bot.order(item_id: item, count:, price:, buy: False, at_once: False)
}

fn buy(item: Int, count: Int, price: Int) -> CommodityOrder {
  market_bot.order(item_id: item, count:, price:, buy: True, at_once: False)
}

fn posted(
  player player: commodity.Player,
  order order: CommodityOrder,
) -> commodity.Planned {
  commodity.asked(
    asked: market_asked.CommodityOrderPost(CommodityOrderPost(order:)),
    player:,
    tables: tables(),
  )
}

/// The result, the order and the cost of the 0x06DB among these effects.
fn results(
  effects: List(commodity.Effect),
) -> List(#(AuctionPostResult, CommodityOrder, Int)) {
  bot_frames.decoded(
    market_support.sent_frames(effects),
    commodity_order_result.message_id,
    commodity_order_result.decode,
  )
  |> list.map(fn(sent) { #(sent.result, sent.order, sent.cost) })
}

pub fn the_buy_tax_is_the_clients_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("under the minimum", 1, 100, 500),
      #("at it", 1, 25_000, 500),
      #("over it", 3, 10_000, 600),
      // As whole numbers or 64-bit floats this is 39,999,999.
      #("a product a 32-bit float rounds up", 1, 1_999_999_999, 40_000_000),
      #("the dearest order", 200, 45_035_996_273_704, 180_143_981_068_288),
    ],
    fn(row) {
      let #(what, count, price, tax) = row
      assert commodity.tax(tables: tables(), count:, price:) == tax as what
    },
  )
}

pub fn a_post_is_refused_with_the_clients_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let seller =
    commodity.Player(..player(), items: [plain(1, stack_item, 0, 10)])
  let bound = commodity.Player(..player(), items: [plain(1, bound_item, 0, 10)])
  list.each(
    [
      #(
        "not a commodity",
        bound,
        sell(bound_item, 1, 10),
        auction_post_result.ItemBadId,
      ),
      #(
        "no broker window held",
        commodity.Player(..seller, broker: False),
        sell(stack_item, 1, 10),
        auction_post_result.NotReady,
      ),
      #(
        "more than 200",
        player(),
        buy(stack_item, 201, 10),
        auction_post_result.OrderTooBig,
      ),
      // No code of the client's names this: the server's choice.
      #(
        "more than the player holds",
        seller,
        sell(stack_item, 11, 10),
        auction_post_result.ItemBadId,
      ),
    ],
    fn(row) {
      let #(what, player, order, code) = row
      let assert commodity.Settled(effects:) = posted(player:, order:) as what
      assert results(effects) == [#(code, order, 0)] as what
    },
  )
  // What only the locked book decides comes back from the store.
  let sent = buy(stack_item, 2, 10)
  list.each(
    [
      #(order_book.NothingOnOffer, auction_post_result.CannotFillOrder),
      #(order_book.PartOnly, auction_post_result.NotEnoughToFillQuantity),
      #(order_book.OrderLimitReached, auction_post_result.TooManyOrders),
      #(order_book.NotEnoughCredits, auction_post_result.NotEnoughCash),
    ],
    fn(row) {
      let #(refusal, code) = row
      let left =
        answered(
          asking: commodity.Posting(sent:, taken: [], satchel: []),
          held: nothing_held(),
          answer: store.PostRefused(refusal:),
        )
      assert results(left.effects) == [#(code, sent, 0)]
      assert left.held == nothing_held()
    },
  )
}

pub fn a_post_the_client_would_not_send_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let good = buy(stack_item, 2, 10)
  list.each(
    [
      #("an order id", CommodityOrder(..good, order_id: 5)),
      #("a count of 0", CommodityOrder(..good, count: 0)),
      #(
        "a price of 0",
        CommodityOrder(..good, price_per_unit: 0, price_per_unit_again: 0),
      ),
      #(
        "two prices that differ",
        CommodityOrder(..good, price_per_unit_again: 11),
      ),
      #("a list time", CommodityOrder(..good, list_time: 1)),
      #("an expiration time", CommodityOrder(..good, expiration_time: 1)),
    ],
    fn(row) {
      let #(what, order) = row
      let assert commodity.Settled(effects:) = posted(player: player(), order:)
        as what
      assert list.any(effects, fn(effect) {
        case effect {
          commodity.Log(level: LogWarning, ..) -> True
          _ -> False
        }
      })
        as what
      assert results(effects) == [#(auction_post_result.DbFailure, order, 0)]
        as what
    },
  )
}

/// The stacks and the satchel's rows the sell of `count` of `item` takes.
fn taken(
  player player: commodity.Player,
  item item: Int,
  count count: Int,
) -> #(List(store.SoldStack), List(store.MaterialChange)) {
  let order = sell(item, count, 10)
  let assert commodity.Ask(
    request: store.PostOrder(order: store.NewOrder(taken:, satchel:, ..), ..),
    asking: commodity.Posting(sent:, taken: held_taken, satchel: held_satchel),
  ) = posted(player:, order:)
  assert sent == order && held_taken == taken && held_satchel == satchel
  #(taken, satchel)
}

pub fn only_plain_stacks_are_sold_bags_before_satchel_test() -> Nil {
  use <- owned_test.run(60_000)
  let words = store.plain_words
  let one_charge = store.ItemWords(..words, charges: 1)
  let all = fn(guid, count) {
    store.SoldStack(
      item_guid: guid,
      location: 1,
      held_count: count,
      sold_count: count,
    )
  }
  // A stack that is not plain is left, and the one behind it is taken.
  list.each(
    [
      #(
        "soulbound",
        charged_item,
        store.ItemWords(..one_charge, item_flags: 1),
        one_charge,
      ),
      #(
        "a used charge",
        five_charges,
        store.ItemWords(..words, charges: 4),
        store.ItemWords(..words, charges: 5),
      ),
      #(
        "random stats",
        stack_item,
        store.ItemWords(..words, random_stats: 7),
        words,
      ),
      #(
        "an expiry",
        stack_item,
        store.ItemWords(..words, expires_at_unix_ms: Some(9)),
        words,
      ),
      #(
        "a crafted stack",
        stack_item,
        store.ItemWords(
          ..words,
          crafted: Some(stack_store_support.crafted(maker: 1)),
        ),
        words,
      ),
    ],
    fn(row) {
      let #(what, item, marked, clean) = row
      let player =
        commodity.Player(..player(), items: [
          held(guid: 1, item:, slot: 0, count: 1, words: marked),
          held(guid: 2, item:, slot: 1, count: 1, words: clean),
        ])
      assert taken(player:, item:, count: 1) == #([all(2, 1)], []) as what
      let assert commodity.Settled(effects:) =
        posted(player:, order: sell(item, 2, 10))
        as { what <> ": the marked stack is not sold" }
      assert results(effects)
        == [#(auction_post_result.ItemBadId, sell(item, 2, 10), 0)]
        as what
    },
  )
  // A stack offered in an open trade is left too.
  let player_trading =
    commodity.Player(
      ..player(),
      items: [plain(1, stack_item, 0, 4), plain(2, stack_item, 1, 4)],
      offered: set.from_list([1]),
    )
  assert taken(player: player_trading, item: stack_item, count: 4)
    == #([all(2, 4)], [])
  // The satchel alone.
  let satchel_only =
    commodity.Player(..player(), materials: [
      store.HeldMaterial(material_id: material_id(), count: 30),
    ])
  assert taken(player: satchel_only, item: material_item, count: 25)
    == #([], [
      store.MaterialChange(material_id: material_id(), held: 30, after: 5),
    ])
  // Both: the bags in slot order, then the satchel.
  let both =
    commodity.Player(..satchel_only, items: [
      plain(8, material_item, 5, 6),
      plain(9, material_item, 2, 4),
    ])
  assert taken(player: both, item: material_item, count: 25)
    == #([all(9, 4), all(8, 6)], [
      store.MaterialChange(material_id: material_id(), held: 30, after: 15),
    ])
  // Part of a stack.
  assert taken(player: both, item: material_item, count: 5)
    == #(
      [
        all(9, 4),
        store.SoldStack(item_guid: 8, location: 1, held_count: 6, sold_count: 1),
      ],
      [],
    )
}

fn nothing_held() -> commodity.Held {
  commodity.Held(items: [], materials: [], credits: 100_000)
}

fn answered(
  asking asking: commodity.Asking,
  held held: commodity.Held,
  answer answer: store.MarketAnswer,
) -> commodity.Left {
  answered_in(state: commodity.new(), asking:, held:, answer:)
}

fn answered_in(
  state state: commodity.State,
  asking asking: commodity.Asking,
  held held: commodity.Held,
  answer answer: store.MarketAnswer,
) -> commodity.Left {
  let assert Ok(left) =
    commodity.answered(
      asking:,
      character_id: store.character_id(number: character_number),
      state:,
      held:,
      tables: tables(),
      now_ms: 1000,
      answer:,
    )
  left
}

/// The exchange of a client that was sent `orders` as its list of own orders.
fn shown_the_list(orders: List(store.MarketOrder)) -> commodity.State {
  answered(
    asking: commodity.SettlingAsked,
    held: nothing_held(),
    answer: store.OrdersSettled(expired: [], orders:, next_expiry_in_ms: None),
  ).state
}

/// A waiting order as the store gives it, listed at unix time 1,000 ms for 7 days.
fn stored(
  order_id order_id: Int,
  side side: order_book.Side,
  count count: Int,
  price price: Int,
) -> store.MarketOrder {
  store.MarketOrder(
    order_id:,
    item2_id: Item2Id(stack_item),
    side:,
    count_left: count,
    price_per_unit: price,
    listed_at_unix_ms: 1000,
    expires_at_unix_ms: 604_801_000,
  )
}

/// The record the client is sent of a stored order.
fn record(
  order_id order_id: Int,
  buy buy: Bool,
  count count: Int,
  price price: Int,
) -> CommodityOrder {
  CommodityOrder(
    ..market_bot.order(
      item_id: stack_item,
      count:,
      price:,
      buy:,
      at_once: False,
    ),
    order_id:,
    list_time: filetime(1000),
    expiration_time: filetime(604_801_000),
  )
}

/// A post asks the store with the limits of the item's letters, the tax and the time it lasts.
fn the_ask_of_a_post() -> Nil {
  let limits =
    order_book.Limits(
      stack_size: 250,
      charges: 0,
      fee_percent: 12,
      credits_cap: currency.credits_cap(tables: tables()),
    )
  let post = fn(side, count, price, at_once, tax) {
    commodity.Ask(
      request: store.PostOrder(
        account_id: store.AccountId(7),
        character_id: store.character_id(number: character_number),
        session_epoch: epoch(),
        order: store.NewOrder(
          taker: order_book.Taker(
            owner: character_number,
            side:,
            item2_id: stack_item,
            count:,
            price:,
            at_once:,
          ),
          credits_held: 100_000,
          tax:,
          order_limit: 30,
          taken: [],
          satchel: [],
          limits:,
          lifetime_seconds:,
        ),
      ),
      asking: commodity.Posting(
        sent: market_bot.order(
          item_id: stack_item,
          count:,
          price:,
          buy: side == order_book.Buy,
          at_once:,
        ),
        taken: [],
        satchel: [],
      ),
    )
  }
  assert posted(player: player(), order: buy(stack_item, 3, 10_000))
    == post(order_book.Buy, 3, 10_000, False, 600)
  assert posted(
      player: player(),
      order: market_bot.order(
        item_id: stack_item,
        count: 3,
        price: 10_000,
        buy: True,
        at_once: True,
      ),
    )
    == post(order_book.Buy, 3, 10_000, True, 0)
    as "Buy Now has no tax"
}

pub fn a_posted_order_answers_with_its_id_and_a_filled_one_with_none_test() -> Nil {
  use <- owned_test.run(60_000)
  the_ask_of_a_post()
  // A sell of 12 takes a stack of 4 and 8 of a stack of 10, and waits.
  let items = [plain(1, stack_item, 0, 4), plain(2, stack_item, 1, 10)]
  let sent = sell(stack_item, 12, 10)
  let left =
    answered(
      asking: commodity.Posting(
        sent:,
        taken: [
          store.SoldStack(
            item_guid: 1,
            location: 1,
            held_count: 4,
            sold_count: 4,
          ),
          store.SoldStack(
            item_guid: 2,
            location: 1,
            held_count: 10,
            sold_count: 8,
          ),
        ],
        satchel: [],
      ),
      held: commodity.Held(..nothing_held(), items:),
      answer: store.Posted(
        credits: 100_000,
        order: Some(stored(
          order_id: 77,
          side: order_book.Sell,
          count: 12,
          price: 10,
        )),
        fills: [],
        next_expiry_in_ms: Some(lifetime_seconds * 1000),
      ),
    )
  assert left.held.items == [plain(2, stack_item, 1, 2)]
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      item_removed.message_id,
      item_removed.decode,
    )
    |> list.map(fn(gone) { #(gone.item_guid, gone.reason) })
    == [#(1, 13)]
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      item_count_changed.message_id,
      item_count_changed.decode,
    )
    |> list.map(fn(changed) {
      #(changed.item_guid, changed.count, changed.reason)
    })
    == [#(2, 2, 13)]
  assert results(left.effects)
    == [
      #(
        auction_post_result.PostOk,
        record(order_id: 77, buy: False, count: 12, price: 10),
        0,
      ),
    ]
  // A buy filled whole: no order id, the count as sent, the tax, the credits left.
  let sent = buy(stack_item, 3, 10_000)
  let left =
    answered(
      asking: commodity.Posting(sent:, taken: [], satchel: []),
      held: nothing_held(),
      answer: store.Posted(
        credits: 69_400,
        order: None,
        fills: [],
        next_expiry_in_ms: None,
      ),
    )
  assert left.held.credits == 69_400
  assert results(left.effects) == [#(auction_post_result.PostOk, sent, 600)]
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      currency_changed.message_id,
      currency_changed.decode,
    )
    |> list.map(fn(changed) { changed.total })
    == [69_400]
  // The satchel's row is sent when a sell took from it.
  let left =
    answered(
      asking: commodity.Posting(
        sent: sell(material_item, 5, 10),
        taken: [],
        satchel: [
          store.MaterialChange(material_id: material_id(), held: 30, after: 25),
        ],
      ),
      held: commodity.Held(..nothing_held(), materials: [
        store.HeldMaterial(material_id: material_id(), count: 30),
      ]),
      answer: store.Posted(
        credits: 100_000,
        order: None,
        fills: [],
        next_expiry_in_ms: None,
      ),
    )
  assert left.held.materials
    == [store.HeldMaterial(material_id: material_id(), count: 25)]
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      supply_satchel_update.message_id,
      supply_satchel_update.decode,
    )
    |> list.map(fn(row) { row.stack_count })
    == [25]
}

pub fn an_order_that_expires_while_its_owner_plays_leaves_the_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert #(_, store.SettleOrders(..), commodity.SettlingDue) =
    commodity.due(
      state: commodity.new(),
      account_id: store.AccountId(7),
      character_id: store.character_id(number: character_number),
      session_epoch: epoch(),
    )
  let gone = stored(order_id: 3, side: order_book.Sell, count: 4, price: 9)
  let left =
    answered(
      asking: commodity.SettlingDue,
      held: nothing_held(),
      answer: store.OrdersSettled(
        expired: [gone],
        orders: [],
        next_expiry_in_ms: None,
      ),
    )
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    )
    |> list.map(fn(removed) { #(removed.order, removed.event_type) })
    == [
      #(
        record(order_id: 3, buy: False, count: 4, price: 9),
        auction_event_type.Expired,
      ),
    ]
  assert list.contains(left.effects, commodity.ListMail)
    as "its letter is listed"
  // The list the client asked for is sent whole, so no 0x024B is.
  let left =
    answered(
      asking: commodity.SettlingAsked,
      held: nothing_held(),
      answer: store.OrdersSettled(
        expired: [gone],
        orders: [stored(order_id: 4, side: order_book.Buy, count: 1, price: 5)],
        next_expiry_in_ms: Some(5000),
      ),
    )
  assert list.map(market_support.sent_frames(left.effects), fn(sent) {
      sent.message_id
    })
    == [own_commodity_orders.message_id]
  let assert [listed] =
    bot_frames.decoded(
      market_support.sent_frames(left.effects),
      own_commodity_orders.message_id,
      own_commodity_orders.decode,
    )
  assert listed.orders == [record(order_id: 4, buy: True, count: 1, price: 5)]
  // The timer of the character asks the store for it.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(state, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Timer(timer: character_message.MarketTimer),
    )
  let assert [Ask(request: store.Market(request: store.SettleOrders(..)), ..)] =
    outs
  assert state.asking
    == Some(character_ask.Marketing(asking: commodity.SettlingDue, intent: None))
}

/// What the rule makes of the store's answers to a cancel.
pub fn a_cancel_that_names_no_order_of_the_player_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // The player's own list is the answer.
  let left =
    answered(
      asking: commodity.Cancelling,
      held: nothing_held(),
      answer: store.NoSuchOrder(
        orders: [stored(order_id: 4, side: order_book.Buy, count: 1, price: 5)],
        next_expiry_in_ms: None,
      ),
    )
  assert left.held == nothing_held()
  let assert [listed] =
    bot_frames.decoded(
      market_support.sent_frames(left.effects),
      own_commodity_orders.message_id,
      own_commodity_orders.decode,
    )
  assert listed.orders == [record(order_id: 4, buy: True, count: 1, price: 5)]
  assert !list.contains(left.effects, commodity.ListMail)
  // A cancel that stood takes the order out of the client's list and lists its letter.
  let left =
    answered(
      asking: commodity.Cancelling,
      held: nothing_held(),
      answer: store.Cancelled(
        order: stored(order_id: 4, side: order_book.Sell, count: 2, price: 5),
        next_expiry_in_ms: None,
      ),
    )
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    )
    |> list.map(fn(removed) { #(removed.order, removed.event_type) })
    == [
      #(
        record(order_id: 4, buy: False, count: 2, price: 5),
        auction_event_type.Cancelled,
      ),
    ]
  assert list.contains(left.effects, commodity.ListMail)
}

/// The effects that tell `name`'s process what happened to its orders, then that mail came.
fn telling(
  name: String,
  tells: List(chat_tell.Tell),
) -> List(commodity.Effect) {
  let target = step.CharacterNamed(folded_name: character_name.fold(name:))
  let watch = step.WatchId(50)
  list.flatten([
    [commodity.Chat(effect: chat.Watch(watch:, target:))],
    list.map(list.append(tells, [chat_tell.MailWaiting]), fn(tell) {
      commodity.Chat(effect: chat.TellWatched(watch:, tell:))
    }),
    [commodity.Chat(effect: chat.Unwatch(watch:))],
  ])
}

pub fn an_owner_online_is_told_of_each_fill_test() -> Nil {
  use <- owned_test.run(60_000)
  let fill = fn(order_id, left, filled, owner, name) {
    store.OrderFill(
      order: stored(order_id:, side: order_book.Sell, count: left, price: 10),
      filled:,
      owner: store.character_id(number: owner),
      owner_name: name,
    )
  }
  let left =
    answered_in(
      // The poster's own order 4 waits.
      state: shown_the_list([
        stored(order_id: 4, side: order_book.Sell, count: 4, price: 10),
      ]),
      asking: commodity.Posting(
        sent: buy(stack_item, 12, 10),
        taken: [],
        satchel: [],
      ),
      held: nothing_held(),
      answer: store.Posted(
        credits: 99_000,
        order: None,
        fills: [
          fill(1, 3, 2, 21, "Ann Ash"),
          fill(2, 0, 5, 22, "Bo Birch"),
          fill(3, 0, 1, 21, "Ann Ash"),
          fill(4, 0, 4, character_number, "Own Name"),
        ],
        next_expiry_in_ms: None,
      ),
    )
  let tells =
    list.filter(left.effects, fn(effect) {
      case effect {
        commodity.Chat(..) -> True
        _ -> False
      }
    })
  assert tells
    == list.append(
      telling("Ann Ash", [
        chat_tell.OrderFilled(
          order: record(order_id: 1, buy: False, count: 3, price: 10),
          filled: 2,
        ),
        chat_tell.OrderFilled(
          order: record(order_id: 3, buy: False, count: 0, price: 10),
          filled: 1,
        ),
      ]),
      telling("Bo Birch", [
        chat_tell.OrderFilled(
          order: record(order_id: 2, buy: False, count: 0, price: 10),
          filled: 5,
        ),
      ]),
    )
  // The poster's own order among them is told to its own client at once.
  assert bot_frames.decoded(
      market_support.sent_frames(left.effects),
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    )
    |> list.map(fn(removed) { #(removed.order.order_id, removed.event_type) })
    == [#(4, auction_event_type.Filled)]
  assert list.contains(left.effects, commodity.ListMail)
  // What the told character's own rule sends its client.
  let listed =
    shown_the_list([
      stored(order_id: 1, side: order_book.Sell, count: 5, price: 10),
    ])
  let order = record(order_id: 1, buy: False, count: 3, price: 10)
  let #(_, part) = commodity.told(state: listed, order:, filled: 2)
  assert bot_frames.decoded(
      market_support.sent_frames(part),
      commodity_order_filled.message_id,
      commodity_order_filled.decode,
    )
    |> list.map(fn(sent) { #(sent.order, sent.filled_count) })
    == [#(order, 2)]
  // Taken whole: its record holds no count, and the removal names the count traded.
  let #(_, whole) =
    commodity.told(
      state: listed,
      order: record(order_id: 1, buy: False, count: 0, price: 10),
      filled: 3,
    )
  assert bot_frames.decoded(
      market_support.sent_frames(whole),
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    )
    |> list.map(fn(sent) { #(sent.order, sent.event_type) })
    == [#(order, auction_event_type.Filled)]
}

fn kind(asking: commodity.Asking, seq: Option(Int)) -> character_ask.Kind {
  character_ask.Marketing(
    asking:,
    intent: option.map(seq, fn(seq) { #(seq, facts_support.none()) }),
  )
}

pub fn a_lost_market_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      commodity.Posting(sent: buy(stack_item, 1, 1), taken: [], satchel: []),
      commodity.Cancelling,
    ],
    fn(asking) {
      list.each([NoAnswerInTime, EndedBeforeAnswer], fn(outcome) {
        let assert character_ask.Ended(character_ask.Lost(..)) =
          character_ask.next(kind: kind(asking, Some(1)), outcome:)
        Nil
      })
    },
  )
  // And through the character's rule, from the client's cancel on.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(state, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: from_client(
        seq: 1,
        asked: market_asked.CommodityOrderCancel(CommodityOrderCancel(
          order_id: 5,
          item_id: stack_item,
          is_buy: 1,
        )),
      ),
    )
  let assert [
    Ask(
      request: store.Market(request: store.CancelOrder(
        order_id: 5,
        side: order_book.Buy,
        ..,
      )),
      ..,
    ),
  ] = outs
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(outcome: NoAnswerInTime),
    )
  assert driver.ends(outs:)
}

pub fn a_settlement_without_an_answer_lets_the_player_play_on_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("the timer's", kind(commodity.SettlingDue, None)),
      #("the list at world entry", kind(commodity.SettlingAsked, Some(1))),
      #(
        "the prices",
        kind(commodity.ReadingPrices(item_id: stack_item), Some(1)),
      ),
    ],
    fn(row) {
      let #(what, kind) = row
      list.each([NoAnswerInTime, EndedBeforeAnswer], fn(outcome) {
        let assert character_ask.ReadStore(character_ask.ForMarket(
          character_ask.MarketUnanswered(..),
        )) = character_ask.next(kind:, outcome:)
          as what
        Nil
      })
    },
  )
  // The settlement is asked again in a minute, a guess of the server's.
  let #(_, effects) =
    commodity.unanswered(
      asking: commodity.SettlingDue,
      state: commodity.new(),
      text: "no answer",
      now_ms: 1000,
    )
  let assert [commodity.Log(level: LogWarning, ..), commodity.Timer(..)] =
    effects
  // A list the client asked for that finds nothing run out is a list all the same, so asking
  // twice does nothing twice.
  let left =
    answered(
      asking: commodity.SettlingAsked,
      held: nothing_held(),
      answer: store.OrdersSettled(
        expired: [],
        orders: [],
        next_expiry_in_ms: None,
      ),
    )
  assert !list.contains(left.effects, commodity.ListMail)
  // Through the rule: the client's 0x03EC, no answer, and the player is still in the world.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(state, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: from_client(seq: 1, asked: own_orders_asked()),
    )
  let assert [Ask(request: store.Market(request: store.SettleOrders(..)), ..)] =
    outs
  let #(state, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(outcome: NoAnswerInTime),
    )
  assert !driver.ends(outs:)
  assert mail_support.settled(outs:) == [1] as "the client's request is settled"
  assert state.asking == None
}

fn own_orders_asked() -> market_asked.MarketAsked {
  market_asked.OwnCommodityOrdersRequest(
    own_commodity_orders_request.OwnCommodityOrdersRequest,
  )
}

/// The client's commodity request as the unit forwards it.
fn from_client(
  seq seq: Int,
  asked asked: market_asked.MarketAsked,
) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.AfterUnit(client_request.Market(asked:)),
    facts: facts_support.none(),
  )
}

fn store_says(answer: store.MarketAnswer) -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForMarket(answer:)),
  )
}

/// What the store says of a settlement that leaves `orders`, after `expired` ran out.
fn settled(
  expired expired: List(store.MarketOrder),
  orders orders: List(store.MarketOrder),
) -> character_message.Message {
  store_says(store.OrdersSettled(expired:, orders:, next_expiry_in_ms: None))
}

fn timer() -> character_message.Message {
  character_message.Timer(timer: character_message.MarketTimer)
}

/// The waiting sell of order 3 with `count` left.
fn selling(count: Int) -> store.MarketOrder {
  stored(order_id: 3, side: order_book.Sell, count:, price: 10)
}

/// Another player's trade with order 3, as it is told: `left` of it is left.
fn trade_told(left left: Int, filled filled: Int) -> character_message.Message {
  character_message.Told(tell: chat_tell.OrderFilled(
    order: record(order_id: 3, buy: False, count: left, price: 10),
    filled:,
  ))
}

/// The ids of the frames the messages have the character send, after its client was sent order 3
/// with `count` left as its list of own orders.
fn sent_after_a_list(
  count count: Int,
  messages messages: List(character_message.Message),
) -> List(Int) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(state, _) =
    driver.steps(state: player.character, rules:, messages: [
      from_client(seq: 1, asked: own_orders_asked()),
      settled(expired: [], orders: [selling(count)]),
    ])
  let #(_, sent) =
    list.fold(messages, #(state, []), fn(so_far, message) {
      let #(state, outs) =
        character_rule.step(
          state: so_far.0,
          rules:,
          now: world_entry_support.now(),
          message:,
        )
      #(state, list.append(so_far.1, driver.all_frames(outs:)))
    })
  list.map(sent, fn(frame) { frame.message_id })
}

pub fn a_trade_is_sent_only_when_it_lowers_the_clients_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let filled = commodity_order_filled.message_id
  let removed = commodity_order_removed.message_id
  let cancel =
    from_client(
      seq: 2,
      asked: market_asked.CommodityOrderCancel(CommodityOrderCancel(
        order_id: 3,
        item_id: stack_item,
        is_buy: 0,
      )),
    )
  list.each(
    [
      #(
        "two trades told in the order they were made",
        10,
        [trade_told(left: 6, filled: 4), trade_told(left: 0, filled: 6)],
        [filled, removed],
      ),
      #(
        "the later of two trades told first",
        10,
        [trade_told(left: 0, filled: 6), trade_told(left: 6, filled: 4)],
        [removed],
      ),
      #(
        "a trade told after a cancel",
        10,
        [
          cancel,
          store_says(store.Cancelled(order: selling(6), next_expiry_in_ms: None)),
          trade_told(left: 6, filled: 4),
        ],
        [removed],
      ),
      #(
        "a trade told after a list that holds it",
        6,
        [trade_told(left: 6, filled: 4)],
        [],
      ),
      #(
        "a trade told after the order ran out",
        10,
        [
          timer(),
          settled(expired: [selling(6)], orders: []),
          trade_told(left: 6, filled: 4),
        ],
        [removed],
      ),
      // The timer's settlement sends no list, so the client still shows 10.
      #(
        "a trade told after a settlement that had counted it",
        10,
        [
          timer(),
          settled(expired: [], orders: [selling(6)]),
          trade_told(left: 6, filled: 4),
        ],
        [filled],
      ),
    ],
    fn(row) {
      let #(what, count, messages, sent) = row
      assert sent_after_a_list(count:, messages:) == sent as what
    },
  )
}

pub fn a_settlement_without_an_answer_is_asked_again_for_the_whole_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let lost = character_message.Answered(outcome: NoAnswerInTime)
  let asking = fn(asking) {
    Some(character_ask.Marketing(asking:, intent: None))
  }
  list.each(
    [
      #(
        "the list at world entry",
        from_client(seq: 1, asked: own_orders_asked()),
      ),
      #("an expiry", timer()),
    ],
    fn(row) {
      let #(what, first) = row
      let #(player, rules) = driver.a_medic_at(level: 3)
      let mail_listed =
        character.State(
          ..player.character,
          mail: mail.Listed(own_realm: mail_support.realm(), mails: []),
        )
      let #(state, _) =
        driver.steps(state: mail_listed, rules:, messages: [
          first,
          lost,
          timer(),
        ])
      assert state.asking == asking(commodity.SettlingAsked) as what
      // The lost settlement may have committed: nothing is found run out, and the whole list
      // and the mail are sent all the same.
      let #(_, outs) =
        driver.steps(state:, rules:, messages: [
          settled(expired: [], orders: [selling(4)]),
        ])
      assert list.map(driver.all_frames(outs:), fn(frame) { frame.message_id })
        == [own_commodity_orders.message_id]
        as what
      assert mail_support.asks_the_mail(outs:) as what
      // Once the list was sent, the next expiry is settled as any is.
      let #(state, _) =
        driver.steps(state: player.character, rules:, messages: [
          first,
          lost,
          timer(),
          settled(expired: [], orders: [selling(4)]),
          timer(),
        ])
      assert state.asking == asking(commodity.SettlingDue) as what
    },
  )
}

pub fn another_answer_does_not_push_a_settlements_retry_later_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    commodity.unanswered(
      asking: commodity.SettlingDue,
      state: commodity.new(),
      text: "no answer",
      now_ms: 1000,
    )
  list.each(
    [
      #("an order that runs out later", Some(lifetime_seconds * 1000), 61_000),
      #("no order left", None, 61_000),
      #("an order that runs out sooner", Some(5000), 6000),
    ],
    fn(row) {
      let #(what, next_expiry_in_ms, moment) = row
      let assert Ok(left) =
        commodity.answered(
          asking: commodity.Posting(
            sent: sell(stack_item, 1, 10),
            taken: [],
            satchel: [],
          ),
          character_id: store.character_id(number: character_number),
          state:,
          held: nothing_held(),
          tables: tables(),
          now_ms: 1000,
          answer: store.Posted(
            credits: 100_000,
            order: None,
            fills: [],
            next_expiry_in_ms:,
          ),
        )
      assert left.state.expiry_ms == Some(moment) as what
    },
  )
}

pub fn a_write_a_later_login_stopped_is_a_warning_and_a_broken_constraint_an_error_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(store.MarketNotHeld, LogWarning),
      #(store.MarketRefused(constraint: "market_order_pkey"), LogError),
    ],
    fn(row) {
      let #(answer, level) = row
      let left =
        answered(asking: commodity.Cancelling, held: nothing_held(), answer:)
      assert list.filter_map(left.effects, fn(effect) {
          case effect {
            commodity.Log(level:, ..) -> Ok(level)
            _ -> Error(Nil)
          }
        })
        == [level]
    },
  )
}

/// The exchange of a client that was sent order 3 with 10 left as its list of own orders, the
/// next of which runs out in 5 seconds.
fn shown_ten() -> commodity.State {
  answered(
    asking: commodity.SettlingAsked,
    held: nothing_held(),
    answer: store.OrdersSettled(
      expired: [],
      orders: [selling(10)],
      next_expiry_in_ms: Some(5000),
    ),
  ).state
}

pub fn a_trade_the_push_missed_has_the_mail_listed_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = shown_ten()
  let whole = [own_commodity_orders.message_id]
  let removed = [commodity_order_removed.message_id]
  let asked = commodity.SettlingAsked
  let due = commodity.SettlingDue
  list.each(
    [
      #("taken whole, the client's list", asked, [], [], whole, True),
      #("taken whole, the timer's", due, [], [], whole, True),
      #(
        "taken in part, the client's list",
        asked,
        [],
        [selling(6)],
        whole,
        True,
      ),
      #("taken in part, the timer's", due, [], [selling(6)], [], True),
      #("untouched, the client's list", asked, [], [selling(10)], whole, False),
      #("untouched, the timer's", due, [], [selling(10)], [], False),
      #("run out, the timer's", due, [selling(10)], [], removed, True),
    ],
    fn(row) {
      let #(what, asking, expired, orders, frames, mail) = row
      let left =
        answered_in(
          state:,
          asking:,
          held: nothing_held(),
          answer: store.OrdersSettled(
            expired:,
            orders:,
            next_expiry_in_ms: None,
          ),
        )
      assert list.map(market_support.sent_frames(left.effects), fn(sent) {
          sent.message_id
        })
        == frames
        as what
      assert list.contains(left.effects, commodity.ListMail) == mail as what
    },
  )
}

pub fn a_cancel_of_an_order_traded_unseen_has_the_mail_listed_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = shown_ten()
  list.each(
    [
      #("the order was taken whole", [], True),
      #("every order stands as shown", [selling(10)], False),
    ],
    fn(row) {
      let #(what, orders, mail) = row
      let left =
        answered_in(
          state:,
          asking: commodity.Cancelling,
          held: nothing_held(),
          answer: store.NoSuchOrder(orders:, next_expiry_in_ms: None),
        )
      assert list.map(market_support.sent_frames(left.effects), fn(sent) {
          sent.message_id
        })
        == [own_commodity_orders.message_id]
        as what
      assert list.contains(left.effects, commodity.ListMail) == mail as what
    },
  )
}

pub fn a_join_from_inside_the_world_settles_and_sends_the_whole_order_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, _) = driver.a_medic_at(level: 3)
  // A play from character select: the client asks its own orders, so the server does not.
  assert commodity.timer_started(state: player.character.market, now_ms: 0)
    == []
  let #(joined, _, _) =
    world_entry_support.rejoined(
      character: character.State(..player.character, market: shown_ten()),
      entered: player.unit,
    )
  assert commodity.timer_started(state: joined.market, now_ms: 0)
    == [deadline_timer.StartDeadlineTimer(after_ms: 0)]
    as "no 0x03EC comes, so the settlement is due at once"
  let rules =
    world_entry_support.character_rules(character: joined, tables: tables())
  let step = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let mail_listed =
    character.State(
      ..joined,
      mail: mail.Listed(own_realm: mail_support.realm(), mails: []),
    )
  let #(state, outs) = step(mail_listed, timer())
  let assert [
    Ask(
      request: store.Market(request: store.SettleOrders(..)),
      kind: character_ask.Marketing(
        asking: commodity.SettlingAsked,
        intent: None,
      ),
    ),
  ] = outs
    as "the whole list is asked"
  let #(state, outs) =
    step(
      state,
      store_says(store.OrdersSettled(
        expired: [],
        orders: [selling(4)],
        next_expiry_in_ms: Some(5000),
      )),
    )
  assert list.map(driver.all_frames(outs:), fn(sent) { sent.message_id })
    == [own_commodity_orders.message_id]
  assert list.filter_map(outs, fn(out) {
      case out {
        character_out.MovesDeadline(timer: character_out.OfMarket, move:) ->
          Ok(move)
        _ -> Error(Nil)
      }
    })
    == [deadline_timer.StartDeadlineTimer(after_ms: 5000)]
  assert !mail_support.asks_the_mail(outs:) as "the entry lists the mail itself"
  let #(_, outs) = step(state, trade_told(left: 1, filled: 3))
  assert list.map(driver.all_frames(outs:), fn(sent) { sent.message_id })
    == [commodity_order_filled.message_id]
}
