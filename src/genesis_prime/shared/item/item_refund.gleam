//// The refund window of a stack bought from a vendor: the stack is stamped with the moment its
//// window ends and the price of one item, the 0x111 sends the milliseconds left and that price,
//// and the stack stops being refundable when its moment passes, when bit 3 of its flags byte is
//// set (an equip or a move to a place that asks to forfeit the refund) or when it is sold.
////
//// ```
//// bought ─▶ stamped: now + refund_window_ms, the unit price, its currency type
//// 0x111 ─▶ offer: the window left (1 .. 2^31-1) and an entry (kind 2: amount, currency type)
//// the window ends, or the stack is moved to 0, 8 or 9 ─▶ 0x567 with bit 3 ─▶ no refund
//// ```
////
//// - **The client counts from receipt** (`0x140569d30`): a nonzero window is added to its own
////   clock to make the item's deadline, so the 0x111 carries the time left and never the
////   moment; a window of 0 has no entry and no deadline.
//// - **An entry is a price only above 0** (`0x1403d8cb0`), so a unit price of 0 stamps nothing.
//// - **Bit 3 closes the refund** (`0x1403d8bc0`: a time left only while it is clear).
//// - **The window length is the server's choice** (`refund_window_ms`, 2 hours); the client
////   holds none.

import genesis_prime/platform/store/store.{
  type HeldItem, type ItemWords, type Refund, HeldItem, ItemWords, Refund,
}
import genesis_prime/shared/item/item_property
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// What the 0x111 of a stack in its window carries: the milliseconds left and the price
/// of one item.
pub type Offer {
  Offer(window_ms: Int, unit_price: Int, currency_type_id: Int)
}

/// Bit 3 of the flags byte: no refund (`opcode.0x567`).
pub const no_refund_bit = store.no_refund_bit

/// The moment a window opened at `now_unix_ms` ends.
pub fn deadline(now_unix_ms now_unix_ms: Int, window_ms window_ms: Int) -> Int {
  now_unix_ms + window_ms
}

/// The refund a buy at `now_unix_ms` gives a stack: none for a unit price below 1, which the
/// client reads as no price (`0x1403d8cb0`).
pub fn stamped(
  now_unix_ms now_unix_ms: Int,
  window_ms window_ms: Int,
  unit_price unit_price: Int,
  currency_type_id currency_type_id: Int,
) -> Option(Refund) {
  case unit_price >= 1 {
    True ->
      Some(Refund(
        until_unix_ms: deadline(now_unix_ms:, window_ms:),
        unit_price:,
        currency_type_id:,
      ))
    False -> None
  }
}

/// Whether bit 3 of the words' flags byte is set.
pub fn forfeited(words words: ItemWords) -> Bool {
  int.bitwise_and(words.item_flags, no_refund_bit) != 0
}

/// The refund of the words while it is open: its moment is ahead of `now_unix_ms`, bit 3 is
/// clear and its price is above 0 (`0x1403d8bc0`, `0x1403d8cb0`).
pub fn open(
  words words: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Option(Refund) {
  case words.refund {
    Some(refund) ->
      case
        refund.until_unix_ms > now_unix_ms
        && refund.unit_price >= 1
        && !forfeited(words)
      {
        True -> words.refund
        False -> None
      }
    None -> None
  }
}

/// Whether the words hold an open refund (`open`).
pub fn is_open(words words: ItemWords, now_unix_ms now_unix_ms: Int) -> Bool {
  option.is_some(open(words:, now_unix_ms:))
}

/// The most milliseconds a window or a time left can be for the client to read it: the
/// difference of its clock and its deadline is a signed 32-bit number (`0x140569d30`).
const longest_left_ms = 2_147_483_647

/// The milliseconds from `now_unix_ms` to `moment` as the 0x111 carries them: never below 1,
/// since the client reads 0 as none, and never above what its difference holds. A timed
/// item's time left is sent the same way (item_expiry `time_left_ms`).
pub fn left_ms(moment moment: Int, now_unix_ms now_unix_ms: Int) -> Int {
  int.max(1, moment - now_unix_ms) |> int.min(longest_left_ms)
}

/// What the 0x111 of the words carries: the window left and the price.
pub fn offer(
  words words: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Option(Offer) {
  case open(words:, now_unix_ms:) {
    Some(refund) ->
      Some(Offer(
        window_ms: left_ms(moment: refund.until_unix_ms, now_unix_ms:),
        unit_price: refund.unit_price,
        currency_type_id: refund.currency_type_id,
      ))
    None -> None
  }
}

/// The moment the window of the words ends, while bit 3 is clear: the moment the connection
/// sends the 0x567 that closes it.
pub fn ends_at(words words: ItemWords) -> Option(Int) {
  case words.refund, forfeited(words) {
    Some(refund), False -> Some(refund.until_unix_ms)
    _, _ -> None
  }
}

/// The items as a load holds them: each stack whose window ended at `now_unix_ms` or earlier
/// has bit 3 set in memory, so that the entry, which sends such a stack a window of 0, does not
/// also send it a 0x567 when the connection's timer is set (`ends_at`).
pub fn marked_at_load(
  items items: List(HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> List(HeldItem) {
  closed_at(items:, now_unix_ms:).0
}

/// The item with bit 3 of its flags set.
fn forfeit(item item: HeldItem) -> HeldItem {
  HeldItem(
    ..item,
    words: ItemWords(
      ..item.words,
      item_flags: int.bitwise_or(item.words.item_flags, no_refund_bit),
    ),
  )
}

/// Whether two stacks may join: only when they hold the same open refund or neither holds one,
/// and both are bound or neither is. Other stacks are swapped instead (the client has one
/// deadline and one soulbound bit for each stack).
pub fn joinable(
  first first: ItemWords,
  second second: ItemWords,
  now_unix_ms now_unix_ms: Int,
) -> Bool {
  open(words: first, now_unix_ms:) == open(words: second, now_unix_ms:)
  && item_property.is_soulbound(item_flags: first.item_flags)
  == item_property.is_soulbound(item_flags: second.item_flags)
}

/// The refund the stack of a join keeps: the one both hold, else none (the same rule as
/// merge_character_items.sql).
pub fn joined(
  target target: ItemWords,
  source source: ItemWords,
) -> Option(Refund) {
  case target.refund == source.refund {
    True -> target.refund
    False -> None
  }
}

/// The items with each stack whose window ended at `now_unix_ms` or earlier while bit 3 is still
/// clear as it is once the connection has told the client (bit 3 set), and those stacks alone,
/// lowest guid first. The stored row keeps its refund and its flags: the sale and the load read
/// the end moment.
pub fn closed_at(
  items items: List(HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> #(List(HeldItem), List(HeldItem)) {
  let #(closed, updated) =
    list.map_fold(items, [], fn(closed, item) {
      case ends_at(words: item.words) {
        Some(moment) if moment <= now_unix_ms -> {
          let each = forfeit(item:)
          #([each, ..closed], each)
        }
        _ -> #(closed, item)
      }
    })
  #(
    updated,
    list.sort(closed, fn(first, second) {
      int.compare(first.item_guid, second.item_guid)
    }),
  )
}
