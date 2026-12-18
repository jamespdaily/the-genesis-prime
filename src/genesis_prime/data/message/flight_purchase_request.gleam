//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00FF (flight_purchase_request), client to server: the client buys
//// a taxi flight or takes a shuttle: the ids of the TaxiRoute rows of the
//// route chain from the vendor's node to the destination in flying order, in
//// the order the client's own cheapest-path search found them; it carries no
//// price and no node id, so the server checks the chain and charges its own
//// price. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0xff` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00FF

/// The body of message 0x00FF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FlightPurchaseRequest {
  FlightPurchaseRequest(route_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FlightPurchaseRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("route_ids", message.route_ids, 16, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FlightPurchaseRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(route_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    16,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FlightPurchaseRequest(route_ids:))
}
