//// The codec of the communicator message (0x0757, server to client). Expected bytes are laid
//// out by `message_support.packed` from the widths the client's own reader gives, not from the
//// codec under test.
//// - `0x14007c0c0` (opcode.0x757): the reader takes a CommunicatorMessages id in 15 bits
////   (`mov r8d, 0xf`, `0x14007c0e5`) and then a flag bit in 1 (`mov r8d, 0x1`,
////   `0x14007c0fb`), each by `0x14006c090`: 16 bits, two bytes.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/communicator_message.{CommunicatorMessage}
import gleam/bit_array
import gleam/list
import support/message_support
import tools/owned_test

pub fn message_0x757_round_trips_and_the_clients_reader_accepts_it_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "row 2083 with the check bit set",
        message_support.packed([#(15, 2083), #(1, 1)]),
        CommunicatorMessage(row_id: 2083, check: 1),
      ),
      #(
        "row 1 with the check bit clear",
        message_support.packed([#(15, 1), #(1, 0)]),
        CommunicatorMessage(row_id: 1, check: 0),
      ),
      #(
        "the largest row and the check bit set",
        message_support.packed([#(15, 32_767), #(1, 1)]),
        CommunicatorMessage(row_id: 32_767, check: 1),
      ),
    ],
    fn(case_) {
      let #(name, body, value) = case_
      assert bit_array.byte_size(body) == 2
        as { name <> ": 15 + 1 bits fill 2 bytes on the wire" }
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: communicator_message.encode,
        decode: communicator_message.decode,
      )
    },
  )
  assert communicator_message.message_id == 0x0757
  assert communicator_message.encode(CommunicatorMessage(
      row_id: 32_768,
      check: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "row_id",
      bits: 15,
      value: 32_768,
    ))
    as "a row id of 16 bits does not fit the reader's 15"
  assert communicator_message.encode(CommunicatorMessage(row_id: 1, check: 2))
    == Error(bit_stream.ValueDoesNotFit(field: "check", bits: 1, value: 2))
    as "the flag is one bit"
}
