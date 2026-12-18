//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x071B (random_roll_request), client to server: the client asks for
//// a random roll from the slash commands random and roll: the roller's
//// identity and the result as zeros, the low bound and the high bound; it
//// sends only a low bound at most the high bound (unsigned) and a high bound
//// of 1,000,000 or less, so the server answers with message 0x071C. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x71b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x071B

/// The body of message 0x071B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RandomRollRequest {
  RandomRollRequest(
    realm: Int,
    character_id: Int,
    min: Int,
    max: Int,
    result: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RandomRollRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("min", message.min, 32)
  |> bit_stream.write_unsigned("max", message.max, 32)
  |> bit_stream.write_unsigned("result", message.result, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RandomRollRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(min, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(max, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RandomRollRequest(realm:, character_id:, min:, max:, result:))
}
