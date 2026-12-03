//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one reward track of the player's Contracts window.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

/// The record's fields in wire order.
pub type RewardTrackEntry {
  RewardTrackEntry(
    reward_track_id: Int,
    points: Int,
    claimed_milestones: Int,
    field_5: Int,
    reward_ids: List(Int),
    active: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record _record: RewardTrackEntry,
) -> Writer {
  writer
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  _reader: Reader,
) -> Result(#(RewardTrackEntry, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
