//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// record `achievement_entry`.

/// One entry of 0x00AE: an Achievement id, the two progress words and the completion time.
pub type AchievementEntry {
  AchievementEntry(
    achievement_id: Int,
    word_a: Int,
    word_b: Int,
    completed_filetime: Int,
  )
}
