//// The store-wait load run: how the server keeps its players' moves flowing while a buyer's
//// connection waits on the store.
////
//// ```
//// gleam run -m genesis_prime/load_wait                     100 players, the store held locked
//// gleam run -m genesis_prime/load_wait -- 100 nowait       the same scene with no lock
//// gleam run -m genesis_prime/load_wait -- 100 34.7 12.0    the paired run's delay and mailbox-age 99th, ms
//// ```

import genesis_prime/load_move_delay.{type Buy}
import genesis_prime/message/vendor_item.{type VendorItem}
import gleam/option.{type Option}

/// A span of the window in which the buyers' characters are locked, in milliseconds after
/// the window begins; the lock is released at `end_ms`.
pub type Hold {
  Hold(begin_ms: Int, end_ms: Int)
}

/// What a buy came to.
pub type BuyKind {
  Held
  NotHeld
  Unanswered
}

/// Why the command line is refused.
pub type Refused {
  Refused(reason: String)
}

/// What the command line asks for: the walkers, whether the buyers' rows are locked, and the
/// paired run's delay 99th percentile in microseconds and mailbox-age 99th in milliseconds.
pub type Run {
  Run(
    players: Int,
    locked: Bool,
    delay_baseline_p99_us: Option(Int),
    age_baseline_p99_ms: Option(Int),
  )
}

/// The holds of a window of `window_ms`: the first begins with it, each lasts `hold_ms` and is
/// followed by `gap_ms`, and a hold that would end after the window is not made.
pub fn holds(
  window_ms _window_ms: Int,
  hold_ms _hold_ms: Int,
  gap_ms _gap_ms: Int,
) -> List(Hold) {
  panic as "not built"
}

/// What `buy` came to against the `holds`: held when it was sent inside a hold (from its
/// beginning to before its end) and answered at or after that hold's end, unanswered when it
/// never was, else not held. `window_begins_us` is the microsecond the holds' times count from.
pub fn classify(
  buy _buy: Buy,
  holds _holds: List(Hold),
  window_begins_us _window_begins_us: Int,
) -> BuyKind {
  panic as "not built"
}

/// The first item of a vendor's window the buyer can buy `buys` times into one stack: an item
/// (kind 0) of unlimited stock or stock of at least `buys`, whose Item2 holds `buys` or more
/// (`max_stack` gives the row's maxStackCount); none when the window has no such item.
pub fn buyer_item(
  window _window: List(VendorItem),
  max_stack _max_stack: fn(Int) -> Result(Int, Nil),
  buys _buys: Int,
) -> Result(VendorItem, Nil) {
  panic as "not built"
}

/// The run the arguments ask for: the number of players (100 when none is given), `nowait`,
/// then the delay's and the mailbox age's baselines as numbers with a decimal point; why when
/// they are anything else.
pub fn run_of(arguments _arguments: List(String)) -> Result(Run, Refused) {
  panic as "not built"
}

pub fn main() -> Nil {
  panic as "not built"
}
