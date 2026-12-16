//// A character's saved checklist is in the client's achievement list after a relog, through the real
//// store. Expected values come from these places.
//// - The client's list holds only what a 0xAE told it (`opcode.0xae`, reader `0x14008c4d0`): the
////   next login's load gives the store's rows back, and the play sends them in one 0xAE, an entry
////   with the achievement id, word A, word B and the completion time as saved.
//// - A checklist keeps its bits 0 to 31 in word A and 32 to 63 in word B (`opcode.0xae`); the client
////   counts the set bits of both words (`0x14048c3d0`), so the row keeps bit 31 of word B
////   (0x80000000) and the play sends it back in word B.
//// - Achievement 1059 is a checklist row of the client's table (type 6, `table_rows -- Achievement`)
////   which the committed rows hold.
//// - The save here is the store's own request, made the stored character's own by
////   `through_the_store`. A counted row (type 2 of value 3) keeps its count in word A with the time 0
////   (`GetNumCompleted` 0x14048c3d0), and the next event continues from the word the load gives.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/achievement_earn
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/platform/store/store.{
  Achievements, AchievementsSaved, ForAchievements, HeldAchievement,
  SaveAchievements,
}
import platform/store/account_store_support
import support/achievement_support
import support/character_support
import support/character_tables
import support/quest_plan_support
import tools/owned_test

pub fn a_saved_checklist_is_in_the_client_list_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let checklist =
    HeldAchievement(
      achievement_id: 1059,
      word_a: 0x00000005,
      word_b: 0x80000000,
      completed_filetime: 0,
    )
  // The first login: the store saves the checklist.
  let answer =
    store_support.through_the_store(
      stored:,
      request: Achievements(
        SaveAchievements(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: character_support.epoch(number: 1),
          changes: [checklist],
        ),
      ),
    )
  assert answer == ForAchievements(AchievementsSaved)
    as "the store saves the entry"
  // The relog: the next login's load gives the row back, and the play sends it in a 0xAE.
  assert store_support.achievements_found(stored:) == [checklist]
    as "the next login's load holds the entry the store saved"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  assert listing.entries
    == [
      AchievementEntry(
        achievement_id: 1059,
        word_a: 0x00000005,
        word_b: 0x80000000,
        completed_filetime: 0,
      ),
    ]
    as "the list holds the checklist with bit 31 of word B, as saved"
  account_store_support.stop(stored.store)
}

/// A part-way count of a counted row is saved, comes back in the 0xAE as saved and the next kill
/// continues it: word A of a type 2 row of value 3 held at 2 is completed by one more.
pub fn a_part_way_count_is_saved_loaded_and_continued_by_the_next_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: [
      achievement_support.AddedGroup(
        target_group_id: 30_001,
        type_id: 1,
        words: [73_464],
      ),
    ],
    listed: [
      achievement_support.group_listing(id: 20_001, group: 30_001, value: 3),
    ],
  )
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let counted = achievement_support.ticked(id: 20_001, word_a: 2)
  let answer =
    store_support.through_the_store(
      stored:,
      request: Achievements(
        SaveAchievements(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: character_support.epoch(number: 1),
          changes: [counted],
        ),
      ),
    )
  assert answer == ForAchievements(AchievementsSaved)
    as "the store saves the part-way count"
  let found = store_support.achievements_found(stored:)
  assert found == [counted] as "the next login's load holds word A 2 as saved"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  assert listing.entries
    == [
      AchievementEntry(
        achievement_id: 20_001,
        word_a: 2,
        word_b: 0,
        completed_filetime: 0,
      ),
    ]
    as "the list holds word A 2 as saved, with no time"
  let kill =
    achievement_earn.KilledUnit(unit: quest_plan_support.unit_of(
      tables:,
      creature: 73_464,
    ))
  assert achievement_support.earn_by(
      tables:,
      held: found,
      subjects: [kill],
      asker: achievement_support.exile(level: 10),
    ).changes
    == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "the next kill continues the count to 3 and completes the row"
  account_store_support.stop(stored.store)
}
