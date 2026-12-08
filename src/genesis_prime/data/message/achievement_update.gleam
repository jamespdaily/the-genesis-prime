//// A stub: the generated codec of message 0x00AF replaces this module.

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x00AF

pub type AchievementUpdate {
  AchievementUpdate(remove: Int, entries: List(AchievementEntry))
}

pub fn encode(_message: AchievementUpdate) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x00AF is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(AchievementUpdate, DecodeError) {
  panic as "the codec of 0x00AF is not generated yet"
}
