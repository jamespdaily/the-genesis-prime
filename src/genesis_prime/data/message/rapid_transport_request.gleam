//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0141 (rapid_transport_request), client to server: the client asks
//// for a rapid transport to a taxi node: the TaxiNode id and its own id for
//// the cast of the transport spell; it carries no fare and no place, so the
//// server checks the node and charges its own fare. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x141` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0141

/// The body of message 0x0141, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RapidTransportRequest {
  RapidTransportRequest(taxi_node_id: Int, client_cast_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RapidTransportRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("taxi_node_id", message.taxi_node_id, 14)
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RapidTransportRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(taxi_node_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RapidTransportRequest(taxi_node_id:, client_cast_id:))
}
