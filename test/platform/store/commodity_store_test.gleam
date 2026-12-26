//// The commodity exchange on the real store, against a migrated database of the test's own.
//// Expected values come from these places.
//// - The store's contract in the doc comments of `MarketRequest` and `MarketAnswer`
////   (`genesis_prime/platform/store/store`): a post, a cancel or a settlement changes all it
////   names or nothing, and the database is the only copy of the order book.
//// - The design: goods and money come by mail; the oldest order at the best price wins; a trade
////   is at the waiting order's price; the tax is never returned; a letter passes a full inbox,
////   never runs out and cannot be returned; the letters' sender is creature 25209, type 4 (a
////   guess of the server's).
//// - GameFormula 1075 `dataint01`: the seller's fee is 12 percent. 1074 `datafloat01`: an order
////   lasts 7 days.
//// - `0x1406b1300`: a letter's body is `order id:item id:count:price:fifth`, and its letter
////   number is 1 bought, 2 buy cancelled, 3 buy expired, 27 sold, 28 sell cancelled, 29 sell
////   expired. `MailSystemLib.EmailType`: 4 is the commodity exchange.
//// - The text ids are the client's: 396520, 396521 (bought), 396524, 396525 (buy cancelled),
////   396526, 396527 (buy expired), 543644, 543646 (sold), 543649, 543650 (sell cancelled),
////   543655, 543656 (sell expired).
//// The item is the client's 3908, which stacks to 250. Migration 0111 gives a payment's mail.

import genesis_prime/character/mail/mail
import genesis_prime/data/message/mail_entry
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/market/order_book.{
  Bought, Buy, BuyCancelled, BuyExpired, Sell, SellCancelled, SellExpired, Sold,
}
import genesis_prime/platform/store/store.{type MailKind, Exchange}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support
import pog
import support/account_race_support
import support/character_support
import support/character_tables
import support/chat_store_support
import support/database_support
import support/event_wait
import support/mail_store_support.{type Cast} as db
import support/table_lock_support
import tools/owned_test
import unitest

const item = 3908

/// An order's time: 7 days.
const lifetime_seconds = 604_800

/// The least tax of a buy order (GameFormula 1130).
const tax = 500

/// A character that posts, with what its requests carry.
type Who {
  Who(account: store.AccountId, number: Int, epoch: store.SessionEpoch)
}

fn mine(cast: Cast) -> Who {
  Who(cast.account, cast.mine, cast.epoch)
}

fn theirs(cast: Cast) -> Who {
  Who(cast.account, cast.theirs, cast.their_epoch)
}

/// A third character of the account, holding the cast's credits.
fn third(cast: Cast) -> Who {
  let number =
    character_support.insert(
      pool: cast.store.pool,
      account: cast.account,
      name: "Cy Dell",
      class_id: 1,
      path: 2,
    )
  db.set_credits(
    store: cast.store,
    character_id: number,
    amount: db.cast_credits,
  )
  Who(cast.account, number, login(cast, number))
}

fn login(cast: Cast, number: Int) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: cast.store,
    account: cast.account,
    character_id: store.character_id(number),
  )
}

/// A stack of `count` of the item in the bag slot `slot` of the character, as what a sell takes
/// whole.
fn stack(cast: Cast, who: Who, slot: Int, count: Int) -> store.SoldStack {
  let held =
    db.give_item(
      store: cast.store,
      character_id: who.number,
      item2_id: item,
      bag_index: slot,
      stack_count: count,
    )
  store.SoldStack(
    item_guid: held.item_guid,
    location: 1,
    held_count: count,
    sold_count: count,
  )
}

/// The post of an order by the character, which holds what the database holds now.
fn post(
  cast cast: Cast,
  who who: Who,
  side side: order_book.Side,
  count count: Int,
  price price: Int,
  at_once at_once: Bool,
  taken taken: List(store.SoldStack),
) -> store.MarketRequest {
  store.PostOrder(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    order: store.NewOrder(
      taker: order_book.Taker(
        owner: who.number,
        side:,
        item2_id: item,
        count:,
        price:,
        at_once:,
      ),
      credits_held: db.credits_of(store: cast.store, character_id: who.number),
      tax: case side, at_once {
        Buy, False -> tax
        _, _ -> 0
      },
      order_limit: 30,
      taken:,
      satchel: [],
      limits: order_book.Limits(
        stack_size: 250,
        charges: 0,
        fee_percent: 12,
        credits_cap: 999_999_999,
      ),
      lifetime_seconds:,
    ),
  )
}

/// A waiting sell of a new stack of `count` in the bag slot `slot`.
fn selling(
  cast: Cast,
  who: Who,
  slot: Int,
  count: Int,
  price: Int,
) -> store.MarketRequest {
  let taken = [stack(cast, who, slot, count)]
  post(cast:, who:, side: Sell, count:, price:, at_once: False, taken:)
}

fn buying(cast: Cast, who: Who, count: Int, price: Int) -> store.MarketRequest {
  post(cast:, who:, side: Buy, count:, price:, at_once: False, taken: [])
}

fn ask(cast: Cast, request: store.MarketRequest) -> store.MarketAnswer {
  let assert store.ForMarket(answer) =
    account_store_support.ask(
      store: cast.store,
      request: store.Market(request:),
    )
    as "a market request is answered with the answer of the market"
  answer
}

