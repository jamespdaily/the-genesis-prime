//// The commodity order book's rules: which waiting orders a new order trades with, at what
//// price, the letters that carry the goods and the money, and the average prices the window
//// shows. A pure rule: the store reads the rows under the commodity's lock, calls it and writes
//// what it gives (genesis_prime/platform/store/market_requests).
////
//// ```
//// waiting orders of the other side, a new order ─▶ match ─▶ fills at the waiting prices + rest
//// fills ─▶ fill_letters ─▶ one letter for each owner and price
//// one order cancelled or run out ─▶ return_letters
//// ```

/// Which side of the market an order is on.
pub type Side {
  Buy
  Sell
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

/// Why an at-once order trades nothing.
pub type Refusal {
  NothingOnOffer
  PartOnly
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

/// What the letters are limited by: the items one stack of the item holds, the seller's fee in
/// percent and the most credits a character holds.
pub type Limits {
  Limits(stack_size: Int, fee_percent: Int, credits_cap: Int)
}

/// The most stacks one mail holds (`mail_item` positions).
pub const stacks_to_a_letter = 10

/// What `taker` trades with the waiting orders `book` of the other side.
pub fn match(
  book book: List(Order),
  taker taker: Taker,
) -> Result(Match, Refusal) {
  let _ = book
  Ok(Match(fills: [], rest: taker.count))
}

/// The letters of the fills of `taker`, whose waiting rest has the order id `taker_order_id`
/// (0 when nothing waits).
pub fn fill_letters(
  taker taker: Taker,
  taker_order_id taker_order_id: Int,
  fills fills: List(Fill),
  limits limits: Limits,
) -> List(Letter) {
  let _ = #(taker, taker_order_id, fills, limits)
  []
}

/// The letters that give back what is left of the order `order` of `side` for `kind`.
pub fn return_letters(
  kind kind: LetterKind,
  order order: Order,
  item2_id item2_id: Int,
  stack_size stack_size: Int,
) -> List(Letter) {
  let _ = #(kind, order, item2_id, stack_size)
  []
}

/// The average prices of the best 1, 10 and 50 units of the orders of `side`, 0 with none.
pub fn averages(
  orders orders: List(Order),
  side side: Side,
) -> #(Int, Int, Int) {
  let _ = #(orders, side)
  #(0, 0, 0)
}

/// What `taker` pays into the market besides the tax: its fills at their prices, and the price
/// of each item that waits.
pub fn buy_cost(taker taker: Taker, match match: Match) -> Int {
  let _ = #(taker, match)
  0
}

/// The body of a letter: `order id:item id:count:price:fifth` (`0x1406b1300`).
pub fn body(letter letter: Letter) -> String {
  let _ = letter
  ""
}
