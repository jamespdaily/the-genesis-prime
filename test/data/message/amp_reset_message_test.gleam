//// The AMP reset messages against bytes packed by hand from the client's layouts: the request
//// 0x0151 and the result 0x0152 (`opcode.0x151`, `opcode.0x152`). The request lays out as the
//// writer 0x140088380 writes it: the active action set in 3 bits, the reset type in 3 bits and
//// the id in 32 bits (38 bits, 5 bytes). The result lays out as the reader 0x14008e340 reads it:
//// a count in 7 bits, that many action set indices of 8 bits, then that many results of 8 bits.
//// Each vector was packed by a script that follows the bit stream's rule, the least significant
//// bit of the first byte first, field by field, and shares no code with the codec.
////
//// Open: no recording and no retail capture holds either message (`tools/unhandled_ranking` over
//// the sitting folders finds neither), so no body the client sent or the retail server sent
//// checks these vectors: they check the codec against the layout the client's code gives, round
//// trip and widths only.

import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/amp_reset_result.{AmpResetResult}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

/// The request vectors: each the bytes, then the set, the type and the id they hold.
fn requests() -> List(#(String, BitArray, #(Int, Int, Int))) {
  [
    #(
      "a Single reset of AMP 220 in set 0",
      message_support.hex("10 37 00 00 00"),
      #(0, 2, 220),
    ),
    #(
      "every field 0, a Full reset",
      message_support.hex("00 00 00 00 00"),
      #(0, 0, 0),
    ),
    #(
      "every field with a distinct value",
      message_support.hex("0b 9e 15 8d 04"),
      #(3, 1, 0x12345678),
    ),
    #(
      "every field full, which the client never sends and the codec still holds",
      message_support.hex("ff ff ff ff 3f"),
      #(7, 7, 0xFFFFFFFF),
    ),
  ]
}

pub fn message_0x0151_reads_set_type_and_id_in_3_3_and_32_bits_test() -> Nil {
  use <- owned_test.run(20_000)
  assert amp_reset_request.message_id == 0x0151
    as "opcode.0x151: the request is message 0x151"
  list.each(requests(), fn(vector) {
    let #(name, body, #(action_set_index, reset_type, id)) = vector
    message_support.assert_codec(
      name: "opcode.0x151, " <> name,
      body:,
      value: AmpResetRequest(action_set_index:, reset_type:, id:),
      encode: amp_reset_request.encode,
      decode: amp_reset_request.decode,
    )
  })
  use #(action_set_index, reset_type, id) <- qcheck.given(qcheck.tuple3(
    message_support.unsigned_of(3),
    message_support.unsigned_of(3),
    message_support.unsigned_of(32),
  ))
  let request = AmpResetRequest(action_set_index:, reset_type:, id:)
  assert amp_reset_request.encode(request)
    |> message_support.result_decode(amp_reset_request.decode)
    == Ok(request)
    as "a request goes through the codec and back"
}

/// The result vectors: each the bytes, then the set indices and the results they hold.
fn results() -> List(#(String, BitArray, #(List(Int), List(Int)))) {
  [
    #(
      "the answer for set 0 with result 1",
      message_support.hex("01 80 00"),
      #([0], [1]),
    ),
    #(
      "two sets, each with its own result",
      message_support.hex("02 80 81 00 7d"),
      #([0, 3], [1, 250]),
    ),
    #("no set", message_support.hex("00"), #([], [])),
  ]
}

pub fn message_0x0152_writes_count_set_and_result_in_7_8_and_8_bits_test() -> Nil {
  use <- owned_test.run(20_000)
  assert amp_reset_result.message_id == 0x0152
    as "opcode.0x152: the result is message 0x152"
  list.each(results(), fn(vector) {
    let #(name, body, #(set_indices, results)) = vector
    message_support.assert_codec(
      name: "opcode.0x152, " <> name,
      body:,
      value: AmpResetResult(set_indices:, results:),
      encode: amp_reset_result.encode,
      decode: amp_reset_result.decode,
    )
  })
  use #(sets, results) <- qcheck.given(
    qcheck.bind(qcheck.bounded_int(from: 0, to: 127), fn(count) {
      qcheck.tuple2(
        qcheck.fixed_length_list_from(message_support.unsigned_of(8), count),
        qcheck.fixed_length_list_from(message_support.unsigned_of(8), count),
      )
    }),
  )
  let answer = AmpResetResult(set_indices: sets, results:)
  assert amp_reset_result.encode(answer)
    |> message_support.result_decode(amp_reset_result.decode)
    == Ok(answer)
    as "a result goes through the codec and back"
}
