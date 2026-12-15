//// The vendor sweep: a bot that stands by one vendor opens its window, buys one lot of each
//// item the window lists, sells the stack it bought, and lists the server's answer for each
//// stock row. What each answer should be comes from the client's raw rows
//// (`bots/vendor_sweep/expect`).
////
//// ```
//// Seat ─▶ open window ─▶ for each stock row: buy 1 lot ─▶ sell the stack ─▶ Row
////                  └─ refused window ─▶ every row's buy is the refusal
//// ```

import bots/game_client.{type Game}
import bots/vendor_sweep/answer.{type Answer}
import bots/vendor_sweep/expect.{type Expected}
import bots/vendor_sweep/gate
import genesis_prime/character/vendor/vendor.{type Stocked}
import genesis_prime/data/gap

/// The bot beside one vendor: its connection, the bytes read beyond the last frame, the unit
/// it clicks, the credits the character holds, and what the server stocks the vendor with
/// (the shown price of each position).
pub type Seat {
  Seat(
    game: Game,
    have: BitArray,
    unit_id: Int,
    credits: Int,
    stock: List(Stocked),
  )
}

/// What one stock row got.
pub type Row {
  Row(expected: Expected, buy: Answer, sell: Answer)
}

/// The rows of every expectation, in order.
pub fn sweep(
  seat _seat: Seat,
  expected _expected: List(Expected),
) -> List(Row) {
  panic as "the vendor sweep is not built"
}

/// The gate's line of each row; the first offered row of the vendor is the sample the real
/// client checks.
pub fn lines(rows _rows: List(Row)) -> List(gate.Line) {
  panic as "the vendor sweep is not built"
}

/// The lines as the table the check prints.
pub fn table(rows _rows: List(Row)) -> String {
  panic as "the vendor sweep is not built"
}

/// What the sweep leaves unread, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
