//// The vendor sweep: a bot that stands by one vendor opens its window, buys one lot of each
//// item the window lists, sells the stack it bought back inside its refund window (a refund of
//// the price paid), buys a second lot, waits the window out and sells that stack (a sale at the
//// item's sell price), and lists the server's answer for each stock row. What each answer should
//// be comes from the client's raw rows and prices (`bots/vendor_sweep/expect`).
////
//// ```
//// Seat ─▶ open window ─▶ for each stock row: buy 1 lot ─▶ refund the stack ─▶ buy 1 lot
////                  │            ─▶ wait out the window ─▶ sell the stack ─▶ Row
////                  └─ refused window ─▶ every row's buy is the refusal
//// ```

import bots/game_client.{type Game}
import bots/item_bot
import bots/vendor_sweep/answer.{type Answer, NoStack, NotOffered, NotTried}
import bots/vendor_sweep/expect.{type Expected}
import bots/vendor_sweep/gate
import genesis_prime/data/gap
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/message/vendor_item.{type VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems}
import gleam/int
import gleam/list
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

/// Every row that is not what the client's tables and prices say it should be, each named with
/// the vendor and the item. A row the client lists is bought for the price of one lot into one
/// stack of a lot, refunded for what was paid, and sold after the window for the sell price
/// of the lot; one it does not list is not offered, in the buy, the refund and the sale; a row
/// the client prices in another currency is not a credit buy, which no word the sweep produces
/// matches.
pub fn off_client(rows rows: List(Row)) -> List(String) {
  list.filter_map(rows, fn(row) {
    case row_faults(row:) {
      [] -> Error(Nil)
      faults -> {
        let expected = row.expected
        Ok(
          "vendor "
          <> int.to_string(expected.creature_id)
          <> " position "
          <> int.to_string(expected.position)
          <> " item "
          <> int.to_string(expected.item2_id)
          <> ": "
          <> string.join(faults, "; "),
        )
      }
    }
  })
}

/// What one row has that is not the client's: each a sentence naming what the client says and
/// what the server did.
fn row_faults(row row: Row) -> List(String) {
  let expected = row.expected
  let buy_word = expect.buy_word(expected:)
  let sale_word = expect.sale_word(expected:)
  let buy_faults = word_fault(what: "buy", word: buy_word, answer: row.buy)
  case buy_word, buy_faults {
    // `answer.buy` says bought only for the credits due, so the buy's credits are held by its word.
    // A buy that was not the client's leaves no stack and no sale, and they say nothing more.
    "bought", [] ->
      list.flatten([
        stack_faults(row:),
        sale_faults(
          what: "refund sale",
          word: sale_word,
          answer: row.refund,
          due: expected.buy_due,
        ),
        sale_faults(
          what: "sale",
          word: sale_word,
          answer: row.sell,
          due: expected.sell_due,
        ),
      ])
    "bought", faults -> faults
    _, _ ->
      list.flatten([
        buy_faults,
        word_fault(what: "refund sale", word: "not offered", answer: row.refund),
        word_fault(what: "sale", word: "not offered", answer: row.sell),
      ])
  }
}

/// The fault of an answer whose word is not the client's.
fn word_fault(
  what what: String,
  word word: String,
  answer answer: Answer,
) -> List(String) {
  case answer.word(answer:) == word {
    True -> []
    False -> [
      what
      <> ": the client says "
      <> word
      <> ", the server "
      <> describe(answer),
    ]
  }
}

fn describe(answer answer: Answer) -> String {
  case answer {
    answer.Mismatch(paid:, due:) ->
      "mismatch, "
      <> int.to_string(paid)
      <> " moved where "
      <> int.to_string(due)
      <> " was due"
    answer -> answer.word(answer:)
  }
}

fn credits_fault(
  what what: String,
  due due: Int,
  got got: Int,
) -> List(String) {
  case got == due {
    True -> []
    False -> [
      what
      <> ": the client's price is "
      <> int.to_string(due)
      <> ", the server moved "
      <> int.to_string(got),
    ]
  }
}

/// The stack the buy added holds one lot, and no more than the item's stack limit.
fn stack_faults(row row: Row) -> List(String) {
  let expected = row.expected
  case row.stacked == expected.lot && row.stacked <= expected.stack_limit {
    True -> []
    False -> [
      "stack: the client's lot is "
      <> int.to_string(expected.lot)
      <> " within a limit of "
      <> int.to_string(expected.stack_limit)
      <> ", the server added a stack of "
      <> int.to_string(row.stacked),
    ]
  }
}

/// A sale holds the client's word, and when that word is `sold` the credits due: the price paid
/// for a refund, the sell price of the lot for the plain sale.
fn sale_faults(
  what what: String,
  word word: String,
  answer answer: Answer,
  due due: Int,
) -> List(String) {
  case word_fault(what:, word:, answer:), answer {
    [], answer.Sold(gained:) -> credits_fault(what:, due:, got: gained)
    faults, _ -> faults
  }
}

