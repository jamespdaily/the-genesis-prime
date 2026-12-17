//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x071C (random_roll_result), server to client: a random roll's
//// result, which the client prints in chat as '<name> rolls <result>
//// (<low>-<high>)' for the roller whose identity is the player's own (or a
//// member of the player's current group); the client does not check the result
//// against the bounds. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x71c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x071C

/// The body of message 0x071C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RandomRollResult {
  RandomRollResult(
    realm: Int,
    character_id: Int,
    min: Int,
    max: Int,
    result: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RandomRollResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("min", message.min, 32)
  |> bit_stream.write_unsigned("max", message.max, 32)
  |> bit_stream.write_unsigned("result", message.result, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RandomRollResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(min, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(max, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RandomRollResult(realm:, character_id:, min:, max:, result:))
}
