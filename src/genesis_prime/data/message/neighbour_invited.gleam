//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0514 (neighbour_invited), server to client: another player
//// invites this one as a neighbour: the inviter's identity and name, which the
//// client holds in place of any earlier invite. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x514` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0514

/// The body of message 0x0514, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NeighbourInvited {
  NeighbourInvited(realm_id: Int, character_id: Int, name: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NeighbourInvited) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NeighbourInvited, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NeighbourInvited(realm_id:, character_id:, name:))
}
