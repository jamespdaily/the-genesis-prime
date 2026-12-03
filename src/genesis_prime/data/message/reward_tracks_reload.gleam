//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07D3 (reward_tracks_reload), server to client: all the player's
//// reward tracks: the client drops the tracks it held, stores each entry as
//// 0x07CD does (an entry with the active bit becomes its type's active track)
//// and raises RewardTracksLoaded, which the Contracts window's reward bars
//// wait for. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x7d3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/reward_track_entry.{type RewardTrackEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x07D3

/// The body of message 0x07D3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RewardTracksReload {
  RewardTracksReload(tracks: List(RewardTrackEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RewardTracksReload) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "tracks",
    message.tracks,
    32,
    reward_track_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RewardTracksReload, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(tracks, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    reward_track_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RewardTracksReload(tracks:))
}
