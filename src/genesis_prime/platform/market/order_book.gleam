//// The commodity order book's rules: which waiting orders a new order trades with, at what
//// price, whether the post stands, the letters that carry the goods and the money, and the
//// average prices the window shows. A pure rule: the store reads the rows under the commodity's
//// lock, calls it and writes what it gives (genesis_prime/platform/store/market_requests). It
//// sits in `platform` because the store may not import `shared`.
////
//// ```
//// waiting orders of the other side, a new order ─▶ match ─▶ fills at the waiting prices + rest
////                    the purse and the order limit ─▶ trade ─▶ what the post does, or why not
//// fills ─▶ fill_letters ─▶ one letter for each owner and price
//// one order cancelled or run out ─▶ return_letters
//// ```
////
//// - **The order of a match:** the best price first, and among equal prices the oldest order,
////   which holds the lowest id. A trade is at the waiting order's price.
//// - **At once** (Buy Now, Sell Now) an order fills whole or not at all, and its price bounds its
////   total, count x price, and not each unit: the client's window offers the average of the best
////   units (`averages`), which some of them are dearer than. A player never pays more, or gets
////   less, than the window showed (worked out from the window).
//// - **One letter holds one price**, for the client works out count x price itself
////   (`0x1406b1300`).

import gleam/bool
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string

/// Which side of the market an order is on.
pub type Side {
  Buy
  Sell
}

/// The side an order of `side` trades with.
pub fn opposite(side side: Side) -> Side {
  case side {
    Buy -> Sell
    Sell -> Buy
  }
}

/// A waiting order as matching reads it. `expires_in_ms` is what is left of its time.
pub type Order {
  Order(order_id: Int, owner: Int, count: Int, price: Int, expires_in_ms: Int)
}

/// A new order: `at_once` is Buy Now or Sell Now, which never waits.
pub type Taker {
  Taker(
    owner: Int,
    side: Side,
    item2_id: Int,
    count: Int,
    price: Int,
    at_once: Bool,
  )
}

/// `count` items traded with the waiting order `order`, at its price.
pub type Fill {
  Fill(order: Order, count: Int)
}

/// What a new order trades: the fills, best price first, and the count left to wait.
pub type Match {
  Match(fills: List(Fill), rest: Int)
}

/// Why a post trades and stores nothing: an at-once order with nothing or too little on offer,
/// a purse that holds less than the trade and its tax cost, or as many orders waiting on the
/// side as the character holds.
pub type Refusal {
  NothingOnOffer
  PartOnly
  NotEnoughCredits
  OrderLimitReached
}

/// What a post that stands does: the fills, the count left to wait (0 when none does) and the
/// credits it takes from the purse, its tax among them.
pub type Trade {
  Trade(fills: List(Fill), waits: Int, cost: Int)
}

/// What a letter of the exchange is for.
pub type LetterKind {
  Bought
  BuyCancelled
  BuyExpired
  Sold
  SellCancelled
  SellExpired
}

/// A letter to be made for the character `recipient`: the numbers its body carries (`order_id`,
/// `item2_id`, `count`, `price` and `fifth`), the credits in it and the items in it as one count
/// for each stack.
pub type Letter {
  Letter(
    recipient: Int,
    kind: LetterKind,
    order_id: Int,
    item2_id: Int,
    count: Int,
    price: Int,
    fifth: Int,
    credits: Int,
    stacks: List(Int),
  )
}

/// What the letters are limited by: the items one stack of the item holds, the charges of each
/// stack (only stacks with full charges are sold), the seller's fee in percent and the most
/// credits a character holds.
pub type Limits {
  Limits(stack_size: Int, charges: Int, fee_percent: Int, credits_cap: Int)
}

/// The most stacks one mail holds (`mail_item` positions).
pub const stacks_to_a_letter = 10

/// The units the window's three prices average over (the stock commodity window).
const depths = #(1, 10, 50)

/// What `taker` trades with the waiting orders `book` of the other side. An order whose time is
/// over takes no part.
pub fn match(
  book book: List(Order),
  taker taker: Taker,
) -> Result(Match, Refusal) {
  let offered = best_first(orders: book, side: opposite(taker.side))
  let offered = case taker.at_once {
    True -> offered
    False ->
      list.filter(offered, fn(waiting) {
        case taker.side {
          Buy -> waiting.price <= taker.price
          Sell -> waiting.price >= taker.price
        }
      })
  }
  let matched = fill(offered:, wanted: taker.count, fills: [])
  use <- bool.guard(!taker.at_once, Ok(matched))
  let total = total(fills: matched.fills)
  let bound = taker.count * taker.price
  let beyond = case taker.side {
    Buy -> total > bound
    Sell -> total < bound
  }
  case matched.fills, matched.rest > 0 || beyond {
    [], _ -> Error(NothingOnOffer)
    _, True -> Error(PartOnly)
    _, False -> Ok(matched)
  }
}