/// The id of the order that waits after the post, which must stand.
fn waits(cast: Cast, request: store.MarketRequest) -> Int {
  let assert store.Posted(order: Some(order), ..) = ask(cast, request)
    as "the post stands and waits"
  order.order_id
}

fn cancel(
  who: Who,
  order_id: Int,
  item_id: Int,
  side: order_book.Side,
) -> store.MarketRequest {
  store.CancelOrder(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
    order_id:,
    item2_id: Item2Id(item_id),
    side:,
  )
}

fn settle(who: Who) -> store.MarketRequest {
  store.SettleOrders(
    account_id: who.account,
    character_id: store.character_id(who.number),
    session_epoch: who.epoch,
  )
}

/// Every order's id, owner, whether it buys, the count left and the price.
fn orders(cast: Cast) -> List(#(Int, Int, Bool, Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select order_id, owner_id, is_buy, count_left, price_per_unit from \"character\".market_order order by order_id",
    )
    |> pog.returning({
      use order_id <- decode.field(0, decode.int)
      use owner <- decode.field(1, decode.int)
      use buy <- decode.field(2, decode.bool)
      use count <- decode.field(3, decode.int)
      use price <- decode.field(4, decode.int)
      decode.success(#(order_id, owner, buy, count, price))
    })
    |> pog.execute(cast.store.pool)
    as "the orders were read"
  returned.rows
}

/// The count of each stack in the character's bags, by guid: the cast wears a starting gear,
/// which is no stack of the bags.
fn holds(cast: Cast, who: Who) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select stack_count from character_item where character_id = $1 and location = 1 order by item_guid",
    )
    |> pog.parameter(pog.int(who.number))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(cast.store.pool)
    as "the stacks were read"
  returned.rows
}

/// The character's mail as the store lists it.
fn mails(cast: Cast, who: Who) -> List(store.StoredMail) {
  db.settle(
    store: cast.store,
    account: who.account,
    character_id: who.number,
    epoch: who.epoch,
  )
}

/// Each letter's kind, body, credits and the count of each of its stacks.
fn letters(cast: Cast, who: Who) -> List(#(MailKind, String, Int, List(Int))) {
  list.map(mails(cast, who), fn(sent) {
    #(
      sent.kind,
      sent.body,
      sent.gift_credits,
      list.map(sent.items, fn(held) {
        assert held.item2_id == Item2Id(item)
        held.stack_count
      }),
    )
  })
}

fn body(order_id: Int, count: Int, price: Int, fifth: Int) -> String {
  list.map([order_id, item, count, price, fifth], int.to_string)
  |> string.join(":")
}

fn credits(cast: Cast, who: Who) -> Int {
  db.credits_of(store: cast.store, character_id: who.number)
}

/// The order's time made a day past.
fn run_out(cast: Cast, order_id: Int) -> Nil {
  chat_store_support.run(
    store: cast.store,
    sql: "update \"character\".market_order set listed_at = now() - interval '8 days', expires_at = now() - interval '1 day' where order_id = "
      <> int.to_string(order_id),
  )
}

pub fn a_sell_order_takes_the_items_and_a_buy_order_the_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let assert store.Posted(
    credits: 5000,
    order: Some(sell),
    fills: [],
    next_expiry_in_ms: Some(next),
  ) = ask(cast, selling(cast, mine(cast), 0, 10, 100))
  assert sell.item2_id == Item2Id(item)
    && sell.side == Sell
    && sell.count_left == 10
    && sell.price_per_unit == 100
  assert sell.expires_at_unix_ms - sell.listed_at_unix_ms
    == lifetime_seconds * 1000
  assert next > 604_700_000 && next <= 604_800_000
  assert holds(cast, mine(cast)) == []
  // A buy takes count x price and the tax from the purse.
  let assert store.Posted(credits: 4440, order: Some(buy), fills: [], ..) =
    ask(cast, buying(cast, theirs(cast), 3, 20))
  assert credits(cast, theirs(cast)) == 4440
  // Part of a stack leaves the rest in its place.
  let taken = [
    store.SoldStack(..stack(cast, mine(cast), 1, 10), sold_count: 4),
  ]
  let second =
    waits(
      cast,
      post(
        cast:,
        who: mine(cast),
        side: Sell,
        count: 4,
        price: 100,
        at_once: False,
        taken:,
      ),
    )
  assert holds(cast, mine(cast)) == [6]
  assert orders(cast)
    == [
      #(sell.order_id, cast.mine, False, 10, 100),
      #(buy.order_id, cast.theirs, True, 3, 20),
      #(second, cast.mine, False, 4, 100),
    ]
  account_store_support.stop(cast.store)
}

pub fn a_fill_pays_both_sides_by_letter_test() -> Nil {
  use <- owned_test.run(60_000)
  the_buyer_posts()
  the_seller_posts()
  several_owners()
  an_own_order()
}

