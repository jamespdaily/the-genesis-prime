//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one reward track as messages 0x07CD and
//// 0x07D3 carry it: the RewardTrack id, the points earned, the mask of claimed
//// milestones (bit i set: milestone i claimed), a value only a child track's
//// IsUnlocked reads, the RewardTrackRewards id of each milestone in milestone
//// order (counted by the count the wire carries before the value, which the
//// encoder writes from the list) and the active bit that makes it the active
//// track of its type. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x7cd` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type RewardTrackEntry {
  RewardTrackEntry(
    reward_track_id: Int,
    points: Int,
    claimed_milestones: Int,
    /// Open: What does a child reward track's IsUnlocked read in this value?
    /// Only a child track's IsUnlocked reads it (opcode.0x7cd); the Loyalty
    /// tracks that have a parent are not sent yet.
    /// Safe by `RewardTrack.contract_tracks_have_no_parent`: the client's code
    /// gives this field no use the server needs, and that fact shows its value
    /// is safe.
    field_5: Int,
    reward_ids: List(Int),
    active: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: RewardTrackEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("reward_track_id", record.reward_track_id, 14)
  |> bit_stream.write_unsigned("points", record.points, 32)
  |> bit_stream.write_unsigned(
    "claimed_milestones",
    record.claimed_milestones,
    32,
  )
  |> bit_stream.write_length("reward_id_count", record.reward_ids, 32)
  |> bit_stream.write_unsigned("field_5", record.field_5, 32)
  |> bit_stream.write_unsigned_array_like(
    "reward_ids",
    record.reward_ids,
    record.reward_ids,
    32,
  )
  |> bit_stream.write_unsigned("active", record.active, 1)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(RewardTrackEntry, Reader), DecodeError) {
  use #(reward_track_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(points, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(claimed_milestones, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(reward_id_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(reward_ids, reader) <- result.try(
    bit_stream.read_unsigned_array_counted(reader, reward_id_count, 32),
  )
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  Ok(#(
    RewardTrackEntry(
      reward_track_id:,
      points:,
      claimed_milestones:,
      field_5:,
      reward_ids:,
      active:,
    ),
    reader,
  ))
}
