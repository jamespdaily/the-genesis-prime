//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07D3 (reward_tracks_reload), server to client: the player's reward tracks.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/reward_track_entry.{type RewardTrackEntry}

/// The message's number.
pub const message_id = 0x07D3

/// The body of message 0x07D3, its fields in wire order.
pub type RewardTracksReload {
  RewardTracksReload(tracks: List(RewardTrackEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: RewardTracksReload) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(RewardTracksReload, DecodeError) {
  Error(bit_stream.EndOfData)
}
