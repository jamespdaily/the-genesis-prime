//// The client's message that learns a tradeskill from a trainer's window, 0x857. Expected values
//// come from these places.
//// - `opcode.0x857`, writer `0x14007ec70`: two 32-bit words, the id of the tradeskill to learn
////   and the id of the tradeskill to drop (0 for none), in that order, 8 bytes in all. The bit
////   stream puts each field from the lowest bit up (`message_support.packed`), so the body is
////   the widths of the client's code in its order, and the bytes owe nothing to the codec under
////   test. Worked by hand for a learn of 13 that drops 12: 13, then 12, each with the low byte
////   first.
//// - The client's reader stops when a body ends inside a field (`character_message_vector_test`),
////   so a body shorter than 8 bytes is a read error that ends the connection.
//// - Eldan's lead names the words `to_learn_tradeskill_id` and `to_drop_tradeskill_id`; the
////   client confirms the sizes, not the names.
////
//// Gap: no vector holds a 0x857 body, and no recording of this server holds one. The live sitting
//// of this step shows the server taking the client's frame.

import genesis_prime/data/message/tradeskill_learn.{TradeskillLearn}
import gleam/list
import gleam/result
import qcheck
import support/message_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

pub fn tradeskill_learn_0x857_reads_two_ids_and_refuses_a_short_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  let body = message_support.packed([#(32, 13), #(32, 12)])
  assert body == <<13, 0, 0, 0, 12, 0, 0, 0>>
    as "the hand-worked bytes of a learn of 13 that drops 12"
  message_support.assert_codec(
    name: "0x857 (opcode.0x857)",
    body:,
    value: TradeskillLearn(learn_id: 13, replaced_id: 12),
    encode: tradeskill_learn.encode,
    decode: tradeskill_learn.decode,
  )
  message_support.assert_codec(
    name: "0x857 with nothing dropped",
    body: message_support.packed([#(32, 13), #(32, 0)]),
    value: TradeskillLearn(learn_id: 13, replaced_id: 0),
    encode: tradeskill_learn.encode,
    decode: tradeskill_learn.decode,
  )
  list.each(
    [
      #(<<>>, "an empty body"),
      #(<<13, 0, 0, 0>>, "the first word alone"),
      #(<<13, 0, 0, 0, 12, 0, 0>>, "a second word one byte short"),
    ],
    fn(short) {
      assert result.is_error(tradeskill_learn.decode(short.0))
        as { short.1 <> " ends inside a field, so it is a read error" }
    },
  )
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(learn_id, replaced_id) <- qcheck.given(qcheck.tuple2(word(), word()))
  message_support.assert_codec(
    name: "0x857 over any two ids",
    body: message_support.packed([#(32, learn_id), #(32, replaced_id)]),
    value: TradeskillLearn(learn_id:, replaced_id:),
    encode: tradeskill_learn.encode,
    decode: tradeskill_learn.decode,
  )
}
