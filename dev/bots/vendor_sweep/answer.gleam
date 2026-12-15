//// What the server answered to one buy or one sale, read from the messages inside the reply:
//// the credits' new total (0x919), the item added (0x111) or a stack that grew (0x17F), the
//// Buyback entry (0xBA) and the generic error (0x106) that refuses.

import bots/item_bot
import genesis_prime/data/message/currency_changed.{type CurrencyChanged}
import genesis_prime/data/message/vendor_item.{type VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems}
import gleam/int
import gleam/list
import gleam/result

/// The server's answer to a buy, a sale or the opening of a window.
pub type Answer {
  /// The buy took this many credits and added the item.
  Bought(spent: Int)
  /// The sale gave this many credits and put the stack in the Buyback list.
  Sold(gained: Int)
  /// The credits that moved are not what they should have been: `paid` moved, `due` was due.
  Mismatch(paid: Int, due: Int)
  /// A generic error (0x106) with this code refused it.
  Refused(code: Int)
  /// The window did not open: a generic error with this code answered the request.
  WindowRefused(code: Int)
  /// Nothing came before the pong.
  NoAnswer
  /// The buy took its credits but no item came: no stack was added to sell.
  NoStack
  /// The item is not in the window's list.
  NotOffered
  /// The bot did not try: no stack was bought to sell.
  NotTried
}

/// The answer to the opening of a window that gave no list: a generic error refuses it, no
/// message at all is no answer.
pub fn window_refusal(answer answer: item_bot.Answer) -> Answer {
  case refusal(answer:) {
    Ok(code) -> WindowRefused(code:)
    Error(Nil) -> NoAnswer
  }
}

/// The code of the first message that refused: a generic error (0x106), or an item action the
/// server refused (0x56A), whose code is a generic error code too. The client raises a generic
/// error for a 0x56A only when its code is not 0 (`opcode.0x56a`), so a 0x56A of code 0 refuses
/// nothing.
fn refusal(answer answer: item_bot.Answer) -> Result(Int, Nil) {
  let failures = list.filter(answer.refused, fn(failed) { failed.code != 0 })
  case answer.generic_errors, failures {
    [error, ..], _ -> Ok(error.code)
    [], [failed, ..] -> Ok(failed.code)
    [], [] -> Error(Nil)
  }
}

/// The credits' kind the client's wallet calls credits (`CurrencyChanged.kind` 0, as
/// `opcode.0x919.credits` states).
const credits_kind = 0

/// The answer a buy's messages make: `credits_before` held, and `due` credits due for the
/// lots bought. A generic error or a 0x56A refuses; credits that fell by `due` with the item
/// added (a 0x111, or a 0x17F when a stack grew) is bought; any other move is a mismatch; no
/// message at all is no answer.
pub fn buy(
  answer answer: item_bot.Answer,
  credits_before credits_before: Int,
  due due: Int,
) -> Answer {
  case refusal(answer:) {
    Ok(code) -> Refused(code:)
    Error(Nil) -> {
      let paid = credits_before - credits_after(answer:, before: credits_before)
      let item_came = answer.added != [] || answer.count_changed != []
      case paid, item_came {
        0, False -> NoAnswer
        paid, True if paid == due -> Bought(spent: paid)
        paid, _ -> Mismatch(paid:, due:)
      }
    }
  }
}

/// The answer a sale's messages make: `credits_before` held. A generic error or a 0x56A refuses;
/// credits that rose by what the Buyback entry says the vendor paid is sold; any other move is a
/// mismatch, naming the rise and the entry's amount; no message at all is no answer.
pub fn sale(
  answer answer: item_bot.Answer,
  credits_before credits_before: Int,
) -> Answer {
  case refusal(answer:) {
    Ok(code) -> Refused(code:)
    Error(Nil) -> {
      let gained =
        credits_after(answer:, before: credits_before) - credits_before
      let entered = list.map(answer.buyback_added, fn(entry) { entry.amount_1 })
      case entered {
        [amount] if amount == gained -> Sold(gained:)
        [] if gained == 0 -> NoAnswer
        [amount, ..] -> Mismatch(paid: gained, due: amount)
        [] -> Mismatch(paid: gained, due: 0)
      }
    }
  }
}

/// The credits the answer's last 0x919 of the credits kind sets, or `before` when it holds none.
pub fn credits_after(
  answer answer: item_bot.Answer,
  before before: Int,
) -> Int {
  let credits =
    list.filter(answer.currencies, fn(told: CurrencyChanged) {
      told.kind == credits_kind
    })
  case list.last(credits) {
    Ok(told) -> told.total
    Error(Nil) -> before
  }
}

/// The window's row of the item, or `NotOffered`.
pub fn offered(
  window window: VendorItems,
  item2_id item2_id: Int,
) -> Result(VendorItem, Answer) {
  list.find(window.items, fn(row) { row.entry_id == item2_id })
  |> result.replace_error(NotOffered)
}

/// The credits a bought answer took; 0 for any other.
pub fn spent(answer answer: Answer) -> Int {
  case answer {
    Bought(spent:) -> spent
    _ -> 0
  }
}

/// The credits a sold answer gave; 0 for any other.
pub fn gained(answer answer: Answer) -> Int {
  case answer {
    Sold(gained:) -> gained
    _ -> 0
  }
}

/// The answer as the baseline file holds it.
pub fn word(answer answer: Answer) -> String {
  case answer {
    Bought(..) -> "bought"
    Sold(..) -> "sold"
    Mismatch(..) -> "mismatch"
    Refused(code:) -> "refused " <> int.to_string(code)
    WindowRefused(code:) -> "window refused " <> int.to_string(code)
    NoAnswer -> "no answer"
    NoStack -> "no stack came"
    NotOffered -> "not offered"
    NotTried -> "not tried"
  }
}
