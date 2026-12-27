//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0518 (neighbour_level_request), client to server: the client sets
//// the level of a neighbour, named by an identity or by a name; the typed
//// command sends any number. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x518` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import gleam/result

/// The message's number.
pub const message_id = 0x0518

/// The body of message 0x0518, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NeighbourLevelRequest {
  NeighbourLevelRequest(
    realm_id: Int,
    character_id: Int,
    name: String,
    level: NeighbourLevel,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NeighbourLevelRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned(
    "level",
    neighbour_level.to_value(message.level),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NeighbourLevelRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let level = neighbour_level.from_value(level)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NeighbourLevelRequest(realm_id:, character_id:, name:, level:))
}
