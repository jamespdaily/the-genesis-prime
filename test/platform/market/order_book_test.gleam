//// The commodity order book's rules (`genesis_prime/platform/market/order_book`). Expected
//// values come from these places.
//// - The design's decisions: the oldest order at the best price wins; a trade is at the waiting
////   order's price; an at-once order fills whole or not at all, and its price bounds its total,
////   count x price; a letter holds one price and at most 10 stacks; the seller's fee is the
////   whole part of the fee percent of each letter's own count x price.
//// - `0x1406b1300`: the client composes a letter from `order id:item id:count:price:fifth`,
////   and works out count x price itself, so one letter holds one price.
//// - The window's offer (the stock commodity window): the average of the best 1 unit for 1,
////   of the best 10 for 2 to 10, of the best 50 for more.
//// The fee percent 12 is GameFormula 1075 `dataint01`, handed to the rule as a limit.

import genesis_prime/platform/market/order_book.{
  type Letter, type Order, Bought, Buy, BuyCancelled, BuyExpired, Fill, Letter,
  Limits, Match, NothingOnOffer, Order, PartOnly, Sell, SellCancelled,
  SellExpired, Sold, Taker,
}
import gleam/int
import gleam/list
import gleam/order
import qcheck
import tools/owned_test

/// An order with a long time left.
fn waiting(id id: Int, owner owner: Int, count count: Int, price price: Int) {
  Order(order_id: id, owner:, count:, price:, expires_in_ms: 1000)
}

fn buying(count count: Int, price price: Int) {
  Taker(owner: 1, side: Buy, item2_id: 3908, count:, price:, at_once: False)
}

fn selling(count count: Int, price price: Int) {
  Taker(owner: 1, side: Sell, item2_id: 3908, count:, price:, at_once: False)
}

fn limits(stack_size stack_size: Int, cap cap: Int) {
  Limits(stack_size:, charges: 0, fee_percent: 12, credits_cap: cap)
}

/// The order id and the count of each fill.
fn traded(match: order_book.Match) -> List(#(Int, Int)) {
  list.map(match.fills, fn(fill) { #(fill.order.order_id, fill.count) })
}

pub fn matching_takes_the_best_price_then_the_oldest_test() -> Nil {
  use <- owned_test.run(10_000)
  let sells = [
    waiting(id: 3, owner: 2, count: 5, price: 12),
    waiting(id: 2, owner: 3, count: 2, price: 10),
    waiting(id: 1, owner: 4, count: 2, price: 10),
    Order(order_id: 4, owner: 5, count: 5, price: 9, expires_in_ms: 0),
  ]
  let buys = [
    waiting(id: 6, owner: 2, count: 3, price: 8),
    waiting(id: 5, owner: 3, count: 1, price: 10),
    waiting(id: 4, owner: 4, count: 1, price: 10),
    Order(order_id: 7, owner: 5, count: 5, price: 99, expires_in_ms: -1),
  ]
  list.each(
    [
      #(
        "a buy: cheapest, then oldest",
        sells,
        buying(7, 12),
        [#(1, 2), #(2, 2), #(3, 3)],
        0,
      ),
      #(
        "a sell: dearest, then oldest",
        buys,
        selling(4, 8),
        [#(4, 1), #(5, 1), #(6, 2)],
        0,
      ),
      #("a buy under every price", sells, buying(7, 9), [], 7),
      #("a sell over every price", buys, selling(7, 11), [], 7),
      #(
        "a buy that fills in part",
        sells,
        buying(20, 10),
        [#(1, 2), #(2, 2)],
        16,
      ),
      #(
        "a sell that fills in part",
        buys,
        selling(9, 10),
        [#(4, 1), #(5, 1)],
        7,
      ),
    ],
    fn(row) {
      let #(what, book, taker, fills, rest) = row
      let assert Ok(match) = order_book.match(book:, taker:)
        as { what <> ": a waiting order is never refused" }
      assert #(traded(match), match.rest) == #(fills, rest) as what
    },
  )
}

pub fn a_fill_trades_at_the_waiting_orders_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // A buyer at 15 takes 3 of 5 from a seller at 10.
  let sell = waiting(id: 9, owner: 2, count: 3, price: 10)
  let buyer = buying(5, 15)
  let assert Ok(match) = order_book.match(book: [sell], taker: buyer)
  assert match == Match(fills: [Fill(order: sell, count: 3)], rest: 2)
  assert order_book.buy_cost(taker: buyer, match:) == 3 * 10 + 2 * 15
    as "the units that traded cost the seller's price, the rest the buyer's own"
  assert order_book.fill_letters(
      taker: buyer,
      taker_order_id: 50,
      fills: match.fills,
      limits: limits(250, 1_000_000),
    )
    == [
      Letter(
        recipient: 1,
        kind: Bought,
        order_id: 50,
        item2_id: 3908,
        count: 3,
        price: 10,
        fifth: 15,
        credits: 0,
        stacks: [3],
      ),
      Letter(
        recipient: 2,
        kind: Sold,
        order_id: 9,
        item2_id: 3908,
        count: 3,
        price: 10,
        fifth: 3,
        credits: 27,
        stacks: [],
      ),
    ]
  // A seller at 8 sells into a buy waiting at 10.
  let buy = waiting(id: 7, owner: 3, count: 4, price: 10)
  let seller = selling(4, 8)
  let assert Ok(match) = order_book.match(book: [buy], taker: seller)
  assert order_book.buy_cost(taker: seller, match:) == 0
  assert order_book.fill_letters(
      taker: seller,
      taker_order_id: 0,
      fills: match.fills,
      limits: limits(250, 1_000_000),
    )
    == [
      Letter(
        recipient: 1,
        kind: Sold,
        order_id: 0,
        item2_id: 3908,
        count: 4,
        price: 10,
        fifth: 4,
        credits: 36,
        stacks: [],
      ),
      Letter(
        recipient: 3,
        kind: Bought,
        order_id: 7,
        item2_id: 3908,
        count: 4,
        price: 10,
        fifth: 10,
        credits: 0,
        stacks: [4],
      ),
    ]
}

/// The fills of `taker` against the waiting orders, as their letters.
fn letters_of(
  book book: List(Order),
  taker taker: order_book.Taker,
  limits limits: order_book.Limits,
) -> List(Letter) {
  let assert Ok(match) = order_book.match(book:, taker:)
  order_book.fill_letters(
    taker:,
    taker_order_id: 0,
    fills: match.fills,
    limits:,
  )
}

/// Whom each letter is for, its kind, count, price, fee or limit, credits and stacks.
fn summary(letters: List(Letter)) {
  list.map(letters, fn(letter) {
    #(
      letter.recipient,
      letter.kind,
      letter.count,
      letter.price,
      letter.fifth,
      letter.credits,
      letter.stacks,
    )
  })
}

