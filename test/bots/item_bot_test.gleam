//// What the item bot reads from the frames of an answer: the generic error (0x106) a vendor
//// action is refused with is kept with its code beside the fields the bot already reads.

import bots/item_bot
import genesis_prime/data/message/generic_error.{GenericError}
import gleam/list
import support/vendor_sweep_support as support
import tools/owned_test

/// A 0x106 in the frames is in `generic_errors` with its code, and the 0x919 beside it is
/// still read as it was.
pub fn answer_in_keeps_the_generic_error_code_beside_the_other_fields_test() -> Nil {
  use <- owned_test.run(10_000)
  let answer =
    item_bot.answer_in(frames: [
      support.error_frame(code: 23),
      support.credits_frame(total: 500),
      support.error_frame(code: 20),
    ])
  assert answer.generic_errors
    == [GenericError(code: 23), GenericError(code: 20)]
    as "both 0x106 are kept, in the order they came"
  assert list.length(answer.currencies) == 1 as "the 0x919 is still read"
}