fn the_buyer_posts() -> Nil {
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 10, 100))
  // 4 at 100 from the waiting order, under the buyer's own 120; the tax on 4 x 120 is the least.
  let assert store.Posted(credits: 4100, order: None, fills: [fill], ..) =
    ask(cast, buying(cast, theirs(cast), 4, 120))
  assert fill.filled == 4
    && fill.order.order_id == oid
    && fill.order.count_left == 6
    && fill.owner == store.character_id(cast.mine)
    && fill.owner_name == db.name_of(store: cast.store, character_id: cast.mine)
  assert letters(cast, theirs(cast))
    == [#(Exchange(Bought), body(0, 4, 100, 120), 0, [4])]
  assert letters(cast, mine(cast))
    == [#(Exchange(Sold), body(oid, 4, 100, 48), 352, [])]
  assert credits(cast, mine(cast)) == 5000 as "paid by mail"
  assert orders(cast) == [#(oid, cast.mine, False, 6, 100)]
  account_store_support.stop(cast.store)
}

fn the_seller_posts() -> Nil {
  let cast = db.cast()
  let oid = waits(cast, buying(cast, theirs(cast), 5, 50))
  assert credits(cast, theirs(cast)) == 5000 - 250 - tax
  let assert store.Posted(credits: 5000, order: None, fills: [fill], ..) =
    ask(cast, selling(cast, mine(cast), 0, 5, 40))
  assert fill.filled == 5 && fill.order.count_left == 0
  assert letters(cast, mine(cast))
    == [#(Exchange(Sold), body(0, 5, 50, 30), 220, [])]
  assert letters(cast, theirs(cast))
    == [#(Exchange(Bought), body(oid, 5, 50, 50), 0, [5])]
  assert orders(cast) == []
  account_store_support.stop(cast.store)
}

fn several_owners() -> Nil {
  let cast = db.cast()
  let other = third(cast)
  let first = waits(cast, selling(cast, mine(cast), 0, 2, 10))
  let second = waits(cast, selling(cast, other, 0, 3, 10))
  let assert store.Posted(order: None, fills: [_, _], ..) =
    ask(
      cast,
      post(
        cast:,
        who: theirs(cast),
        side: Buy,
        count: 5,
        price: 10,
        at_once: True,
        taken: [],
      ),
    )
  assert credits(cast, theirs(cast)) == 4950 as "Buy Now has no tax"
  assert letters(cast, theirs(cast))
    == [#(Exchange(Bought), body(0, 5, 10, 10), 0, [5])]
  assert letters(cast, mine(cast))
    == [#(Exchange(Sold), body(first, 2, 10, 2), 18, [])]
  assert letters(cast, other)
    == [#(Exchange(Sold), body(second, 3, 10, 3), 27, [])]
  account_store_support.stop(cast.store)
}

fn an_own_order() -> Nil {
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 4, 10))
  let assert store.Posted(order: None, fills: [_], ..) =
    ask(cast, buying(cast, mine(cast), 4, 10))
  assert letters(cast, mine(cast))
    == [
      #(Exchange(Bought), body(0, 4, 10, 10), 0, [4]),
      #(Exchange(Sold), body(oid, 4, 10, 4), 36, []),
    ]
  account_store_support.stop(cast.store)
}

pub fn a_fill_reaches_an_owner_who_is_offline_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 5, 10))
  let assert store.Posted(fills: [_], ..) =
    ask(cast, buying(cast, theirs(cast), 5, 10))
  // The next login of the owner reads the letter.
  let later = Who(..mine(cast), epoch: login(cast, cast.mine))
  assert letters(cast, later)
    == [#(Exchange(Sold), body(oid, 5, 10, 6), 44, [])]
  account_store_support.stop(cast.store)
}

pub fn a_cancel_returns_what_is_left_and_keeps_the_tax_test() -> Nil {
  use <- owned_test.run(60_000)
  // A buy: the credits come back by letter, the tax does not.
  let cast = db.cast()
  let oid = waits(cast, buying(cast, theirs(cast), 3, 20))
  let assert store.Cancelled(order:, next_expiry_in_ms: None) =
    ask(cast, cancel(theirs(cast), oid, item, Buy))
  assert order.order_id == oid && order.count_left == 3
  assert letters(cast, theirs(cast))
    == [#(Exchange(BuyCancelled), body(oid, 3, 20, 20), 60, [])]
  assert credits(cast, theirs(cast)) == 4440
  assert orders(cast) == []
  // A sell: the items come back.
  let sell = waits(cast, selling(cast, mine(cast), 0, 10, 100))
  let assert store.Cancelled(..) =
    ask(cast, cancel(mine(cast), sell, item, Sell))
  assert letters(cast, mine(cast))
    == [#(Exchange(SellCancelled), body(sell, 10, 100, 100), 0, [10])]
  account_store_support.stop(cast.store)
  // Part filled: what is left comes back.
  let cast = db.cast()
  let sell = waits(cast, selling(cast, mine(cast), 0, 10, 10))
  let assert store.Posted(..) = ask(cast, buying(cast, theirs(cast), 4, 10))
  let assert store.Cancelled(order:, ..) =
    ask(cast, cancel(mine(cast), sell, item, Sell))
  assert order.count_left == 6
  let assert [_sold, returned] = letters(cast, mine(cast))
  assert returned == #(Exchange(SellCancelled), body(sell, 6, 10, 10), 0, [6])
  account_store_support.stop(cast.store)
}

pub fn a_cancel_that_names_no_order_of_the_player_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 10, 100))
  let rows = orders(cast)
  list.each(
    [
      #("another's", cancel(theirs(cast), oid, item, Sell), []),
      #("gone", cancel(mine(cast), oid + 1000, item, Sell), [oid]),
      #("the wrong item", cancel(mine(cast), oid, 4685, Sell), [oid]),
      #("the wrong side", cancel(mine(cast), oid, item, Buy), [oid]),
    ],
    fn(row) {
      let #(what, request, own) = row
      let assert store.NoSuchOrder(orders: listed, ..) = ask(cast, request)
        as what
      assert list.map(listed, fn(order) { order.order_id }) == own as what
      assert orders(cast) == rows as what
    },
  )
  assert letters(cast, mine(cast)) == []
  assert letters(cast, theirs(cast)) == []
  account_store_support.stop(cast.store)
}

pub fn expired_orders_are_settled_at_world_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let sell = waits(cast, selling(cast, mine(cast), 0, 5, 10))
  let buy = waits(cast, buying(cast, mine(cast), 2, 5))
  let fresh = waits(cast, selling(cast, mine(cast), 1, 1, 50))
  run_out(cast, sell)
  run_out(cast, buy)
  let assert store.OrdersSettled(
    expired:,
    orders: left,
    next_expiry_in_ms: Some(next),
  ) = ask(cast, settle(mine(cast)))
  assert list.map(expired, fn(order) { order.order_id }) == [sell, buy]
  assert list.map(left, fn(order) { order.order_id }) == [fresh]
  assert next > 604_000_000
  assert letters(cast, mine(cast))
    == [
      #(Exchange(SellExpired), body(sell, 5, 10, 10), 0, [5]),
      #(Exchange(BuyExpired), body(buy, 2, 5, 5), 10, []),
    ]
  assert orders(cast) == [#(fresh, cast.mine, False, 1, 50)]
  // Asked again, nothing runs out twice.
  let assert store.OrdersSettled(expired: [], ..) =
    ask(cast, settle(mine(cast)))
  assert list.length(letters(cast, mine(cast))) == 2
  account_store_support.stop(cast.store)
}

pub fn prices_average_the_best_1_10_and_50_units_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let prices = fn() { ask(cast, store.ReadPrices(item2_id: Item2Id(item))) }
  let none = store.MarketSide(orders: 0, prices: #(0, 0, 0))
  assert prices() == store.PricesRead(buys: none, sells: none)
  let cheapest = waits(cast, selling(cast, mine(cast), 0, 1, 10))
  let _order = waits(cast, selling(cast, mine(cast), 1, 9, 20))
  let _order = waits(cast, selling(cast, mine(cast), 2, 5, 30))
  let _order = waits(cast, buying(cast, theirs(cast), 1, 5))
  let _order = waits(cast, buying(cast, theirs(cast), 2, 4))
  // The counts are of orders. Sells round up (the best 50 are all 15 units: 340/15), buys down
  // (13/3).
  let buys = store.MarketSide(orders: 2, prices: #(5, 4, 4))
  assert prices()
    == store.PricesRead(
      buys:,
      sells: store.MarketSide(orders: 3, prices: #(10, 19, 23)),
    )
  // An order that ran out is in no price and no count: 9 at 20 and 5 at 30 are left.
  run_out(cast, cheapest)
  assert prices()
    == store.PricesRead(
      buys:,
      sells: store.MarketSide(orders: 2, prices: #(20, 21, 24)),
    )
  account_store_support.stop(cast.store)
}

pub fn own_orders_are_listed_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  assert ask(cast, settle(mine(cast)))
    == store.OrdersSettled(expired: [], orders: [], next_expiry_in_ms: None)
  let sell = waits(cast, selling(cast, mine(cast), 0, 2, 30))
  let buy = waits(cast, buying(cast, mine(cast), 3, 4))
  let _order = waits(cast, buying(cast, theirs(cast), 1, 2))
  let assert store.OrdersSettled(expired: [], orders: listed, ..) =
    ask(cast, settle(mine(cast)))
  assert list.map(listed, fn(order) {
      #(order.order_id, order.side, order.count_left, order.price_per_unit)
    })
    == [#(sell, Sell, 2, 30), #(buy, Buy, 3, 4)]
  account_store_support.stop(cast.store)
}

/// What the inbox lists of a commodity letter.
fn entry(
  cast: Cast,
  who: Who,
  kind: order_book.LetterKind,
) -> mail_entry.MailEntry {
  let assert Ok(stored) =
    list.find(mails(cast, who), fn(sent) { sent.kind == Exchange(kind) })
    as "the letter is listed"
  mail.entry_of(tables: character_tables.shared(), stored:, own_realm: 1)
}

pub fn a_letter_is_sent_as_the_client_composes_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  // A trade of 4 at 10 makes a bought letter and a sold one.
  let traded = waits(cast, selling(cast, mine(cast), 0, 4, 10))
  let assert store.Posted(..) = ask(cast, buying(cast, theirs(cast), 4, 10))
  // A sell and a buy cancelled.
  let sell_cancelled = waits(cast, selling(cast, mine(cast), 1, 2, 30))
  let assert store.Cancelled(..) =
    ask(cast, cancel(mine(cast), sell_cancelled, item, Sell))
  let buy_cancelled = waits(cast, buying(cast, theirs(cast), 3, 4))
  let assert store.Cancelled(..) =
    ask(cast, cancel(theirs(cast), buy_cancelled, item, Buy))
  // A sell and a buy run out.
  let sell_expired = waits(cast, selling(cast, mine(cast), 2, 5, 30))
  let buy_expired = waits(cast, buying(cast, theirs(cast), 6, 7))
  run_out(cast, sell_expired)
  run_out(cast, buy_expired)
  let assert store.OrdersSettled(..) = ask(cast, settle(mine(cast)))
  let assert store.OrdersSettled(..) = ask(cast, settle(theirs(cast)))
  list.each(
    [
      #(theirs(cast), Bought, 1, 396_520, 396_521, body(0, 4, 10, 10), 0, 1),
      #(
        theirs(cast),
        BuyCancelled,
        2,
        396_524,
        396_525,
        body(buy_cancelled, 3, 4, 4),
        12,
        0,
      ),
      #(
        theirs(cast),
        BuyExpired,
        3,
        396_526,
        396_527,
        body(buy_expired, 6, 7, 7),
        42,
        0,
      ),
      #(mine(cast), Sold, 27, 543_644, 543_646, body(traded, 4, 10, 4), 36, 0),
      #(
        mine(cast),
        SellCancelled,
        28,
        543_649,
        543_650,
        body(sell_cancelled, 2, 30, 30),
        0,
        1,
      ),
      #(
        mine(cast),
        SellExpired,
        29,
        543_655,
        543_656,
        body(sell_expired, 5, 30, 30),
        0,
        1,
      ),
    ],
    fn(row) {
      let #(who, kind, number, subject_id, body_id, text, gift, attached) = row
      let sent = entry(cast, who, kind)
      assert sent.sender_type == 4
      assert sent.text_value == number
      assert sent.subject == "" && sent.body == text
      assert sent.subject_text_id == subject_id
      assert sent.body_text_id == body_id
      assert sent.creature_id == 25_209
      assert sent.gift_amount == gift && sent.cash_on_delivery_amount == 0
      // Not returnable (0x8) and no expiry (0x20).
      assert sent.flags == 0x28
      assert sent.sender_realm_id == 0 && sent.sender_character_id == 0
      assert list.length(sent.attachments) == attached
    },
  )
  account_store_support.stop(cast.store)
}

