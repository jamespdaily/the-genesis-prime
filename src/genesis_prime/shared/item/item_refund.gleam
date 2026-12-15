//// The refund window of a stack bought from a vendor. Stub: the rules come in the commits
//// after the tests.

import genesis_prime/platform/store/store.{type ItemWords, type Refund}
import gleam/option.{type Option, None}

/// What the 0x111 of a stack in its window carries: the milliseconds left and the price
/// of one item.
pub type Offer {
  Offer(window_ms: Int, unit_price: Int, currency_type_id: Int)
}

/// Bit 3 of the flags byte: no refund (`opcode.0x567`).
pub const no_refund_bit = 8

/// The moment a window opened at `now_unix_ms` ends.
pub fn deadline(now_unix_ms now_unix_ms: Int, window_ms window_ms: Int) -> Int {
  let _ = now_unix_ms
  let _ = window_ms
  0
}

/// The refund a buy at `now_unix_ms` gives a stack.
pub fn stamped(
  now_unix_ms now_unix_ms: Int,
  window_ms window_ms: Int,
  unit_price unit_price: Int,
  currency_type_id currency_type_id: Int,
) -> Option(Refund) {
  let _ = now_unix_ms
  let _ = window_ms
  let _ = unit_price
  let _ = currency_type_id
  None
}

/// The refund of the words while it is open.
pub fn open(
  words words: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Option(Refund) {
  let _ = words
  let _ = now_unix_ms
  None
}

/// What the 0x111 of the words carries.
pub fn offer(
  words words: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Option(Offer) {
  let _ = words
  let _ = now_unix_ms
  None
}

/// The moment the window of the words ends, while the stack can still be refunded.
pub fn ends_at(words words: ItemWords) -> Option(Int) {
  let _ = words
  None
}

/// Whether two stacks may join.
pub fn joinable(
  first first: ItemWords,
  second second: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Bool {
  let _ = first
  let _ = second
  let _ = now_unix_ms
  True
}

/// The refund the stack of a join keeps.
pub fn joined(
  target target: ItemWords,
  source source: ItemWords,
) -> Option(Refund) {
  let _ = target
  let _ = source
  None
}
