//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06BF (path_current_episode), server to client: sets the player's
//// current path episode (0 clears it); the client builds the episode when it
//// is new, makes it current and raises PlayerPathRefresh. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6bf` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06BF

/// The body of message 0x06BF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathCurrentEpisode {
  PathCurrentEpisode(
    /// Open: What do the first 15 bits carry? The reader 0x14008d850 reads them
    /// and the handler 0x14056ea80 never uses them.
    field_1: Int,
    path_episode_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathCurrentEpisode) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("field_1", message.field_1, 15)
  |> bit_stream.write_unsigned("path_episode_id", message.path_episode_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathCurrentEpisode, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(field_1, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(path_episode_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathCurrentEpisode(field_1:, path_episode_id:))
}
