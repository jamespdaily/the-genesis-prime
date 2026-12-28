//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05D1 (finder_kick_vote_start), client to server: the player
//// menu's Vote to kick, or /votekick: a vote to kick the named player starts.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x5d1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05D1

/// The body of message 0x05D1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderKickVoteStart {
  FinderKickVoteStart(realm_id: Int, character_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderKickVoteStart) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 13)
  |> bit_stream.write_unsigned("character_id", message.character_id, 63)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderKickVoteStart, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 13))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 63))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderKickVoteStart(realm_id:, character_id:))
}