pub fn a_letter_passes_a_full_inbox_and_cannot_be_returned_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let _order = waits(cast, selling(cast, mine(cast), 0, 5, 10))
  chat_store_support.run(
    store: cast.store,
    sql: "insert into \"character\".character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at, expires_at) select "
      <> int.to_string(cast.mine)
      <> ", "
      <> int.to_string(cast.theirs)
      <> ", 'x', 'y', now(), now(), now() + interval '30 days' from generate_series(1, 200)",
  )
  let assert store.Posted(fills: [_], ..) =
    ask(cast, buying(cast, theirs(cast), 5, 10))
  let assert Ok(letter) =
    list.find(mails(cast, mine(cast)), fn(sent) { sent.kind == Exchange(Sold) })
    as "the letter is stored and listed past the cap"
  assert !letter.returnable
    && letter.sender_id == None
    && letter.expires_in_ms == None
  assert db.ask(
      store: cast.store,
      request: store.ReturnMail(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: cast.epoch,
        mail_id: letter.mail_id,
      ),
    )
    == store.MailNotHeld
  account_store_support.stop(cast.store)
}

/// The commodity's lock, held by a transaction of the test's own, so what is asked next for the
/// item waits for it.
fn holding_commodity(cast: Cast) -> table_lock_support.Lock {
  db.holding_rows(
    store: cast.store,
    query: "select count(*) from (select pg_advisory_xact_lock(117, $1::int)) as taken",
    id: item,
  )
}

