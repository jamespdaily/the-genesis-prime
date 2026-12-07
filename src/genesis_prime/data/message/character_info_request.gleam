//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0597 (character_info_request), client to server: the client asks
//// for the info of the character with this realm and id: the kind says which
//// lookup the answer feeds (opcode.0x597.kinds: kinds 0, 4, 5, 8, 9 and 10
//// look up a name, kinds 1 to 4 an info record, and a friend entry asks with
//// kind 2, 3 or 1), and the world server answers with 0x0598 or 0x0599; the
//// client's writer masks the kind to 4 bits, so every kind of 0 to 15 is a
//// valid value; the client never asks again when no answer comes
//// (opcode.0x597.no_answer). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x597` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0597

/// The body of message 0x0597, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CharacterInfoRequest {
  CharacterInfoRequest(kind: Int, realm: Int, character_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CharacterInfoRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("kind", message.kind, 4)
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CharacterInfoRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CharacterInfoRequest(kind:, realm:, character_id:))
}
