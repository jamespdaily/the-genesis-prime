//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06B5 (path_episode_progress), server to client: gives the client
//// one path episode and the progress of its missions; the client replaces any
//// earlier copy of that episode, so the server sends an episode the client
//// holds again only after message 0x06B4 dropped it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6b5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress,
}
import gleam/result

/// The message's number.
pub const message_id = 0x06B5

/// The body of message 0x06B5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathEpisodeProgress {
  PathEpisodeProgress(path_episode_id: Int, missions: List(PathMissionProgress))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathEpisodeProgress) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("path_episode_id", message.path_episode_id, 14)
  |> bit_stream.write_array(
    "missions",
    message.missions,
    16,
    path_mission_progress.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathEpisodeProgress, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(path_episode_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(missions, reader) <- result.try(bit_stream.read_array(
    reader,
    16,
    path_mission_progress.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathEpisodeProgress(path_episode_id:, missions:))
}