/// What the post of `taker` does against the waiting orders `book` of the other side:
/// `credits` is what the purse holds, `tax` what the post is charged, `orders_waiting` how many
/// orders the character has waiting on the taker's side and `order_limit` the most it holds.
pub fn trade(
  book book: List(Order),
  taker taker: Taker,
  credits credits: Int,
  tax tax: Int,
  orders_waiting orders_waiting: Int,
  order_limit order_limit: Int,
) -> Result(Trade, Refusal) {
  use matched <- result.try(match(book:, taker:))
  let cost = buy_cost(taker:, match: matched) + tax
  use <- bool.guard(cost > credits, Error(NotEnoughCredits))
  // An at-once order matches whole or is refused, so only a waiting one leaves a rest.
  let waits = matched.rest
  use <- bool.guard(
    waits > 0 && orders_waiting >= order_limit,
    Error(OrderLimitReached),
  )
  Ok(Trade(fills: matched.fills, waits:, cost:))
}

/// The orders of `side` with time left, the one a taker trades with first ahead.
fn best_first(orders orders: List(Order), side side: Side) -> List(Order) {
  orders
  |> list.filter(fn(waiting) { waiting.expires_in_ms > 0 })
  |> list.sort(fn(one, two) {
    case side {
      Sell -> int.compare(one.price, two.price)
      Buy -> int.compare(two.price, one.price)
    }
    |> order.break_tie(int.compare(one.order_id, two.order_id))
  })
}

fn fill(
  offered offered: List(Order),
  wanted wanted: Int,
  fills fills: List(Fill),
) -> Match {
  case offered {
    [order, ..rest] if wanted > 0 -> {
      let count = int.min(wanted, order.count)
      fill(offered: rest, wanted: wanted - count, fills: [
        Fill(order:, count:),
        ..fills
      ])
    }
    _ -> Match(fills: list.reverse(fills), rest: wanted)
  }
}

/// Each fill's count x price, together.
fn total(fills fills: List(Fill)) -> Int {
  list.fold(fills, 0, fn(sum, fill) { sum + fill.count * fill.order.price })
}

/// What `taker` pays into the market besides the tax: a buyer's fills at their prices, and its
/// own price for each item that waits. A seller pays nothing.
pub fn buy_cost(taker taker: Taker, match match: Match) -> Int {
  case taker.side {
    Sell -> 0
    Buy ->
      total(fills: match.fills)
      + case taker.at_once {
        True -> 0
        False -> match.rest * taker.price
      }
  }
}

