//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05C6 (finder_match_joined), server to client: the player joined a
//// match. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x5c6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05C6

/// The body of message 0x05C6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderMatchJoined {
  FinderMatchJoined(matching_game_map_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderMatchJoined) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "matching_game_map_id",
    message.matching_game_map_id,
    14,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderMatchJoined, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(matching_game_map_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderMatchJoined(matching_game_map_id:))
}
