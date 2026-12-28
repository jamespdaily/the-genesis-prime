//// The codec of the generic unlock messages: the client's request (0x0400), the entry the server
//// grants (0x0982), the result (0x0985) and the list of entries the account holds (0x0981).
//// Expected bytes are the fact file's, laid out from the widths the client's own readers and
//// writers give, not from the codec under test.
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
import support/message_support
import tools/owned_test

/// The bytes are the ones the fact records state, from the widths of the client's own readers
/// and writer.
pub fn each_generic_unlock_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_vector(
    name: "opcode.0x400",
    body: message_support.hex("01 08 06 04 02 00"),
    value: GenericUnlockRequest(place: ItemPlace(
      location: 1,
      bag_index: 0x0102_0304,
    )),
    encode: generic_unlock_request.encode,
    decode: generic_unlock_request.decode,
  )
  message_support.assert_vector(
    name: "opcode.0x981",
    body: message_support.hex("03000000 65000000 d2000000 9e000000"),
    value: GenericUnlockList(entry_ids: [101, 210, 158]),
    encode: generic_unlock_list.encode,
    decode: generic_unlock_list.decode,
  )
  message_support.assert_vector(
    name: "opcode.0x982",
    body: message_support.hex("fb 00"),
    value: GenericUnlockAdded(entry_id: 251),
    encode: generic_unlock_added.encode,
    decode: generic_unlock_added.decode,
  )
  message_support.assert_vector(
    name: "opcode.0x985",
    body: message_support.hex("01"),
    value: GenericUnlockResult(result: 1),
    encode: generic_unlock_result.encode,
    decode: generic_unlock_result.decode,
  )
  assert generic_unlock_result.encode(GenericUnlockResult(result: 8))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 3, value: 8))
    as "a result of 4 bits does not fit the 3 bits of the client's reader"
  assert generic_unlock_added.encode(GenericUnlockAdded(entry_id: 0x4000))
    == Error(bit_stream.ValueDoesNotFit(
      field: "entry_id",
      bits: 14,
      value: 0x4000,
    ))
    as "an entry id of 15 bits does not fit the 14 bits of the client's reader"
}
