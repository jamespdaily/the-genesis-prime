//// The path experience message 0x01AA against the client's own reader. Expected values come from
//// these places.
//// - `opcode.0x1aa`, reader 0x14007ab50 (registered with a record of 4 bytes): one 32-bit read,
////   the new total experience of the player's current path. The bit stream puts a field from the
////   lowest bit up (`message_support.packed`), so a total is its four bytes, least significant
////   first.
//// - `PathLevel.pathXP`: the last row of each path's levels, level 30, is at 49470, the largest
////   total the client's table gives a level to.
//// - `lua.event.UpdatePathXp`: the handler raises the event with the gain it works out from the
////   total it stored, which is why the value is a total and not a gain (`opcode.0x1aa.gap`: read
////   from the store and the delta computation, not run).
//// - The client's bit reader fails with 0x80070026 past the end of its stream (ReadBitsSlow
////   0x140336D60), so a body shorter than its 32 bits is refused.
//// No client vector of 0x1aa itself exists: the fact file's `vector.opcode.*` records name none, and
//// no recorded game connection of this server holds one (the recording dump of each lists no message
//// 0x01AA, and the server has no sender of it). Its reader 0x14007ab50 is the one of message 0x591,
//// and `vector.opcode.0x591.body` is the client's own run of that reader: 01000000 is the value 1,
//// 32 bits. The first test checks that vector. The other bytes below are the width of the client's
//// reader, and a few bodies are written out byte by byte, so their bytes owe nothing to the codec
//// under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_experience.{PathExperience}
import gleam/int
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const last_path_level_experience = 49_470

const largest_31_bit_value = 2_147_483_647

const largest_32_bit_value = 4_294_967_295

pub fn path_experience_total_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's own run of this reader (shared with 0x591): 01000000 is the value 1.
  message_support.assert_vector(
    name: "vector.opcode.0x591.body",
    body: <<0x01, 0x00, 0x00, 0x00>>,
    value: PathExperience(total: 1),
    encode: path_experience.encode,
    decode: path_experience.decode,
  )
  // The total at both ends of its 32 bits, at the last path level's experience and at the end of
  // the signed half.
  list.each(
    [
      0,
      last_path_level_experience,
      largest_31_bit_value,
      largest_32_bit_value,
    ],
    fn(total) {
      message_support.assert_codec(
        name: "0x1aa with the total " <> int.to_string(total),
        body: message_support.packed([#(32, total)]),
        value: PathExperience(total:),
        encode: path_experience.encode,
        decode: path_experience.decode,
      )
    },
  )
  // Written out byte by byte, least significant byte first: 49470 is 0xC13E (3E C1 00 00),
  // 2147483647 is 0x7FFFFFFF (FF FF FF 7F) and 4294967295 is 0xFFFFFFFF.
  [
    #(<<0x00, 0x00, 0x00, 0x00>>, 0),
    #(<<0x3E, 0xC1, 0x00, 0x00>>, last_path_level_experience),
    #(<<0xFF, 0xFF, 0xFF, 0x7F>>, largest_31_bit_value),
    #(<<0xFF, 0xFF, 0xFF, 0xFF>>, largest_32_bit_value),
    #(<<0x04, 0x03, 0x02, 0x01>>, 0x01020304),
  ]
  |> list.each(fn(case_) {
    let #(body, total) = case_
    message_support.assert_codec(
      name: "0x1aa written byte by byte",
      body:,
      value: PathExperience(total:),
      encode: path_experience.encode,
      decode: path_experience.decode,
    )
  })
  // A total past its 32 bits is an error, never a wrapped value.
  assert path_experience.encode(PathExperience(total: largest_32_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(
      field: "total",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "a total of 33 bits does not fit the client's 32"
  // Any total, the ends of its width drawn now and then.
  let total =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_32_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_32_bit_value))],
    )
  use total <- qcheck.given(total)
  message_support.assert_codec(
    name: "0x1aa over any total",
    body: message_support.packed([#(32, total)]),
    value: PathExperience(total:),
    encode: path_experience.encode,
    decode: path_experience.decode,
  )
}

pub fn a_path_experience_body_shorter_than_32_bits_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // A body of 3 bytes ends inside the 32-bit read: the client's reader fails past the end of its
  // stream, and so do the bodies of 0, 1 and 2 bytes.
  assert path_experience.decode(<<0x01, 0x02, 0x03>>)
    == Error(bit_stream.EndOfData)
    as "a body of 3 bytes ends inside the 32-bit total"
  list.each([<<>>, <<0x01>>, <<0x01, 0x02>>], fn(body) {
    assert path_experience.decode(body) == Error(bit_stream.EndOfData)
      as "a body shorter than 3 bytes ends inside the 32-bit total"
  })
}
