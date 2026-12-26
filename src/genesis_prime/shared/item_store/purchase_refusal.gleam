//// The answer to a store purchase the server does not take (0x828 in the world, both messages
//// at character select), which the character's rule and the link give: message 0x98C, not
//// succeeded. The window then ends its wait with one "purchase failed" text whatever the number
//// (`Storefront.purchase_wait`), so the number is the server's choice.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The log line of a refused purchase.
pub const text =
  "store purchase refused: the server takes no gift, no purchase for another character and none at character select"

/// The refusal of a purchase.
pub fn frame() -> Frame {
  Frame(
    message_id: store_purchase_result.message_id,
    body: bit_stream.must(
      StorePurchaseResult(succeeded: 0, error: store_error_code.GenericFail),
      store_purchase_result.encode,
    ),
  )
}
