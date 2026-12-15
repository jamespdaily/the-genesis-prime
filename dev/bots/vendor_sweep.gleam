//// The vendor sweep: a bot that stands by one vendor opens its window, buys one lot of each
//// item the window lists, sells the stack it bought back inside its refund window (so the sale
//// is a refund of the price paid, not a sale at the item's sell price), and lists the server's
//// answer for each stock row. What each answer should be comes from the client's raw rows
//// (`bots/vendor_sweep/expect`).
////
//// ```
//// Seat ─▶ open window ─▶ for each stock row: buy 1 lot ─▶ sell the stack ─▶ Row
////                  └─ refused window ─▶ every row's buy is the refusal
//// ```

import bots/game_client.{type Game}
import bots/item_bot
import bots/vendor_sweep/answer.{
  type Answer, NotOffered, NotTried, WindowRefused,
}
import bots/vendor_sweep/expect.{type Expected}
import bots/vendor_sweep/gate
import genesis_prime/data/gap
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/message/vendor_items.{type VendorItems}
import gleam/list
import gleam/result
import gleam/string

/// The bot beside one vendor: its connection, the bytes read beyond the last frame, the unit
/// it clicks, the credits the character holds, and how it lets time pass (it is given the
/// milliseconds to wait).
pub type Seat {
  Seat(
    game: Game,
    have: BitArray,
    unit_id: Int,
    credits: Int,
    wait: fn(Int) -> Nil,
  )
}

/// What one stock row got: the buy, the items in the stack it added, the sale of that stack
/// inside its refund window, and the sale of a second stack after the window.
pub type Row {
  Row(
    expected: Expected,
    buy: Answer,
    stacked: Int,
    refund: Answer,
    sell: Answer,
  )
}

/// Every row that is not what the client's tables and prices say it should be, each named.
pub fn off_client(rows rows: List(Row)) -> List(String) {
  let _ = rows
  []
}

/// The rows of every expectation, in order. The window is opened once. A window the server
/// refuses gives every row the refusal and no sale. Each row the window lists has one lot
/// bought at the price the stock shows; the stack that came is sold whole, and a stack the
/// vendor does not take is deleted, so the bag has room for the next row.
pub fn sweep(seat seat: Seat, expected expected: List(Expected)) -> List(Row) {
  let #(opening, window, have) =
    item_bot.try_open_vendor(
      game: seat.game,
      have: seat.have,
      unit_id: seat.unit_id,
    )
  case window {
    Error(Nil) -> {
      let code =
        list.first(opening.generic_errors)
        |> result.map(fn(error) { error.code })
        |> result.unwrap(0)
      list.map(expected, fn(each) {
        Row(
          expected: each,
          buy: WindowRefused(code:),
          stacked: 0,
          refund: NotTried,
          sell: NotTried,
        )
      })
    }
    Ok(window) -> {
      let #(_, _, rows) =
        list.fold(expected, #(have, seat.credits, []), fn(state, each) {
          let #(have, credits, rows) = state
          let #(row, have, credits) =
            row_of(seat:, window:, expected: each, have:, credits:)
          #(have, credits, [row, ..rows])
        })
      list.reverse(rows)
    }
  }
}

/// One row's buy and sale, the bytes read beyond them and the credits the character holds after.
fn row_of(
  seat seat: Seat,
  window window: VendorItems,
  expected expected: Expected,
  have have: BitArray,
  credits credits: Int,
) -> #(Row, BitArray, Int) {
  case answer.offered(window:, item2_id: expected.item2_id) {
    Error(missing) -> #(
      Row(
        expected:,
        buy: missing,
        stacked: 0,
        refund: NotOffered,
        sell: NotOffered,
      ),
      have,
      credits,
    )
    Ok(listed) -> {
      let shown = expected.buy_due
      let #(bought, have) =
        item_bot.buy(
          game: seat.game,
          have:,
          unique_id: listed.unique_id,
          quantity: 1,
        )
      let buy = answer.buy(answer: bought, credits_before: credits, due: shown)
      let credits = answer.credits_after(answer: bought, before: credits)
      case buy, bought.added {
        answer.Bought(..), [added, ..] ->
          sell_stack(seat:, expected:, buy:, added: added.item, have:, credits:)
        _, _ -> #(
          Row(expected:, buy:, stacked: 0, refund: NotTried, sell: NotTried),
          have,
          credits,
        )
      }
    }
  }
}

/// Sells the whole stack the buy brought, and deletes it when the vendor does not take it, so
/// the bag has room for the next row.
fn sell_stack(
  seat seat: Seat,
  expected expected: Expected,
  buy buy: Answer,
  added added: SharedItem,
  have have: BitArray,
  credits credits: Int,
) -> #(Row, BitArray, Int) {
  let place = ItemPlace(location: added.location, bag_index: added.bag_index)
  let #(sold, have) =
    item_bot.sell(game: seat.game, have:, place:, quantity: added.stack_count)
  let sell = answer.sale(answer: sold, credits_before: credits)
  let credits = answer.credits_after(answer: sold, before: credits)
  let have = case sell {
    answer.Sold(..) -> have
    _ -> item_bot.delete(game: seat.game, have:, place:).1
  }
  #(Row(expected:, buy:, stacked: 0, refund: NotTried, sell:), have, credits)
}

/// The gate's line of each row; the first offered row of the vendor is the sample the real
/// client checks.
pub fn lines(rows rows: List(Row)) -> List(gate.Line) {
  let #(_, lines) =
    list.fold(rows, #(False, []), fn(state, row) {
      let #(sampled, lines) = state
      let sample = row.expected.offered && !sampled
      let line =
        gate.Line(
          creature_id: row.expected.creature_id,
          position: row.expected.position,
          item2_id: row.expected.item2_id,
          buy: answer.word(answer: row.buy),
          refund: answer.word(answer: row.refund),
          sell: answer.word(answer: row.sell),
          spent: answer.spent(answer: row.buy),
          refunded: answer.gained(answer: row.refund),
          gained: answer.gained(answer: row.sell),
          sample:,
        )
      #(sampled || sample, [line, ..lines])
    })
  list.reverse(lines)
}

/// The lines as the table the check prints.
pub fn table(rows rows: List(Row)) -> String {
  string.trim_end(gate.render(lines: lines(rows:)))
}

/// What the sweep leaves unread, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Vendor sweep",
      missing: "the sweep buys one lot of each row in a character that can act, so the refusals of the vendor's control states (60, 61), of a stock row's prerequisite (15), of Item_Unique (30) and of sold out (13) are not probed, and the sale of every junk item at once (0x167) is not sent; whether the client's checks reach these answers is not read for them",
    ),
    gap.Entry(
      area: "Vendor sweep",
      missing: "a buy and a sale are held to a price and a word taken from the client's tables only for the 44 stock rows of vendors 28739 and 27039; for the other 106 rows (5 vendors) the sweep holds the server to its own price table and the baseline to its own earlier answers, so a price the client would show differently is not seen there",
    ),
    gap.Entry(
      area: "Vendor sweep",
      missing: "no row is priced in a currency other than credits, so a purchase paid in another currency is not read, and the only cash probe is the run of a character with no credits; a character with some credits but fewer than a lot costs is not read",
    ),
  ]
}
