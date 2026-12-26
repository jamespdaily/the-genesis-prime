//// What the store's worker runs for a `store.MarketRequest`: the commodity exchange's posts,
//// cancels, settlements and price reads. The database is the only copy of the order book. What a
//// trade does is the order book's rule (genesis_prime/platform/market/order_book).
////
//// ```
//// every write: one transaction, on the asking character's row lock, its login checked
//// PostOrder    ─▶ commodity lock ─▶ read book ─▶ lock its owners ─▶ read again ─▶ match
////                 ─▶ take goods and credits ─▶ fill orders ─▶ the rest waits ─▶ letters
//// CancelOrder  ─▶ commodity lock ─▶ delete the order ─▶ its return letter
//// SettleOrders ─▶ commodity locks, ascending ─▶ delete the orders run out ─▶ their letters
//// ReadPrices   ─▶ the best 50 units of each side, no lock
//// ```
////
//// - **Lock order:** the character's row, then the commodity's lock, then a key share lock on
////   each other owner the post may trade with, ascending, then order rows, then mail rows. A
////   character's deletion takes its row and its orders go by the foreign key, so it takes no
////   commodity lock and cannot close a cycle with a post.

import genesis_prime/data/kind/currency_kind
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/market/order_book
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{
  type Pool, type RolledBack, Failed, Refused, Unexpected, Unreachable,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog

/// The units the window's dearest price averages over, so the most orders it can reach.
const priced_units = 50

/// Runs one of the market's requests; `Error(Nil)` when the database is away.
pub fn run(
  pool: Pool,
  request: store.MarketRequest,
) -> Result(store.MarketAnswer, Nil) {
  case request {
    store.ReadPrices(item2_id:) -> read_prices(pool:, item2_id:)
    store.PostOrder(
      account_id:,
      character_id:,
      session_epoch:,
      taker:,
      credits_held:,
      tax:,
      order_limit:,
      taken:,
      satchel:,
      limits:,
      lifetime_seconds:,
    ) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: post(
        connection: _,
        post: Post(
          account_id:,
          character_id:,
          session_epoch:,
          taker:,
          credits_held:,
          tax:,
          order_limit:,
          taken:,
          satchel:,
          limits:,
          lifetime_seconds:,
        ),
      ))
    store.CancelOrder(
      account_id:,
      character_id:,
      session_epoch:,
      order_id:,
      item2_id:,
      side:,
    ) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: cancel(
        connection: _,
        owner: store.character_id_number(character_id),
        order_id:,
        item2_id:,
        side:,
      ))
    store.SettleOrders(account_id:, character_id:, session_epoch:) ->
      write(pool:, account_id:, character_id:, session_epoch:, work: settle(
        connection: _,
        owner: store.character_id_number(character_id),
      ))
  }
}

