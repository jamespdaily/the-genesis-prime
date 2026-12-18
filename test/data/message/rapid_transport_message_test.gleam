//// The message of a press of a rapid transport node in the taxi map: 0x141 (the client tells the
//// server which node it asked for, with the cast id it minted). Expected values come from these
//// places.
//// - `opcode.0x141`, writer 0x14007ab80: a 14-bit TaxiNode id, then the 32-bit client cast id.
////   The bit stream puts each field from the lowest bit up (`message_support.packed`), so the
////   body is the widths of the client's code, and the bytes owe nothing to the codec under test.
////   Worked by hand for node 195 and cast id 7: 7 shifted up 14 bits is 114688, and adding the
////   node 195 gives 114883, which is 0x1C0C3 in the low three bytes of a 46-bit value, so six
////   bytes: 0xC3, 0xC0, 0x01, 0, 0, 0. For node 195 and cast id 41: 41 shifted up 14 bits is
////   671744, and adding 195 gives 671939, which is 0xA40C3, so 0xC3, 0x40, 0x0A, 0, 0, 0.
////   The largest node 16383 with cast id 7 is 131071, 0x1FFFF, so 0xFF, 0xFF, 0x01, 0, 0, 0.
////
//// Gap: no vector is a client's or a recording's bytes.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import qcheck
import support/message_support
import tools/owned_test

const largest_14_bit_value = 16_383

const largest_32_bit_value = 4_294_967_295

pub fn message_0x141_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  assert message_support.packed([#(14, 195), #(32, 7)])
    == <<0xC3, 0xC0, 0x01, 0, 0, 0>>
    as "the hand-worked bytes: a 14-bit node id then a 32-bit cast id, six bytes"
  assert message_support.packed([#(14, 195), #(32, 41)])
    == <<0xC3, 0x40, 0x0A, 0, 0, 0>>
    as "the hand-worked bytes of cast id 41"
  assert message_support.packed([#(14, largest_14_bit_value), #(32, 7)])
    == <<0xFF, 0xFF, 0x01, 0, 0, 0>>
    as "the hand-worked bytes of the largest node id"
  message_support.assert_codec(
    name: "0x141 for node 195 and cast id 7",
    body: <<0xC3, 0xC0, 0x01, 0, 0, 0>>,
    value: RapidTransportRequest(taxi_node_id: 195, client_cast_id: 7),
    encode: rapid_transport_request.encode,
    decode: rapid_transport_request.decode,
  )
  message_support.assert_codec(
    name: "0x141 for node 195 and cast id 41",
    body: <<0xC3, 0x40, 0x0A, 0, 0, 0>>,
    value: RapidTransportRequest(taxi_node_id: 195, client_cast_id: 41),
    encode: rapid_transport_request.encode,
    decode: rapid_transport_request.decode,
  )
  message_support.assert_codec(
    name: "0x141 for the largest node id and cast id 7",
    body: <<0xFF, 0xFF, 0x01, 0, 0, 0>>,
    value: RapidTransportRequest(
      taxi_node_id: largest_14_bit_value,
      client_cast_id: 7,
    ),
    encode: rapid_transport_request.encode,
    decode: rapid_transport_request.decode,
  )
  assert rapid_transport_request.encode(RapidTransportRequest(
      taxi_node_id: 16_384,
      client_cast_id: 7,
    ))
    == Error(bit_stream.ValueDoesNotFit("taxi_node_id", 14, 16_384))
    as "a node id of 15 bits does not fit the client's 14-bit field"
  assert rapid_transport_request.encode(RapidTransportRequest(
      taxi_node_id: 195,
      client_cast_id: 0x1_0000_0000,
    ))
    == Error(bit_stream.ValueDoesNotFit("client_cast_id", 32, 0x1_0000_0000))
    as "a value of 33 bits does not fit the client's 32-bit field"
  use #(taxi_node_id, client_cast_id) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: largest_14_bit_value),
    qcheck.bounded_int(from: 0, to: largest_32_bit_value),
  ))
  message_support.assert_codec(
    name: "0x141 over any node id and cast id",
    body: message_support.packed([#(14, taxi_node_id), #(32, client_cast_id)]),
    value: RapidTransportRequest(taxi_node_id:, client_cast_id:),
    encode: rapid_transport_request.encode,
    decode: rapid_transport_request.decode,
  )
}