/// The letters of the fills of `taker`, whose waiting rest has the order id `taker_order_id`
/// (0 when nothing waits): the taker's own first, one for each price, then the other owners',
/// one for each owner and price. A letter of two orders of one owner names the first.
pub fn fill_letters(
  taker taker: Taker,
  taker_order_id taker_order_id: Int,
  fills fills: List(Fill),
  limits limits: Limits,
) -> List(Letter) {
  let own =
    fills
    |> grouped(by: fn(fill) { fill.order.price })
    |> list.flat_map(fn(group) {
      let #(first, count) = group
      let price = first.order.price
      let letter =
        Letter(
          recipient: taker.owner,
          kind: Bought,
          order_id: taker_order_id,
          item2_id: taker.item2_id,
          count:,
          price:,
          fifth: taker.price,
          credits: 0,
          stacks: [],
        )
      case taker.side {
        Buy -> goods(letter:, stack_size: limits.stack_size)
        Sell -> money(letter: Letter(..letter, kind: Sold), limits:)
      }
    })
  let others =
    fills
    |> grouped(by: fn(fill) { #(fill.order.owner, fill.order.price) })
    |> list.flat_map(fn(group) {
      let #(first, count) = group
      let price = first.order.price
      let letter =
        Letter(
          recipient: first.order.owner,
          kind: Sold,
          order_id: first.order.order_id,
          item2_id: taker.item2_id,
          count:,
          price:,
          fifth: price,
          credits: 0,
          stacks: [],
        )
      case taker.side {
        Buy -> money(letter:, limits:)
        Sell ->
          goods(
            letter: Letter(..letter, kind: Bought),
            stack_size: limits.stack_size,
          )
      }
    })
  list.append(own, others)
}

/// The fills that share `by`, as the first of them and the count of all, in the order the first
/// of each came.
fn grouped(fills: List(Fill), by key: fn(Fill) -> key) -> List(#(Fill, Int)) {
  case fills {
    [] -> []
    [first, ..] -> {
      let #(same, others) =
        list.partition(fills, fn(fill) { key(fill) == key(first) })
      let count = list.fold(same, 0, fn(sum, fill) { sum + fill.count })
      [#(first, count), ..grouped(others, by: key)]
    }
  }
}

/// The letters that carry `letter.count` items: stacks of the item's size, ten to a letter.
fn goods(letter letter: Letter, stack_size stack_size: Int) -> List(Letter) {
  pieces(letter.count, stack_size)
  |> list.sized_chunk(stacks_to_a_letter)
  |> list.map(fn(stacks) { Letter(..letter, count: int.sum(stacks), stacks:) })
}

/// `count` as pieces of at most `size`, the whole ones first.
fn pieces(count: Int, size: Int) -> List(Int) {
  case count > size {
    True -> [size, ..pieces(count - size, size)]
    False -> [count]
  }
}

/// The letters that carry the money of `letter.count` items sold at `letter.price`, less the fee:
/// split into whole units so that no letter's credits pass the purse's cap, since mail refuses a
/// letter the purse cannot hold. Each letter's fee is the whole part of its own count x price,
/// and the letter carries it as its fifth number (`0x1406b1300`, the "rake").
fn money(letter letter: Letter, limits limits: Limits) -> List(Letter) {
  let net = fn(count) {
    count * letter.price - fee(count:, price: letter.price, limits:)
  }
  let most = most_under(net:, count: letter.count, limits:, price: letter.price)
  pieces(letter.count, most)
  |> list.map(fn(count) {
    Letter(
      ..letter,
      count:,
      fifth: fee(count:, price: letter.price, limits:),
      credits: net(count),
    )
  })
}

fn fee(count count: Int, price price: Int, limits limits: Limits) -> Int {
  count * price * limits.fee_percent / 100
}

/// The most units, at least 1 and at most `count`, whose money after the fee is within the cap.
/// The estimate without the fee's rounding is at or under it, and the steps up from it are few.
fn most_under(
  net net: fn(Int) -> Int,
  count count: Int,
  limits limits: Limits,
  price price: Int,
) -> Int {
  let estimate =
    limits.credits_cap * 100 / { price * { 100 - limits.fee_percent } }
  climb(net:, from: int.clamp(estimate, min: 1, max: count), count:, limits:)
}

fn climb(
  net net: fn(Int) -> Int,
  from from: Int,
  count count: Int,
  limits limits: Limits,
) -> Int {
  case from < count && net(from + 1) <= limits.credits_cap {
    True -> climb(net:, from: from + 1, count:, limits:)
    False -> from
  }
}

/// The letters that give back what is left of the order `order` for `kind`: a sell's items in
/// stacks of `stack_size`, a buy's count x price in credits, which the purse held when the order
/// took them.
pub fn return_letters(
  kind kind: LetterKind,
  order order: Order,
  item2_id item2_id: Int,
  stack_size stack_size: Int,
) -> List(Letter) {
  let letter =
    Letter(
      recipient: order.owner,
      kind:,
      order_id: order.order_id,
      item2_id:,
      count: order.count,
      price: order.price,
      fifth: order.price,
      credits: 0,
      stacks: [],
    )
  case kind {
    Bought | SellCancelled | SellExpired -> goods(letter:, stack_size:)
    Sold | BuyCancelled | BuyExpired -> [
      Letter(..letter, credits: order.count * order.price),
    ]
  }
}

/// The average prices of the best 1, 10 and 50 units of the orders of `side` with time left, 0
/// with none: of the sell orders rounded up and of the buy orders rounded down, so the window's
/// offer for up to 50 units fills while the book is unchanged.
pub fn averages(
  orders orders: List(Order),
  side side: Side,
) -> #(Int, Int, Int) {
  let best = best_first(orders:, side:)
  let average = fn(depth) {
    let matched = fill(offered: best, wanted: depth, fills: [])
    let units = depth - matched.rest
    let sum = total(fills: matched.fills)
    case units, side {
      0, _ -> 0
      _, Sell -> { sum + units - 1 } / units
      _, Buy -> sum / units
    }
  }
  #(average(depths.0), average(depths.1), average(depths.2))
}

/// The body of a letter: `order id:item id:count:price:fifth` (`0x1406b1300`).
pub fn body(letter letter: Letter) -> String {
  [
    letter.order_id,
    letter.item2_id,
    letter.count,
    letter.price,
    letter.fifth,
  ]
  |> list.map(int.to_string)
  |> string.join(":")
}