pub fn letters_hold_one_price_and_at_most_ten_stacks_test() -> Nil {
  use <- owned_test.run(10_000)
  // Two prices make two letters to the buyer, and one to each seller for each price.
  let sells = [
    waiting(id: 11, owner: 2, count: 3, price: 10),
    waiting(id: 12, owner: 3, count: 4, price: 10),
    waiting(id: 13, owner: 3, count: 1, price: 10),
    waiting(id: 14, owner: 2, count: 5, price: 15),
  ]
  let letters =
    letters_of(
      book: sells,
      taker: buying(13, 20),
      limits: limits(100, 1_000_000),
    )
  assert summary(letters)
    == [
      #(1, Bought, 8, 10, 20, 0, [8]),
      #(1, Bought, 5, 15, 20, 0, [5]),
      #(2, Sold, 3, 10, 3, 27, []),
      #(3, Sold, 5, 10, 6, 44, []),
      #(2, Sold, 5, 15, 9, 66, []),
    ]
  assert list.map(letters, fn(letter) { letter.order_id }) == [0, 0, 11, 12, 14]
    as "a letter of two orders names the first"
  // 200 of an item that does not stack: 20 letters of 10 stacks of 1, and one of the money.
  let letters =
    letters_of(
      book: [waiting(id: 1, owner: 2, count: 200, price: 10)],
      taker: buying(200, 10),
      limits: limits(1, 1_000_000),
    )
  let #(goods, money) =
    list.partition(letters, fn(letter) { letter.kind == Bought })
  assert summary(goods)
    == list.repeat(#(1, Bought, 10, 10, 10, 0, list.repeat(1, 10)), 20)
  assert summary(money) == [#(2, Sold, 200, 10, 240, 1760, [])]
  // A stack holds 100: 200 are two stacks of one letter.
  let assert [goods, ..] =
    letters_of(
      book: [waiting(id: 1, owner: 2, count: 200, price: 1)],
      taker: buying(200, 1),
      limits: limits(100, 1_000_000),
    )
  assert goods.stacks == [100, 100]
  // The purse's cap: 10 units at 10 are 88 net, which a cap of 88 holds in one letter.
  let one = [waiting(id: 1, owner: 2, count: 10, price: 10)]
  let money = fn(letters: List(Letter)) {
    summary(list.filter(letters, fn(letter) { letter.kind == Sold }))
  }
  assert money(letters_of(
      book: one,
      taker: buying(10, 10),
      limits: limits(100, 88),
    ))
    == [#(2, Sold, 10, 10, 12, 88, [])]
  assert money(letters_of(
      book: one,
      taker: buying(10, 10),
      limits: limits(100, 87),
    ))
    == [#(2, Sold, 9, 10, 10, 80, []), #(2, Sold, 1, 10, 1, 9, [])]
    as "each letter's fee is of its own count x price, whole part"
  // Over several buyers: a seller's money is split the same way, over all of one price.
  let buys = [
    waiting(id: 1, owner: 2, count: 5, price: 10),
    waiting(id: 2, owner: 3, count: 5, price: 10),
  ]
  assert money(letters_of(
      book: buys,
      taker: selling(10, 10),
      limits: limits(100, 40),
    ))
    == [
      #(1, Sold, 4, 10, 4, 36, []),
      #(1, Sold, 4, 10, 4, 36, []),
      #(1, Sold, 2, 10, 2, 18, []),
    ]
  // What a cancel or an expiry gives back.
  let order = waiting(id: 5, owner: 4, count: 25, price: 7)
  assert summary(order_book.return_letters(
      kind: SellCancelled,
      order:,
      item2_id: 23_309,
      stack_size: 1,
    ))
    == [
      #(4, SellCancelled, 10, 7, 7, 0, list.repeat(1, 10)),
      #(4, SellCancelled, 10, 7, 7, 0, list.repeat(1, 10)),
      #(4, SellCancelled, 5, 7, 7, 0, list.repeat(1, 5)),
    ]
  assert summary(order_book.return_letters(
      kind: SellExpired,
      order:,
      item2_id: 3908,
      stack_size: 250,
    ))
    == [#(4, SellExpired, 25, 7, 7, 0, [25])]
  list.each([BuyCancelled, BuyExpired], fn(kind) {
    assert order_book.return_letters(
        kind:,
        order:,
        item2_id: 3908,
        stack_size: 250,
      )
      == [
        Letter(
          recipient: 4,
          kind:,
          order_id: 5,
          item2_id: 3908,
          count: 25,
          price: 7,
          fifth: 7,
          credits: 175,
          stacks: [],
        ),
      ]
  })
  assert order_book.body(
      Letter(
        recipient: 4,
        kind: Sold,
        order_id: 5,
        item2_id: 3908,
        count: 25,
        price: 7,
        fifth: 21,
        credits: 154,
        stacks: [],
      ),
    )
    == "5:3908:25:7:21"
}

/// The unit prices of the orders, best first for a taker of `side`, one entry for each unit.
fn units(orders: List(Order), best: fn(Int, Int) -> order.Order) -> List(Int) {
  orders
  |> list.flat_map(fn(row) { list.repeat(row.price, row.count) })
  |> list.sort(best)
}

/// The window's offer for `amount`, worked out here: the average of the best 1, 10 or 50 units,
/// rounded up for the sell orders a buyer takes and down for the buy orders a seller takes.
fn window_price(
  orders: List(Order),
  side: order_book.Side,
  amount: Int,
) -> Int {
  let best = case side {
    Sell -> int.compare
    Buy -> fn(a, b) { int.compare(b, a) }
  }
  let depth = case amount {
    1 -> 1
    _ if amount <= 10 -> 10
    _ -> 50
  }
  let taken = list.take(units(orders, best), depth)
  let sum = int.sum(taken)
  let count = list.length(taken)
  case side {
    Sell -> { sum + count - 1 } / count
    Buy -> sum / count
  }
}

fn a_book() -> qcheck.Generator(List(Order)) {
  qcheck.generic_list(
    qcheck.map2(
      qcheck.bounded_int(from: 1, to: 20),
      qcheck.bounded_int(from: 1, to: 60),
      fn(count, price) { waiting(id: 0, owner: 2, count:, price:) },
    ),
    qcheck.bounded_int(from: 1, to: 6),
  )
  |> qcheck.map(
    list.index_map(_, fn(row, index) { Order(..row, order_id: index + 1) }),
  )
}

pub fn an_at_once_order_at_the_windows_price_fills_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.given(
    qcheck.tuple3(a_book(), qcheck.bounded_int(from: 1, to: 50), qcheck.bool()),
    fn(drawn) {
      let #(book, asked, buys) = drawn
      let on_offer = int.sum(list.map(book, fn(row) { row.count }))
      let amount = int.min(asked, on_offer)
      let #(side, other) = case buys {
        True -> #(Buy, Sell)
        False -> #(Sell, Buy)
      }
      let price = window_price(book, other, amount)
      assert order_book.averages(orders: book, side: other)
        == #(
          window_price(book, other, 1),
          window_price(book, other, 10),
          window_price(book, other, 50),
        )
        as "the averages the server sends are the window's"
      let taker =
        Taker(
          owner: 1,
          side:,
          item2_id: 3908,
          count: amount,
          price:,
          at_once: True,
        )
      let assert Ok(match) = order_book.match(book:, taker:)
        as "the window's own offer fills"
      assert match.rest == 0
      assert int.sum(list.map(match.fills, fn(fill) { fill.count })) == amount
    },
  )
  // The total goes over the price: 1 unit at 10 and 1 at 30, 2 asked for 19 each.
  let sells = [
    waiting(id: 1, owner: 2, count: 1, price: 10),
    waiting(id: 2, owner: 2, count: 1, price: 30),
  ]
  let at_once = fn(side, count, price) {
    Taker(owner: 1, side:, item2_id: 3908, count:, price:, at_once: True)
  }
  assert order_book.match(book: sells, taker: at_once(Buy, 2, 19))
    == Error(PartOnly)
  // Each unit may cost more than the price while the total does not.
  let assert Ok(match) =
    order_book.match(book: sells, taker: at_once(Buy, 2, 20))
  assert traded(match) == [#(1, 1), #(2, 1)]
  assert order_book.match(book: sells, taker: at_once(Sell, 2, 21))
    == Error(PartOnly)
    as "a seller never gets less than count x price"
  assert order_book.match(book: sells, taker: at_once(Buy, 3, 100))
    == Error(PartOnly)
    as "only part is on offer"
  assert order_book.match(book: [], taker: at_once(Buy, 1, 100))
    == Error(NothingOnOffer)
}

/// The fills' total, count x price.
fn worth(fills: List(order_book.Fill)) -> Int {
  int.sum(list.map(fills, fn(fill) { fill.count * fill.order.price }))
}

pub fn items_and_credits_are_conserved_by_any_match_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.given(
    qcheck.tuple6(
      a_book(),
      qcheck.bounded_int(from: 1, to: 200),
      qcheck.bounded_int(from: 1, to: 60),
      qcheck.tuple2(qcheck.bool(), qcheck.bool()),
      qcheck.bounded_int(from: 1, to: 25),
      qcheck.bounded_int(from: 60, to: 900),
    ),
    fn(drawn) {
      let #(book, count, price, #(buys, at_once), stack_size, cap) = drawn
      let side = case buys {
        True -> Buy
        False -> Sell
      }
      let taker =
        Taker(owner: 1, side:, item2_id: 3908, count:, price:, at_once:)
      case order_book.match(book:, taker:) {
        Error(order_book.NotEnoughCredits)
        | Error(order_book.OrderLimitReached) ->
          panic as "matching reads no purse and no limit"
        Error(order_book.NothingOnOffer) | Error(order_book.PartOnly) -> {
          assert at_once as "only an at-once order is refused"
        }
        Ok(match) -> {
          let filled = int.sum(list.map(match.fills, fn(fill) { fill.count }))
          assert filled + match.rest == count
          assert list.all(match.fills, fn(fill) {
            fill.count >= 1 && fill.count <= fill.order.count
          })
          let letters =
            order_book.fill_letters(
              taker:,
              taker_order_id: 0,
              fills: match.fills,
              limits: limits(stack_size, cap),
            )
          let #(money, goods) =
            list.partition(letters, fn(letter) { letter.kind == Sold })
          assert int.sum(list.flat_map(goods, fn(letter) { letter.stacks }))
            == filled
            as "every item traded is in one letter"
          assert list.all(goods, fn(letter) {
            list.length(letter.stacks) <= 10
            && list.all(letter.stacks, fn(stack) {
              stack >= 1 && stack <= stack_size
            })
            && int.sum(letter.stacks) == letter.count
          })
          assert int.sum(
              list.map(money, fn(letter) { letter.credits + letter.fifth }),
            )
            == worth(match.fills)
            as "what the buyers pay is the sellers' credits and the fee"
          assert list.all(money, fn(letter) {
            letter.credits <= cap
            && letter.fifth == letter.count * letter.price * 12 / 100
          })
          assert int.sum(list.map(money, fn(letter) { letter.count })) == filled
          let paid = order_book.buy_cost(taker:, match:)
          let rests = case side, at_once {
            Buy, False -> match.rest * price
            _, _ -> 0
          }
          let spent = case side {
            Buy -> worth(match.fills) + rests
            Sell -> 0
          }
          assert paid == spent
        }
      }
    },
  )
}
