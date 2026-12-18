//// The flight purchase request 0x00FF against bytes packed by hand from the client's layout
//// (`opcode.0xff`). The writer 0x140089490 writes a count of 32 bits, then that many TaxiRoute
//// ids of 32 bits each, so a body of n routes is 4 + 4n bytes. Each vector was packed by hand
//// under the bit stream's rule, the least significant bit of the first byte first, and shares no
//// code with the codec. The bytes decode to the values, the values encode back to them, every
//// shorter run of the bytes ends inside a field, and a random list of ids goes through the
//// codec and back.

import genesis_prime/data/message/flight_purchase_request.{FlightPurchaseRequest}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

pub fn message_0xff_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(20_000)
  assert flight_purchase_request.message_id == 0x00FF
    as "opcode.0xff: the request is message 0xff"
  let vectors = [
    #("no route: a count of 0", "00 00 00 00", []),
    #("the shuttle's one route, 11", "01 00 00 00 0b 00 00 00", [11]),
    #(
      "two routes with every byte distinct",
      "02 00 00 00 07 00 00 00 04 03 02 01",
      [7, 0x01020304],
    ),
  ]
  list.each(vectors, fn(vector) {
    let #(name, hex, route_ids) = vector
    message_support.assert_codec(
      name: "opcode.0xff, " <> name,
      body: message_support.hex(hex),
      value: FlightPurchaseRequest(route_ids:),
      encode: flight_purchase_request.encode,
      decode: flight_purchase_request.decode,
    )
  })
  use route_ids <- qcheck.given(
    message_support.few(message_support.unsigned_of(32)),
  )
  let request = FlightPurchaseRequest(route_ids:)
  assert flight_purchase_request.encode(request)
    |> message_support.result_decode(flight_purchase_request.decode)
    == Ok(request)
    as "a request goes through the codec and back"
}
