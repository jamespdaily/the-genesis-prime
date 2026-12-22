//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x009B (cast_ability_at_point), client to server: the client casts
//// the spell of an ability bag slot at a point the player placed on the
//// ground, for a spell of targeting kind 4 alone: its own id for the cast (the
//// counter of 0x9a), the bag index, then the point's position; it carries no
//// target unit and no press bit. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x9b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x009B

/// The body of message 0x009B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CastAbilityAtPoint {
  CastAbilityAtPoint(
    client_cast_id: Int,
    bag_index: Int,
    x: Int,
    y: Int,
    z: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CastAbilityAtPoint) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.write_unsigned("bag_index", message.bag_index, 16)
  |> bit_stream.write_float32_bits("x", message.x)
  |> bit_stream.write_float32_bits("y", message.y)
  |> bit_stream.write_float32_bits("z", message.z)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CastAbilityAtPoint, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(bag_index, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CastAbilityAtPoint(client_cast_id:, bag_index:, x:, y:, z:))
}
