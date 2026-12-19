//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07D5 (reward_track_progress), server to client: the progress of a
//// reward track the player already holds: the client stores the points, the
//// claimed-milestones mask and the third value, raises RewardTrackUpdated,
//// shows a points-gained floater when the points rose on a track that is not a
//// Loyalty track, and with the active bit makes the track its type's active
//// track; a track the player does not hold is ignored. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x7d5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x07D5

/// The body of message 0x07D5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RewardTrackProgress {
  RewardTrackProgress(
    reward_track_id: Int,
    points: Int,
    claimed_milestones: Int,
    /// Open: What does a child reward track's IsUnlocked read in this value?
    /// Only a child track's IsUnlocked reads it (opcode.0x7cd); the Loyalty
    /// tracks that have a parent are not sent.
    /// Safe by `RewardTrack.contract_tracks_have_no_parent`: the client's code
    /// gives this field no use the server needs, and that fact shows its value
    /// is safe.
    field_4: Int,
    active: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RewardTrackProgress) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("reward_track_id", message.reward_track_id, 14)
  |> bit_stream.write_unsigned("points", message.points, 32)
  |> bit_stream.write_unsigned(
    "claimed_milestones",
    message.claimed_milestones,
    32,
  )
  |> bit_stream.write_unsigned("field_4", message.field_4, 32)
  |> bit_stream.write_unsigned("active", message.active, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RewardTrackProgress, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(reward_track_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(points, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(claimed_milestones, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RewardTrackProgress(
    reward_track_id:,
    points:,
    claimed_milestones:,
    field_4:,
    active:,
  ))
}