/// The rows of every expectation, in order, and the bytes read beyond the last frame. The window
/// is opened once. A window the server refuses gives every row its answer and no sale. Each row
/// the window lists has one lot bought at the client's price. The stack that came is sold whole
/// inside its refund window, which pays what was paid; a second lot is bought, the seat waits
/// out that window, and the second stack is sold for the sell price. A stack the vendor does
/// not take is deleted, so the bag has room for the next row.
pub fn sweep(
  seat seat: Seat,
  expected expected: List(Expected),
) -> #(List(Row), BitArray) {
  let #(opening, window, have) =
    item_bot.try_open_vendor(
      game: seat.game,
      have: seat.have,
      unit_id: seat.unit_id,
    )
  case window {
    Error(Nil) -> {
      let refused = answer.window_refusal(answer: opening)
      #(
        list.map(expected, fn(each) { untried(expected: each, buy: refused) }),
        have,
      )
    }
    Ok(window) -> {
      let #(have, _, rows) =
        list.fold(expected, #(have, seat.credits, []), fn(state, each) {
          let #(have, credits, rows) = state
          let #(row, have, credits) =
            row_of(seat:, window:, expected: each, have:, credits:)
          #(have, credits, [row, ..rows])
        })
      #(list.reverse(rows), have)
    }
  }
}

/// A row with no stack bought or sold: the buy's answer and nothing tried after it.
fn untried(expected expected: Expected, buy buy: Answer) -> Row {
  Row(expected:, buy:, stacked: 0, refund: NotTried, sell: NotTried)
}

/// One row's buy, refund and sale, the bytes read beyond them and the credits the character holds
/// after.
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
        ..untried(expected:, buy: missing),
        refund: NotOffered,
        sell: NotOffered,
      ),
      have,
      credits,
    )
    Ok(listed) -> {
      let #(buy, bought, have, credits) =
        buy_lot(seat:, listed:, expected:, have:, credits:)
      case buy, bought {
        answer.Bought(..), Ok(added) ->
          refund_then_sell(
            seat:,
            listed:,
            expected:,
            row: untried(expected:, buy:),
            added:,
            have:,
            credits:,
          )
        _, _ -> #(untried(expected:, buy:), have, credits)
      }
    }
  }
}

/// Sells the stack the first buy added inside its refund window, then goes on to the sale after
/// the window whatever the refund sale answered: an item the vendor does not buy back is refused
/// in both, and the stack a refused sale leaves is deleted.
fn refund_then_sell(
  seat seat: Seat,
  listed listed: VendorItem,
  expected expected: Expected,
  row row: Row,
  added added: SharedItem,
  have have: BitArray,
  credits credits: Int,
) -> #(Row, BitArray, Int) {
  let #(refund, have, credits) = sell_stack(seat:, added:, have:, credits:)
  let row = Row(..row, stacked: added.stack_count, refund:)
  sell_after_window(seat:, listed:, expected:, row:, have:, credits:)
}

/// Buys one lot of the listed row, held to the client's price. Its answer, the item the buy
/// added when it did, the bytes read and the credits the character holds after.
fn buy_lot(
  seat seat: Seat,
  listed listed: VendorItem,
  expected expected: Expected,
  have have: BitArray,
  credits credits: Int,
) -> #(Answer, Result(SharedItem, Nil), BitArray, Int) {
  let #(bought, have) =
    item_bot.buy(
      game: seat.game,
      have:,
      unique_id: listed.unique_id,
      quantity: 1,
    )
  let buy =
    answer.buy(answer: bought, credits_before: credits, due: expected.buy_due)
  let added = case bought.added {
    [first, ..] -> Ok(first.item)
    [] -> Error(Nil)
  }
  #(buy, added, have, answer.credits_after(answer: bought, before: credits))
}

/// Buys a second lot, waits out its refund window, and sells the stack it brought. The second
/// buy's failure is the row's sale, with no sale tried; a buy that took its credits and brought
/// no stack is `NoStack`.
fn sell_after_window(
  seat seat: Seat,
  listed listed: VendorItem,
  expected expected: Expected,
  row row: Row,
  have have: BitArray,
  credits credits: Int,
) -> #(Row, BitArray, Int) {
  let #(second, bought, have, credits) =
    buy_lot(seat:, listed:, expected:, have:, credits:)
  case second, bought {
    answer.Bought(..), Ok(added) -> {
      seat.wait(added.refund_window_ms + 1000)
      let #(sell, have, credits) = sell_stack(seat:, added:, have:, credits:)
      #(Row(..row, sell:), have, credits)
    }
    answer.Bought(..), Error(Nil) -> #(Row(..row, sell: NoStack), have, credits)
    _, _ -> #(Row(..row, sell: second), have, credits)
  }
}

/// Sells the whole stack that was bought, and deletes it when the vendor does not take it, so
/// the bag has room for the next row.
fn sell_stack(
  seat seat: Seat,
  added added: SharedItem,
  have have: BitArray,
  credits credits: Int,
) -> #(Answer, BitArray, Int) {
  let place = ItemPlace(location: added.location, bag_index: added.bag_index)
  let #(sold, have) =
    item_bot.sell(game: seat.game, have:, place:, quantity: added.stack_count)
  let sale = answer.sale(answer: sold, credits_before: credits)
  let credits = answer.credits_after(answer: sold, before: credits)
  let have = case sale {
    answer.Sold(..) -> have
    _ -> item_bot.delete(game: seat.game, have:, place:).1
  }
  #(sale, have, credits)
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
      missing: "the sweep holds each price to the prices of the 22 start-zone items and the 30 circuit craft's goods that two facts worked out by hand (graded fairly sure, and not run on the client live), and it does not compute the client's price build itself; a stock row of any other item (`NoPrice`), a vendor at another multiplier (`Multiplier`) or a row missing from the vendor, Item2 or Item2Type table (`NoRow`) fails the load; the refund window length is the server's choice, since the client holds none, and the sweep waits one second past the window the item carries",
    ),
    gap.Entry(
      area: "Vendor sweep",
      missing: "no row is priced in a currency other than credits, so a purchase paid in another currency is not read, and the only cash probe is the run of a character with no credits; a character with some credits but fewer than a lot costs is not read",
    ),
  ]
}