/// One write as one transaction on the character's row lock, for the login that asks:
/// `MarketNotHeld` for a login or goods the database no longer holds, `MarketRefused` for a
/// constraint a write broke, with all of it rolled back.
fn write(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  work work: fn(pog.Connection) -> Result(store.MarketAnswer, RolledBack),
) -> Result(store.MarketAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let checked = fn(connection) {
    use _ <- result.try(
      unit_of_work.changed(sql.check_market_login(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
      )),
    )
    work(connection)
  }
  case
    unit_of_work.on_character_lock(
      pool:,
      account_id:,
      character_id:,
      work: checked,
    )
  {
    Ok([answer]) -> Ok(answer)
    Ok([]) -> Ok(store.MarketNotHeld)
    Ok(_) -> panic as "a market request gives one answer"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) -> Ok(store.MarketRefused(constraint:))
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// A waiting order as the book's reads give it.
type Resting {
  Resting(
    order: order_book.Order,
    owner_name: String,
    charges: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
    /// How many orders its side holds in all.
    orders: Int,
  )
}

/// The first `limit` orders of `side` for the commodity that have time left, best first.
fn book(
  connection connection: pog.Connection,
  item2_id item2_id: Int,
  side side: order_book.Side,
  limit limit: Int,
) -> Result(List(Resting), pog.QueryError) {
  case side {
    order_book.Sell -> {
      use found <- result.map(sql.list_market_sells(connection, item2_id, limit))
      use row <- list.map(found.rows)
      Resting(
        order: order_book.Order(
          order_id: row.order_id,
          owner: row.owner_id,
          count: row.count_left,
          price: row.price_per_unit,
          expires_in_ms: row.expires_in_ms,
        ),
        owner_name: row.name,
        charges: row.charges,
        listed_at_unix_ms: row.listed_at_unix_ms,
        expires_at_unix_ms: row.expires_at_unix_ms,
        orders: row.orders,
      )
    }
    order_book.Buy -> {
      use found <- result.map(sql.list_market_buys(connection, item2_id, limit))
      use row <- list.map(found.rows)
      Resting(
        order: order_book.Order(
          order_id: row.order_id,
          owner: row.owner_id,
          count: row.count_left,
          price: row.price_per_unit,
          expires_in_ms: row.expires_in_ms,
        ),
        owner_name: row.name,
        charges: row.charges,
        listed_at_unix_ms: row.listed_at_unix_ms,
        expires_at_unix_ms: row.expires_at_unix_ms,
        orders: row.orders,
      )
    }
  }
}

fn read_prices(
  pool pool: Pool,
  item2_id item2_id: Item2Id,
) -> Result(store.MarketAnswer, Nil) {
  let side = fn(found: List(Resting), side) {
    store.MarketSide(
      orders: list.first(found)
        |> result.map(fn(first) { first.orders })
        |> result.unwrap(0),
      prices: order_book.averages(
        orders: list.map(found, fn(resting) { resting.order }),
        side:,
      ),
    )
  }
  use rows <- result.map(
    unit_of_work.query(fn() {
      unit_of_work.in_transaction(pool, fn(connection) {
        let read = book(
          connection:,
          item2_id: item2_id.value,
          side: _,
          limit: priced_units,
        )
        use buys <- result.try(read(order_book.Buy))
        use sells <- result.map(read(order_book.Sell))
        unit_of_work.one(#(buys, sells))
      })
    }),
  )
  case rows {
    [#(buys, sells)] ->
      store.PricesRead(
        buys: side(buys, order_book.Buy),
        sells: side(sells, order_book.Sell),
      )
    [] | [_, ..] -> panic as "the read gives both sides once"
  }
}

fn lock_commodity(
  connection connection: pog.Connection,
  item2_id item2_id: Int,
) -> Result(Nil, RolledBack) {
  sql.lock_market_commodity(connection, item2_id)
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

/// The orders of the other side a post may trade with, their owners locked: a taker needs no
/// more orders than it has units, as each order holds one at least.
fn locked_book(
  connection connection: pog.Connection,
  taker taker: order_book.Taker,
) -> Result(List(Resting), RolledBack) {
  let other = case taker.side {
    order_book.Buy -> order_book.Sell
    order_book.Sell -> order_book.Buy
  }
  let read = fn() {
    book(connection:, item2_id: taker.item2_id, side: other, limit: taker.count)
    |> result.map_error(Failed)
  }
  use seen <- result.try(read())
  use _ <- result.try(
    sql.lock_market_owners(
      connection,
      seen
        |> list.map(fn(resting) { resting.order.owner })
        |> list.filter(fn(owner) { owner != taker.owner })
        |> list.unique,
    )
    |> result.map_error(Failed),
  )
  read()
}

fn own_orders(
  connection connection: pog.Connection,
  owner owner: Int,
) -> Result(List(sql.ListOwnMarketOrdersRow), RolledBack) {
  sql.list_own_market_orders(connection, owner)
  |> result.map(fn(found) { found.rows })
  |> result.map_error(Failed)
}

fn listed(row: sql.ListOwnMarketOrdersRow) -> store.MarketOrder {
  store.MarketOrder(
    order_id: row.order_id,
    item2_id: Item2Id(row.item2_id),
    side: side_of(is_buy: row.is_buy),
    count_left: row.count_left,
    price_per_unit: row.price_per_unit,
    listed_at_unix_ms: row.listed_at_unix_ms,
    expires_at_unix_ms: row.expires_at_unix_ms,
  )
}

fn side_of(is_buy is_buy: Bool) -> order_book.Side {
  case is_buy {
    True -> order_book.Buy
    False -> order_book.Sell
  }
}

/// How long until the first of these orders runs out, 0 for one that has.
fn next_expiry(orders: List(sql.ListOwnMarketOrdersRow)) -> Option(Int) {
  list.map(orders, fn(row) { int.max(0, row.expires_in_ms) })
  |> list.sort(int.compare)
  |> list.first
  |> option.from_result
}

/// What a `store.PostOrder` carries.
type Post {
  Post(
    account_id: store.AccountId,
    character_id: store.CharacterId,
    session_epoch: store.SessionEpoch,
    taker: order_book.Taker,
    credits_held: Int,
    tax: Int,
    order_limit: Int,
    taken: List(store.SoldStack),
    satchel: List(store.MaterialChange),
    limits: order_book.Limits,
    lifetime_seconds: Int,
  )
}

fn post(
  connection connection: pog.Connection,
  post post: Post,
) -> Result(store.MarketAnswer, RolledBack) {
  let Post(
    account_id: AccountId(account_id),
    character_id:,
    session_epoch:,
    taker:,
    credits_held:,
    tax:,
    order_limit:,
    taken:,
    satchel:,
    limits:,
    lifetime_seconds:,
  ) = post
  let owner = store.character_id_number(character_id)
  let refused = fn(refusal) { Ok(store.PostRefused(refusal:)) }
  use _ <- result.try(lock_commodity(connection:, item2_id: taker.item2_id))
  use resting <- result.try(locked_book(connection:, taker:))
  let by_id =
    resting
    |> list.map(fn(found) { #(found.order.order_id, found) })
    |> dict.from_list
  case
    order_book.match(book: list.map(resting, fn(found) { found.order }), taker:)
  {
    Error(order_book.NothingOnOffer) -> refused(store.NoOrderToFill)
    Error(order_book.PartOnly) -> refused(store.OnlyPartToFill)
    Ok(matched) -> {
      let cost = order_book.buy_cost(taker:, match: matched) + tax
      use <- bool.lazy_guard(cost > credits_held, fn() {
        refused(store.NotEnoughCredits)
      })
      let waits = !taker.at_once && matched.rest > 0
      use before <- result.try(own_orders(connection:, owner:))
      let on_side =
        list.count(before, fn(row) {
          side_of(is_buy: row.is_buy) == taker.side && row.expires_in_ms > 0
        })
      use <- bool.lazy_guard(waits && on_side >= order_limit, fn() {
        refused(store.OrderLimitReached)
      })
      use goods <- result.try(
        unit_of_work.changed(sql.take_market_goods(
          connection,
          owner,
          account_id,
          store.session_epoch_number(session_epoch),
          currency_kind.credits_type,
          credits_held,
          credits_held - cost,
          list.map(taken, fn(stack) { stack.item_guid }),
          list.map(taken, fn(stack) { stack.location }),
          list.map(taken, fn(stack) { stack.held_count }),
          list.map(taken, fn(stack) { stack.sold_count }),
          list.map(satchel, fn(change) { change.material_id }),
          list.map(satchel, fn(change) { change.held }),
          list.map(satchel, fn(change) { change.after }),
        )),
      )
      use _ <- result.try(fill_orders(connection:, fills: matched.fills))
      use waiting <- result.try(case waits {
        False -> Ok(None)
        True ->
          add_order(
            connection:,
            taker:,
            rest: matched.rest,
            limits:,
            charges: goods.charges,
            lifetime_seconds:,
          )
          |> result.map(Some)
      })
      // The goods of a trade are the seller's: the waiting orders' when the taker buys.
      let charges = case taker.side, matched.fills {
        order_book.Buy, [first, ..] -> resting_of(by_id, first).charges
        order_book.Buy, [] | order_book.Sell, _ -> goods.charges
      }
      use _ <- result.try(send(
        connection:,
        letters: order_book.fill_letters(
          taker:,
          taker_order_id: option.map(waiting, fn(order) { order.order_id })
            |> option.unwrap(0),
          fills: matched.fills,
          limits:,
        ),
        charges:,
      ))
      use after <- result.map(own_orders(connection:, owner:))
      store.Posted(
        credits: credits_held - cost,
        order: waiting,
        fills: list.map(matched.fills, fn(fill) {
          traded(
            resting: resting_of(by_id, fill),
            item2_id: taker.item2_id,
            side: taker.side,
            count: fill.count,
          )
        }),
        next_expiry_in_ms: next_expiry(after),
      )
    }
  }
}

fn resting_of(by_id: Dict(Int, Resting), fill: order_book.Fill) -> Resting {
  case dict.get(by_id, fill.order.order_id) {
    Ok(resting) -> resting
    Error(Nil) -> panic as "a fill is of an order that was read"
  }
}

/// The waiting order as it stands after `count` of it traded with a taker on `side`.
fn traded(
  resting resting: Resting,
  item2_id item2_id: Int,
  side side: order_book.Side,
  count count: Int,
) -> store.OrderFill {
  let order = resting.order
  store.OrderFill(
    order: store.MarketOrder(
      order_id: order.order_id,
      item2_id: Item2Id(item2_id),
      side: case side {
        order_book.Buy -> order_book.Sell
        order_book.Sell -> order_book.Buy
      },
      count_left: order.count - count,
      price_per_unit: order.price,
      listed_at_unix_ms: resting.listed_at_unix_ms,
      expires_at_unix_ms: resting.expires_at_unix_ms,
    ),
    filled: count,
    owner: store.character_id(number: order.owner),
    owner_name: resting.owner_name,
  )
}

fn fill_orders(
  connection connection: pog.Connection,
  fills fills: List(order_book.Fill),
) -> Result(Nil, RolledBack) {
  sql.fill_market_orders(
    connection,
    list.map(fills, fn(fill) { fill.order.order_id }),
    list.map(fills, fn(fill) { fill.count }),
  )
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

/// The rest of a post stored to wait.
fn add_order(
  connection connection: pog.Connection,
  taker taker: order_book.Taker,
  rest rest: Int,
  limits limits: order_book.Limits,
  charges charges: Int,
  lifetime_seconds lifetime_seconds: Int,
) -> Result(store.MarketOrder, RolledBack) {
  use row <- result.map(
    unit_of_work.changed(sql.add_market_order(
      connection,
      taker.owner,
      taker.item2_id,
      taker.side == order_book.Buy,
      rest,
      taker.price,
      limits.stack_size,
      charges,
      lifetime_seconds,
    )),
  )
  store.MarketOrder(
    order_id: row.order_id,
    item2_id: Item2Id(taker.item2_id),
    side: taker.side,
    count_left: rest,
    price_per_unit: taker.price,
    listed_at_unix_ms: row.listed_at_unix_ms,
    expires_at_unix_ms: row.expires_at_unix_ms,
  )
}

/// Makes each letter and its stacks, whose items hold `charges` charges.
fn send(
  connection connection: pog.Connection,
  letters letters: List(order_book.Letter),
  charges charges: Int,
) -> Result(Nil, RolledBack) {
  use letter <- try_each(letters)
  use made <- result.try(
    unit_of_work.changed(sql.send_exchange_letter(
      connection,
      letter.recipient,
      order_book.body(letter:),
      letter.credits,
      kind_number(letter.kind),
    )),
  )
  use <- bool.guard(letter.stacks == [], Ok(Nil))
  sql.add_letter_items(
    connection,
    made.mail_id,
    letter.item2_id,
    charges,
    letter.stacks,
  )
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

fn try_each(
  items: List(a),
  work: fn(a) -> Result(Nil, error),
) -> Result(Nil, error) {
  list.try_fold(items, Nil, fn(_, item) { work(item) })
}

/// The `character_mail.kind` of a letter (migration 0117).
fn kind_number(kind: order_book.LetterKind) -> Int {
  case kind {
    order_book.Bought -> 2
    order_book.BuyCancelled -> 3
    order_book.BuyExpired -> 4
    order_book.Sold -> 5
    order_book.SellCancelled -> 6
    order_book.SellExpired -> 7
  }
}

/// What a mail is, from its `character_mail.kind`.
pub fn mail_kind(number number: Int) -> store.MailKind {
  case number {
    0 -> store.Written
    1 -> store.Payment
    2 -> store.Exchange(letter: order_book.Bought)
    3 -> store.Exchange(letter: order_book.BuyCancelled)
    4 -> store.Exchange(letter: order_book.BuyExpired)
    5 -> store.Exchange(letter: order_book.Sold)
    6 -> store.Exchange(letter: order_book.SellCancelled)
    7 -> store.Exchange(letter: order_book.SellExpired)
    _ -> panic as "the mail's kind check allows 0 to 7"
  }
}

/// The letters that give back what is left of one order.
fn give_back(
  connection connection: pog.Connection,
  owner owner: Int,
  order order: store.MarketOrder,
  kind kind: order_book.LetterKind,
  stack_size stack_size: Int,
  charges charges: Int,
) -> Result(Nil, RolledBack) {
  send(
    connection:,
    letters: order_book.return_letters(
      kind:,
      order: order_book.Order(
        order_id: order.order_id,
        owner:,
        count: order.count_left,
        price: order.price_per_unit,
        expires_in_ms: 0,
      ),
      item2_id: order.item2_id.value,
      stack_size:,
    ),
    charges:,
  )
}

fn cancel(
  connection connection: pog.Connection,
  owner owner: Int,
  order_id order_id: Int,
  item2_id item2_id: Item2Id,
  side side: order_book.Side,
) -> Result(store.MarketAnswer, RolledBack) {
  use _ <- result.try(lock_commodity(connection:, item2_id: item2_id.value))
  use removed <- result.try(
    sql.delete_market_order(
      connection,
      order_id,
      owner,
      item2_id.value,
      side == order_book.Buy,
    )
    |> result.map_error(Failed),
  )
  case removed.rows {
    [row, ..] -> {
      let order =
        store.MarketOrder(
          order_id:,
          item2_id:,
          side:,
          count_left: row.count_left,
          price_per_unit: row.price_per_unit,
          listed_at_unix_ms: row.listed_at_unix_ms,
          expires_at_unix_ms: row.expires_at_unix_ms,
        )
      use _ <- result.try(give_back(
        connection:,
        owner:,
        order:,
        kind: case side {
          order_book.Buy -> order_book.BuyCancelled
          order_book.Sell -> order_book.SellCancelled
        },
        stack_size: row.stack_size,
        charges: row.charges,
      ))
      use left <- result.map(own_orders(connection:, owner:))
      store.Cancelled(order:, next_expiry_in_ms: next_expiry(left))
    }
    [] -> {
      use own <- result.map(own_orders(connection:, owner:))
      store.NoSuchOrder(
        orders: list.map(own, listed),
        next_expiry_in_ms: next_expiry(own),
      )
    }
  }
}

fn settle(
  connection connection: pog.Connection,
  owner owner: Int,
) -> Result(store.MarketAnswer, RolledBack) {
  use before <- result.try(own_orders(connection:, owner:))
  let commodities =
    before
    |> list.filter(fn(row) { row.expires_in_ms <= 0 })
    |> list.map(fn(row) { row.item2_id })
    |> list.unique
    |> list.sort(int.compare)
  use _ <- result.try(
    try_each(commodities, lock_commodity(connection:, item2_id: _)),
  )
  use ended <- result.try(
    sql.end_market_orders(connection, owner, commodities)
    |> result.map_error(Failed),
  )
  use expired <- result.try(
    list.try_map(ended.rows, fn(row) {
      let side = side_of(is_buy: row.is_buy)
      let order =
        store.MarketOrder(
          order_id: row.order_id,
          item2_id: Item2Id(row.item2_id),
          side:,
          count_left: row.count_left,
          price_per_unit: row.price_per_unit,
          listed_at_unix_ms: row.listed_at_unix_ms,
          expires_at_unix_ms: row.expires_at_unix_ms,
        )
      use _ <- result.map(give_back(
        connection:,
        owner:,
        order:,
        kind: case side {
          order_book.Buy -> order_book.BuyExpired
          order_book.Sell -> order_book.SellExpired
        },
        stack_size: row.stack_size,
        charges: row.charges,
      ))
      order
    }),
  )
  use left <- result.map(own_orders(connection:, owner:))
  store.OrdersSettled(
    expired:,
    orders: list.map(left, listed),
    next_expiry_in_ms: next_expiry(left),
  )
}