fn holding_character(cast: Cast, who: Who) -> table_lock_support.Lock {
  db.holding_rows(
    store: cast.store,
    query: "select 1 from character where character_id = $1 for update",
    id: who.number,
  )
}

/// Asks the request and waits until `waiting` statements of the store wait.
fn waiting(
  cast: Cast,
  request: store.Request,
  waiting waiting: Int,
) -> process.Subject(store.Answer) {
  let replies = process.new_subject()
  db.asked(store: cast.store, request:, replies:)
  db.waiting_for(store: cast.store, count: waiting, what: "the ask to wait")
  replies
}

/// Both asked while the commodity is held, so each has read nothing when the other waits too.
fn at_once(
  cast: Cast,
  first: store.MarketRequest,
  second: store.MarketRequest,
) -> #(store.MarketAnswer, store.MarketAnswer) {
  let gate = holding_commodity(cast)
  let one = waiting(cast, store.Market(first), waiting: 1)
  let two = waiting(cast, store.Market(second), waiting: 2)
  table_lock_support.release_lock(gate)
  let assert store.ForMarket(one) = account_race_support.answered(one)
  let assert store.ForMarket(two) = account_race_support.answered(two)
  #(one, two)
}

pub fn two_crossing_posts_at_once_trade_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let sell = selling(cast, mine(cast), 0, 5, 10)
  let buy = buying(cast, theirs(cast), 5, 10)
  let #(one, two) = at_once(cast, sell, buy)
  let fills = fn(answer) {
    let assert store.Posted(fills:, ..) = answer
    list.length(fills)
  }
  assert fills(one) + fills(two) == 1
    as "the later of the two finds the earlier"
  assert orders(cast) == []
  let assert [#(Exchange(Sold), _, 44, [])] = letters(cast, mine(cast))
  let assert [#(Exchange(Bought), _, 0, [5])] = letters(cast, theirs(cast))
  assert credits(cast, theirs(cast)) == 5000 - 50 - tax
  account_store_support.stop(cast.store)
}

/// The Buy Now of 10 at 10 by `theirs`.
fn buy_now(cast: Cast) -> store.MarketRequest {
  post(
    cast:,
    who: theirs(cast),
    side: Buy,
    count: 10,
    price: 10,
    at_once: True,
    taken: [],
  )
}

pub fn a_cancel_and_a_fill_at_once_leave_one_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let oid = waits(cast, selling(cast, mine(cast), 0, 10, 10))
  let #(cancelled, filled) =
    at_once(cast, cancel(mine(cast), oid, item, Sell), buy_now(cast))
  let items_of = fn(who) {
    list.flat_map(letters(cast, who), fn(letter) { letter.3 }) |> int.sum
  }
  case cancelled, filled {
    store.Cancelled(..), store.PostRefused(refusal: order_book.NothingOnOffer)
    -> {
      assert items_of(mine(cast)) == 10 && items_of(theirs(cast)) == 0
      assert credits(cast, theirs(cast)) == 5000
    }
    store.NoSuchOrder(..), store.Posted(..) -> {
      assert items_of(mine(cast)) == 0 && items_of(theirs(cast)) == 10
      assert credits(cast, theirs(cast)) == 4900
    }
    _, _ -> panic as "one of the two took the order"
  }
  assert orders(cast) == []
  account_store_support.stop(cast.store)
  // An expiry and a fill.
  let cast = db.cast_with(pool_size: 4)
  let oid = waits(cast, selling(cast, mine(cast), 0, 10, 10))
  run_out(cast, oid)
  let #(settled, filled) = at_once(cast, settle(mine(cast)), buy_now(cast))
  let assert store.OrdersSettled(expired: [_], ..) = settled
  assert filled == store.PostRefused(refusal: order_book.NothingOnOffer)
  assert letters(cast, mine(cast))
    == [#(Exchange(SellExpired), body(oid, 10, 10, 10), 0, [10])]
  assert letters(cast, theirs(cast)) == []
  account_store_support.stop(cast.store)
}

pub fn a_delete_and_a_fill_at_once_do_not_deadlock_test() -> Nil {
  use <- owned_test.run(60_000)
  // Another player's fill meets the deletion of the order's owner: whichever runs first, both
  // are answered.
  let cast = db.cast_with(pool_size: 4)
  let _order = waits(cast, selling(cast, mine(cast), 0, 10, 10))
  let fill = buy_now(cast)
  let gate = holding_character(cast, mine(cast))
  let deleted =
    waiting(
      cast,
      db.deletion(account: cast.account, character_id: cast.mine),
      waiting: 1,
    )
  let filled = waiting(cast, store.Market(fill), waiting: 2)
  table_lock_support.release_lock(gate)
  assert account_race_support.answered(deleted) == db.deleted()
  case account_race_support.answered(filled) {
    store.ForMarket(store.Posted(..)) -> {
      assert list.flat_map(letters(cast, theirs(cast)), fn(letter) { letter.3 })
        == [10]
    }
    store.ForMarket(store.PostRefused(refusal: order_book.NothingOnOffer)) -> {
      assert letters(cast, theirs(cast)) == []
      assert credits(cast, theirs(cast)) == 5000
    }
    _ -> panic as "the fill traded or found nothing"
  }
  assert orders(cast) == []
  account_store_support.stop(cast.store)
  // The deleted character's own post, the deletion first: the post finds no character.
  let cast = db.cast_with(pool_size: 4)
  let own = selling(cast, mine(cast), 0, 5, 10)
  let gate = holding_character(cast, mine(cast))
  let deleted =
    waiting(
      cast,
      db.deletion(account: cast.account, character_id: cast.mine),
      waiting: 1,
    )
  let posted = waiting(cast, store.Market(own), waiting: 2)
  table_lock_support.release_lock(gate)
  assert account_race_support.answered(deleted) == db.deleted()
  assert account_race_support.answered(posted)
    == store.ForMarket(store.MarketNotHeld)
  assert orders(cast) == []
  account_store_support.stop(cast.store)
  // The post first: its order goes with the character.
  let cast = db.cast_with(pool_size: 4)
  let own = selling(cast, mine(cast), 0, 5, 10)
  let gate = holding_character(cast, mine(cast))
  let posted = waiting(cast, store.Market(own), waiting: 1)
  let deleted =
    waiting(
      cast,
      db.deletion(account: cast.account, character_id: cast.mine),
      waiting: 2,
    )
  table_lock_support.release_lock(gate)
  let assert store.ForMarket(store.Posted(..)) =
    account_race_support.answered(posted)
  assert account_race_support.answered(deleted) == db.deleted()
  assert orders(cast) == []
  account_store_support.stop(cast.store)
  two_owners_deleted()
}

/// A request whose end is seen even when its worker gives no answer, with a deadline that
/// cannot run out while the test holds it.
fn started(cast: Cast, request: store.Request) -> chat_store_support.Started {
  chat_store_support.start_within(
    store: cast.store,
    request:,
    within_ms: 600_000,
  )
}

/// Waits until a statement waits for a backend that waits too.
fn waiting_behind_a_waiter(cast: Cast) -> Nil {
  event_wait.until("the post to wait for a deletion that waits", fn() {
    let assert Ok(returned) =
      pog.query(
        "select count(*)::int from pg_stat_activity as waiter join pg_stat_activity as blocker on blocker.pid = any(pg_blocking_pids(waiter.pid)) where blocker.wait_event_type = 'Lock' and waiter.datname = current_database()",
      )
      |> pog.returning(decode.at([0], decode.int))
      |> pog.execute(cast.store.pool)
      as "the waits were read"
    returned.rows != [0]
  })
}

/// Two owners are deleted while a post is under way: the first's deletion commits while the post
/// waits for it, so the book read again holds the second's order, whose owner's deletion has
/// taken its row and not yet its order.
fn two_owners_deleted() -> Nil {
  let cast = db.cast_with(pool_size: 8)
  let other = third(cast)
  let _order = waits(cast, selling(cast, mine(cast), 0, 1, 10))
  let _order = waits(cast, selling(cast, other, 0, 1, 11))
  // A held mail to the second owner stops its deletion between the two.
  let mail =
    db.insert(
      store: cast.store,
      recipient: other.number,
      sender: cast.theirs,
      subject: "Hello",
      body: "Body",
      due_in_seconds: 0,
    )
  let held_mail =
    db.holding_rows(
      store: cast.store,
      query: "select 1 from \"character\".character_mail where mail_id = $1 for update",
      id: mail,
    )
  let post = buying(cast, theirs(cast), 1, 20)
  let second =
    started(
      cast,
      db.deletion(account: cast.account, character_id: other.number),
    )
  db.waiting_for(store: cast.store, count: 1, what: "the second deletion")
  let gate = holding_character(cast, mine(cast))
  let first =
    started(cast, db.deletion(account: cast.account, character_id: cast.mine))
  db.waiting_for(store: cast.store, count: 2, what: "the first deletion")
  let posted = started(cast, store.Market(post))
  db.waiting_for(store: cast.store, count: 3, what: "the post")
  table_lock_support.release_lock(gate)
  assert chat_store_support.outcome(first)
    == chat_store_support.Answered(db.deleted())
  waiting_behind_a_waiter(cast)
  table_lock_support.release_lock(held_mail)
  assert chat_store_support.outcome(second)
    == chat_store_support.Answered(db.deleted())
    as "the second deletion is answered"
  let assert chat_store_support.Answered(store.ForMarket(store.Posted(
    credits: 4480,
    order: Some(_),
    fills: [],
    ..,
  ))) = chat_store_support.outcome(posted)
    as "the post is answered, and waits, as both owners' orders went"
  assert list.map(orders(cast), fn(row) { #(row.1, row.2, row.3, row.4) })
    == [#(cast.theirs, True, 1, 20)]
  assert credits(cast, theirs(cast)) == 4480
  assert letters(cast, theirs(cast)) == []
  account_store_support.stop(cast.store)
}

pub fn a_post_that_fails_midway_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 5, 10))
  // The seller's letter, which comes after the buyer's, is refused.
  chat_store_support.run(
    store: cast.store,
    sql: "alter table \"character\".character_mail add constraint test_refuses_sales check (kind <> 5)",
  )
  assert ask(cast, buying(cast, theirs(cast), 5, 10))
    == store.MarketRefused(constraint: "test_refuses_sales")
  assert orders(cast) == [#(oid, cast.mine, False, 5, 10)]
  assert credits(cast, theirs(cast)) == 5000
  assert db.rows(store: cast.store) == []
  assert db.mailed_items(store: cast.store) == []
  account_store_support.stop(cast.store)
}

/// What only the locked book and purse decide.
pub fn a_post_is_refused_with_the_clients_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let now = fn(side, count, price) {
    post(
      cast:,
      who: theirs(cast),
      side:,
      count:,
      price:,
      at_once: True,
      taken: [],
    )
  }
  assert ask(cast, now(Buy, 1, 10))
    == store.PostRefused(refusal: order_book.NothingOnOffer)
    as "nothing on offer"
  let oid = waits(cast, selling(cast, mine(cast), 0, 1, 10))
  assert ask(cast, now(Buy, 2, 10))
    == store.PostRefused(refusal: order_book.PartOnly)
    as "only part on offer"
  assert ask(cast, buying(cast, theirs(cast), 100, 50))
    == store.PostRefused(refusal: order_book.NotEnoughCredits)
    as "the purse holds less than the order and its tax"
  // The limit is of the orders that wait on one side.
  let second = selling(cast, mine(cast), 1, 1, 20)
  let assert store.PostOrder(..) = second
  assert ask(
      cast,
      store.PostOrder(
        ..second,
        order: store.NewOrder(..second.order, order_limit: 1),
      ),
    )
    == store.PostRefused(refusal: order_book.OrderLimitReached)
  assert orders(cast) == [#(oid, cast.mine, False, 1, 10)]
  assert holds(cast, mine(cast)) == [1] && credits(cast, theirs(cast)) == 5000
  assert db.rows(store: cast.store) == []
  account_store_support.stop(cast.store)
}

/// A settlement whose answer is lost after it committed finds nothing to do the second time.
pub fn a_settlement_without_an_answer_lets_the_player_play_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let oid = waits(cast, selling(cast, mine(cast), 0, 5, 10))
  run_out(cast, oid)
  db.asked(
    store: cast.store,
    request: store.Market(settle(mine(cast))),
    replies: process.new_subject(),
  )
  event_wait.until("the order ran out", fn() { orders(cast) == [] })
  assert ask(cast, settle(mine(cast)))
    == store.OrdersSettled(expired: [], orders: [], next_expiry_in_ms: None)
  assert list.length(letters(cast, mine(cast))) == 1
  account_store_support.stop(cast.store)
}

pub fn a_post_of_goods_no_longer_held_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let sell = selling(cast, mine(cast), 0, 5, 10)
  let assert store.PostOrder(order: store.NewOrder(taken: [held], ..), ..) =
    sell
  let assert store.PostOrder(..) as buy = buying(cast, mine(cast), 5, 10)
  let stale = store.PostOrder(..sell, session_epoch: cast.epoch)
  let _superseded = login(cast, cast.mine)
  let fresh = login(cast, cast.mine)
  list.each(
    [
      #(
        "the purse",
        store.PostOrder(
          ..buy,
          order: store.NewOrder(..buy.order, credits_held: 4999),
          session_epoch: fresh,
        ),
      ),
      #(
        "a stack",
        store.PostOrder(
          ..sell,
          session_epoch: fresh,
          order: store.NewOrder(..sell.order, taken: [
            store.SoldStack(..held, held_count: 6),
          ]),
        ),
      ),
      #(
        "the satchel",
        store.PostOrder(
          ..sell,
          session_epoch: fresh,
          order: store.NewOrder(..sell.order, taken: [], satchel: [
            store.MaterialChange(material_id: 1, held: 9, after: 4),
          ]),
        ),
      ),
      #("a stale login", stale),
    ],
    fn(row) {
      let #(what, request) = row
      assert ask(cast, request) == store.MarketNotHeld as what
      assert orders(cast) == [] as what
      assert holds(cast, mine(cast)) == [5] as what
      assert credits(cast, mine(cast)) == 5000 as what
      assert db.rows(store: cast.store) == [] as what
    },
  )
  account_store_support.stop(cast.store)
}

