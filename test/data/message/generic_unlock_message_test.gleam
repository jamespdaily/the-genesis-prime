//// The codec of the generic unlock messages: the client's request (0x0400), the entry the server
//// grants (0x0982), the result (0x0985) and the list of entries the account holds (0x0981).
//// Expected bytes are laid out by `message_support.packed` from the widths the client's own
//// readers and writers give, not from the codec under test.
//// - `0x14006c290`: registers 0x0400 with an 8-byte record written by the writer at
////   `0x140088d70` (the one of 0x0149: a 9-bit location, then a 32-bit bag index), 0x0982 with a
////   4-byte record read by `0x14007a530` (14 bits), 0x0981 with a 16-byte record read by `0x14008eaa0` (a 32-bit count, then that
////   many 32-bit entries) and 0x0985 with a 4-byte record read by `0x14007fdc0` (3 bits).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/generic_unlock_added.{GenericUnlockAdded}
import genesis_prime/data/message/generic_unlock_list.{GenericUnlockList}
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/generic_unlock_result.{GenericUnlockResult}
import genesis_prime/data/message/item_place.{ItemPlace}
import gleam/bit_array
import gleam/list
import support/message_support
import tools/owned_test

pub fn generic_unlock_request_codec_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "the first bag slot",
        message_support.packed([#(9, 1), #(32, 0)]),
        ItemPlace(location: 1, bag_index: 0),
      ),
      #(
        "a bag index above 16 bits",
        message_support.packed([#(9, 0), #(32, 0x0102_0304)]),
        ItemPlace(location: 0, bag_index: 0x0102_0304),
      ),
      #(
        "the largest of both fields",
        message_support.packed([#(9, 511), #(32, 0xFFFF_FFFF)]),
        ItemPlace(location: 511, bag_index: 0xFFFF_FFFF),
      ),
    ],
    fn(case_) {
      let #(name, body, place) = case_
      assert bit_array.byte_size(body) == 6
        as { name <> ": 9 + 32 bits fill 6 bytes on the wire" }
      message_support.assert_codec(
        name:,
        body:,
        value: GenericUnlockRequest(place:),
        encode: generic_unlock_request.encode,
        decode: generic_unlock_request.decode,
      )
    },
  )
}

pub fn generic_unlock_result_codec_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x0985: a result of 3 bits, in one byte.
  list.each([0, 1, 2, 3, 7], fn(result) {
    message_support.assert_codec(
      name: "the result",
      body: message_support.packed([#(3, result)]),
      value: GenericUnlockResult(result:),
      encode: generic_unlock_result.encode,
      decode: generic_unlock_result.decode,
    )
  })
  assert generic_unlock_result.encode(GenericUnlockResult(result: 8))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 3, value: 8))
    as "a result of 4 bits does not fit the 3 bits of the client's reader"
  // 0x0982: one entry id of 14 bits, as the client's reader 0x14007a530 reads it.
  list.each([1, 101, 251, 0x3FFF], fn(entry_id) {
    message_support.assert_codec(
      name: "the entry",
      body: message_support.packed([#(14, entry_id)]),
      value: GenericUnlockAdded(entry_id:),
      encode: generic_unlock_added.encode,
      decode: generic_unlock_added.decode,
    )
  })
  assert generic_unlock_added.encode(GenericUnlockAdded(entry_id: 0x4000))
    == Error(bit_stream.ValueDoesNotFit(
      field: "entry_id",
      bits: 14,
      value: 0x4000,
    ))
    as "an entry id of 15 bits does not fit the 14 bits of the client's reader"
  // 0x0981: a 32-bit count, then that many 32-bit entry ids.
  list.each(
    [
      #("no entry", []),
      #("one entry", [101]),
      #("three entries", [101, 210, 0x0102_0304]),
    ],
    fn(case_) {
      let #(name, entry_ids) = case_
      message_support.assert_codec(
        name:,
        body: message_support.counted(
          count_bits: 32,
          entries: list.map(entry_ids, fn(id) { [#(32, id)] }),
        ),
        value: GenericUnlockList(entry_ids:),
        encode: generic_unlock_list.encode,
        decode: generic_unlock_list.decode,
      )
    },
  )
}
