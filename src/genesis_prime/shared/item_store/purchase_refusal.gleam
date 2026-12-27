//// The answer that refuses a store purchase, which the character's rule and the link give:
//// message 0x98C, not succeeded. The window then ends its wait with one "purchase failed" text
//// whatever the number (`Storefront.purchase_wait`), so the number is the server's choice.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The log line of a purchase the server does not take: 0x828 in the world, and both messages
/// at character select.
pub const text =
  "store purchase refused: the server takes no gift, no purchase for another character and none at character select"

/// The refusal that names no reason (GenericFail).
pub fn frame() -> Frame {
  frame_with(error: store_error_code.GenericFail)
}

/// The refusal with the number `error`.
pub fn frame_with(error error: store_error_code.StoreErrorCode) -> Frame {
  Frame(
    message_id: store_purchase_result.message_id,
    body: bit_stream.must(
      StorePurchaseResult(succeeded: 0, error:),
      store_purchase_result.encode,
    ),
  )
}
