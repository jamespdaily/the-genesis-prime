//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x00AE, which carries the player's achievement entries.

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x00AE

pub type AchievementList {
  AchievementList(entries: List(AchievementEntry))
}

pub fn encode(_message: AchievementList) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(AchievementList, DecodeError) {
  Error(bit_stream.EndOfData)
}
