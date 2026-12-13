//// The day's rotation essence the client lists in a quest's reward window (message 0x07CA).

import genesis_prime/data/message/reward_rotation_entry.{
  type RewardRotationEntry,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_rotation_content.{
  type RewardRotationContent,
}
import genesis_prime/platform/socket/frame.{type Frame}

/// The rows of the RewardRotationContent table, which the rotation lists by content type.
pub fn content_rows(
  tables tables: table_store.Tables,
) -> List(RewardRotationContent) {
  reward_rotation_content.all(tables)
}

/// The entries the client is told for a request of `content_type` by a character of `level`:
/// none until the rotation is built.
pub fn entries(
  tables _tables: table_store.Tables,
  level _level: Int,
  told_reset _told_reset: Int,
  ms_left _ms_left: Int,
  content_type _content_type: Int,
) -> List(RewardRotationEntry) {
  []
}

/// The frame that carries `entries`: one 0x07CA, or none when there are no entries.
pub fn frames(
  tables _tables: table_store.Tables,
  level _level: Int,
  told_reset _told_reset: Int,
  ms_left _ms_left: Int,
  content_type _content_type: Int,
) -> List(Frame) {
  []
}
