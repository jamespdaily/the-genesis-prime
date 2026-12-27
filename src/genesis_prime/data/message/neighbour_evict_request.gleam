//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0515 (neighbour_evict_request), client to server: the client
//// evicts a neighbour, named by an identity or by a name. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x515` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0515

/// The body of message 0x0515, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NeighbourEvictRequest {
  NeighbourEvictRequest(realm_id: Int, character_id: Int, name: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NeighbourEvictRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NeighbourEvictRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NeighbourEvictRequest(realm_id:, character_id:, name:))
}