pub fn a_post_committed_but_unanswered_counts_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let _order = waits(cast, selling(cast, mine(cast), 0, 3, 10))
  let request = buying(cast, theirs(cast), 5, 10)
  // The answer is never read.
  db.asked(
    store: cast.store,
    request: store.Market(request),
    replies: process.new_subject(),
  )
  event_wait.until("the order waits", fn() {
    list.any(orders(cast), fn(row) { row.1 == cast.theirs })
  })
  // The same request again finds the purse moved.
  assert ask(cast, request) == store.MarketNotHeld
  let later = Who(..theirs(cast), epoch: login(cast, cast.theirs))
  let assert store.OrdersSettled(expired: [], orders: [left], ..) =
    ask(cast, settle(later))
  assert left.count_left == 2
  assert credits(cast, later) == 5000 - 50 - tax
  assert list.length(letters(cast, later)) == 1
  assert list.length(letters(cast, mine(cast))) == 1
  account_store_support.stop(cast.store)
}

pub fn a_payment_mail_passes_the_new_mail_checks_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "commodity_orders",
    )
  let psql = fn(statement) {
    database_support.psql(with: shared.settings, database:, arguments: [
      "-v",
      "ON_ERROR_STOP=1",
      "-c",
      statement,
    ])
  }
  // A payment as migration 0111 holds it.
  let payment =
    "insert into character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at, kind, gift_credits, returnable) select character_id, character_id, '', '', now(), now(), 1, 500, false from character"
  let assert Ok(_) =
    psql(
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef'); insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, 'Zed Qu', 0, 1, 1, 166, 1, 0, 51, 2545, 0, 0, 0, 1 from account; "
      <> payment,
    )
    as "a payment was saved"
  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [])
    as "the rest of the files applied"
  let assert Ok(_) = psql(payment) as "a payment made after"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*)::text from \"character\".character_mail where kind = 1",
    )
    == "2"
  // A letter has no sender and cannot be returned.
  let letter = fn(sender, returnable) {
    psql(
      "insert into character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at, kind, returnable) select character_id, "
      <> sender
      <> ", '', '1:2:3:4:5', now(), now(), 5, "
      <> returnable
      <> " from character",
    )
  }
  let assert Ok(_) = letter("null", "false")
  let assert Error(_) = letter("character_id", "false")
  let assert Error(_) = letter("null", "true")
  Nil
}
