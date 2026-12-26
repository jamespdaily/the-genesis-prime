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
//// The items are the client's: 3908 (stacks to 250), 4685 (one charge), 50536 (five charges),
//// 78089 (held by the supply satchel) and 11539 (bound on pickup).

import character/world_entry_support
import genesis_prime/character/character_ask.{EndedBeforeAnswer, NoAnswerInTime}
import genesis_prime/character/character_name
import genesis_prime/character/character_rule.{Ask}
import genesis_prime/character/chat/chat
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/data/message/auction_event_type
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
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
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/item/reward_property
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/item_builder
import support/mail_support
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
  let assert Ok(epoch) = store.session_epoch(number: 3)
  epoch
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

/// The order the client sends.
fn order(
  item item: Int,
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
    item_id: item,
    count:,
    price_per_unit: price,
    price_per_unit_again: price,
    is_buy: flag(buy),
    force_immediate: flag(at_once),
    list_time: 0,
    expiration_time: 0,
  )
}

fn sell(item: Int, count: Int, price: Int) -> CommodityOrder {
  order(item:, count:, price:, buy: False, at_once: False)
}

fn buy(item: Int, count: Int, price: Int) -> CommodityOrder {
  order(item:, count:, price:, buy: True, at_once: False)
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

/// The frames these effects send, in order.
fn frames(effects: List(commodity.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      commodity.Send(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

/// Each frame of `message_id` among these, read back.
fn decoded(
  frames: List(Frame),
  message_id: Int,
  decode: fn(BitArray) -> Result(a, b),
) -> List(a) {
  list.filter_map(frames, fn(sent) {
    case sent.message_id == message_id {
      True -> {
        let assert Ok(message) = decode(sent.body) as "the frame reads back"
        Ok(message)
      }
      False -> Error(Nil)
    }
  })
}

/// The result, the order and the cost of the 0x06DB among these effects.
fn results(
  effects: List(commodity.Effect),
) -> List(#(AuctionPostResult, CommodityOrder, Int)) {
  decoded(
    frames(effects),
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
      #(store.NoOrderToFill, auction_post_result.CannotFillOrder),
      #(store.OnlyPartToFill, auction_post_result.NotEnoughToFillQuantity),
      #(store.OrderLimitReached, auction_post_result.TooManyOrders),
      #(store.NotEnoughCredits, auction_post_result.NotEnoughCash),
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
    request: store.PostOrder(taken:, satchel:, ..),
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
  let assert Ok(left) =
    commodity.answered(
      asking:,
      character_id: store.character_id(number: character_number),
      state: commodity.new(),
      held:,
      tables: tables(),
      now_ms: 1000,
      answer:,
    )
  left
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
    ..order(item: stack_item, count:, price:, buy:, at_once: False),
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
      fee_percent: 12,
      credits_cap: currency.credits_cap(tables: tables()),
    )
  let post = fn(side, count, price, at_once, tax) {
    commodity.Ask(
      request: store.PostOrder(
        account_id: store.AccountId(7),
        character_id: store.character_id(number: character_number),
        session_epoch: epoch(),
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
      asking: commodity.Posting(
        sent: order(
          item: stack_item,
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
      order: order(
        item: stack_item,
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
  assert decoded(
      frames(left.effects),
      item_removed.message_id,
      item_removed.decode,
    )
    |> list.map(fn(gone) { #(gone.item_guid, gone.reason) })
    == [#(1, 13)]
  assert decoded(
      frames(left.effects),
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
  assert decoded(
      frames(left.effects),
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
  assert decoded(
      frames(left.effects),
      supply_satchel_update.message_id,
      supply_satchel_update.decode,
    )
    |> list.map(fn(row) { row.stack_count })
    == [25]
}

pub fn an_order_that_expires_while_its_owner_plays_leaves_the_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert commodity.Ask(
    request: store.SettleOrders(..),
    asking: commodity.SettlingDue,
  ) = commodity.due(player: player(), tables: tables())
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
  assert decoded(
      frames(left.effects),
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
  assert list.map(frames(left.effects), fn(sent) { sent.message_id })
    == [own_commodity_orders.message_id]
  let assert [listed] =
    decoded(
      frames(left.effects),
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
    decoded(
      frames(left.effects),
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
  assert decoded(
      frames(left.effects),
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
    answered(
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
        chat_tell.OrderPartlyFilled(
          order: record(order_id: 1, buy: False, count: 3, price: 10),
          filled: 2,
        ),
        chat_tell.OrderFilledWhole(order: record(
          order_id: 3,
          buy: False,
          count: 1,
          price: 10,
        )),
      ]),
      telling("Bo Birch", [
        chat_tell.OrderFilledWhole(order: record(
          order_id: 2,
          buy: False,
          count: 5,
          price: 10,
        )),
      ]),
    )
  // The poster's own order among them is told to its own client at once.
  assert decoded(
      frames(left.effects),
      commodity_order_removed.message_id,
      commodity_order_removed.decode,
    )
    |> list.map(fn(removed) { #(removed.order.order_id, removed.event_type) })
    == [#(4, auction_event_type.Filled)]
  assert list.contains(left.effects, commodity.ListMail)
  // What the told character's own rule sends its client.
  let order = record(order_id: 1, buy: False, count: 3, price: 10)
  let part =
    commodity.told(tell: chat_tell.OrderPartlyFilled(order:, filled: 2))
  assert decoded(
      frames(part),
      commodity_order_filled.message_id,
      commodity_order_filled.decode,
    )
    |> list.map(fn(sent) { #(sent.order, sent.filled_count) })
    == [#(order, 2)]
  let whole = commodity.told(tell: chat_tell.OrderFilledWhole(order:))
  assert decoded(
      frames(whole),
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
        let assert character_ask.Lost(..) =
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
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.Market(
          asked: market_asked.CommodityOrderCancel(CommodityOrderCancel(
            order_id: 5,
            item_id: stack_item,
            is_buy: 1,
          )),
        ),
        facts: facts_support.none(),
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
        let assert character_ask.MarketUnanswered(..) =
          character_ask.next(kind:, outcome:)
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
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.Market(asked: own_orders_asked()),
        facts: facts_support.none(),
      ),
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
