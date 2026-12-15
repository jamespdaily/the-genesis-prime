//// What the server answered to one buy or one sale, read from the messages inside the reply:
//// the credits' new total (0x919), the item added (0x111) or a stack that grew (0x17F), the
//// Buyback entry (0xBA) and the generic error (0x106) that refuses.

import bots/item_bot
import genesis_prime/data/message/vendor_item.{type VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems}

/// The server's answer to a buy, a sale or the opening of a window.
pub type Answer {
  /// The buy took this many credits and added the item.
  Bought(spent: Int)
  /// The sale gave this many credits and put the stack in the Buyback list.
  Sold(gained: Int)
  /// The credits that moved are not what they should have been: `paid` moved, `shown` was due.
  Mismatch(paid: Int, shown: Int)
  /// A generic error (0x106) with this code refused it.
  Refused(code: Int)
  /// The window did not open: a generic error with this code answered the request.
  WindowRefused(code: Int)
  /// Nothing came before the pong.
  NoAnswer
  /// The item is not in the window's list.
  NotOffered
  /// The bot did not try: no stack was bought to sell.
  NotTried
}

/// The answer a buy's messages make: `credits_before` held, and `shown` credits due for the
/// lots bought.
pub fn buy(
  answer _answer: item_bot.Answer,
  credits_before _credits_before: Int,
  shown _shown: Int,
) -> Answer {
  panic as "the vendor sweep's answer is not built"
}

/// The answer a sale's messages make: `credits_before` held.
pub fn sale(
  answer _answer: item_bot.Answer,
  credits_before _credits_before: Int,
) -> Answer {
  panic as "the vendor sweep's answer is not built"
}

/// The window's row of the item, or `NotOffered`.
pub fn offered(
  window _window: VendorItems,
  item2_id _item2_id: Int,
) -> Result(VendorItem, Answer) {
  panic as "the vendor sweep's answer is not built"
}

/// The credits a bought answer took; 0 for any other.
pub fn spent(answer _answer: Answer) -> Int {
  panic as "the vendor sweep's answer is not built"
}

/// The credits a sold answer gave; 0 for any other.
pub fn gained(answer _answer: Answer) -> Int {
  panic as "the vendor sweep's answer is not built"
}

/// The answer as the baseline file holds it.
pub fn word(answer _answer: Answer) -> String {
  panic as "the vendor sweep's answer is not built"
}
