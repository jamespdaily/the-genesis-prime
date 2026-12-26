//// A character's achievement entries on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Expected values come from these places.
//// - The entry is what the client's 0xAE list carries (`opcode.0xae`, reader `0x14008c4d0`, entry
////   reader `0x14008c450`): an Achievement id, two 32-bit words (a counter's progress, or the
////   checklist's bits 0 to 31 in word A and 32 to 63 in word B) and a 64-bit completion time (a
////   Windows FILETIME, 0 while the achievement is not complete). The table keeps each word whole,
////   so 0 and 4294967295 are the ends of its range, and the time as one 64-bit number.
//// - The client keeps one entry for each Achievement id (`0x140643f00` makes the entry of an id
////   that has a row, and replaces the one it holds), so a character has one row for each id and a
////   second save of the id replaces the first.
//// - The store's contract in the doc comments of `SaveAchievements`, `AchievementsAnswer` and
////   `CharacterLoaded` (`genesis_prime/platform/store/store`): a save writes the entries all or
////   none, only while the character's epoch is the request's; an entry the row already holds
////   changes nothing, so a retry answers `AchievementsAlreadyStored`; a refusing check is answered
////   by its name; a load gives a character's own rows, in achievement id order. The store holds
////   any positive id: which ids the client has a row for is the rule's to decide when it sends the
////   list.
//// A save does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, Achievements, AchievementsAlreadyStored,
  AchievementsNotHeld, AchievementsRefused, AchievementsSaved, CharacterLoaded,
  ForAchievements, HeldAchievement, SaveAchievements,
}
import genesis_prime/platform/store/worker
import gleam/list
import platform/store/account_store_support.{type Store}
import tools/owned_test

const word_a_check = "character_achievement_word_a_in_range"

const word_b_check = "character_achievement_word_b_in_range"

const filetime_check = "character_achievement_completed_filetime_is_not_negative"

const id_check = "character_achievement_id_is_positive"

fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  changes changes: List(store.HeldAchievement),
) -> store.AchievementsAnswer {
  let assert ForAchievements(answer) =
    account_store_support.ask(
      store:,
      request: Achievements(SaveAchievements(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        changes:,
      )),
    )
    as "a save is answered with the answer of the achievements"
  answer
}

/// The rows the table holds for the character, in achievement id order, read without a load.
fn rows_of(
  store store: Store,
  character_id character_id: Int,
) -> List(store.HeldAchievement) {
  account_store_support.achievements_of(pool: store.pool, character_id:)
}

/// The held achievements a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(store.HeldAchievement) {
  let assert CharacterLoaded(achievements:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  achievements
}

fn counter(id id: Int, progress progress: Int) -> store.HeldAchievement {
  HeldAchievement(
    achievement_id: id,
    word_a: progress,
    word_b: 0,
    completed_filetime: 0,
  )
}

pub fn saved_rows_load_with_their_words_and_completion_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  // Each case is the words of an entry and its completion time: the ends of the 32-bit range and
  // the bit the client's checklist test reads last (bit 31 of a word), and a FILETIME past 2^32
  // (100 ns ticks since 1601: this value is a day of late 2026) beside 0 for an achievement not done.
  let cases = [
    #("both words 0, not complete", HeldAchievement(342, 0, 0, 0)),
    #("both words 1", HeldAchievement(346, 1, 1, 0)),
    #(
      "both words the highest 31-bit value",
      HeldAchievement(352, 0x7FFFFFFF, 0x7FFFFFFF, 0),
    ),
    #(
      "both words with bit 31 only",
      HeldAchievement(354, 0x80000000, 0x80000000, 0),
    ),
    #(
      "both words the highest, complete at a FILETIME past 2^32",
      HeldAchievement(1059, 0xFFFFFFFF, 0xFFFFFFFF, 134_410_736_000_000_000),
    ),
  ]
  list.each(cases, fn(row) {
    let #(label, entry) = row
    assert save(store:, account:, character_id: mine, epoch:, changes: [entry])
      == AchievementsSaved
      as label
  })
  assert rows_of(store:, character_id: mine)
    == list.map(cases, fn(row) { row.1 })
    as "the table holds each entry whole"
  assert loaded(store:, account:, character_id: mine)
    == list.map(cases, fn(row) { row.1 })
    as "the next load gives the five entries back, in achievement id order, with every word and the time"
  account_store_support.stop(store)
}

pub fn a_second_save_of_the_same_achievement_replaces_the_first_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      counter(id: 342, progress: 3),
    ])
    == AchievementsSaved
    as "the first save inserts the entry"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      counter(id: 342, progress: 5),
    ])
    == AchievementsSaved
    as "a second save of the id with other words is stored"
  assert rows_of(store:, character_id: mine) == [counter(id: 342, progress: 5)]
    as "the second save replaced the first: one row for the character and the id"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      counter(id: 342, progress: 5),
    ])
    == AchievementsAlreadyStored
    as "the same entry again is already stored, so a retry is safe"
  let done = HeldAchievement(342, 5, 0, 134_410_736_000_000_000)
  assert save(store:, account:, character_id: mine, epoch:, changes: [done])
    == AchievementsSaved
    as "the completion time of the same words is a change"
  assert rows_of(store:, character_id: mine) == [done]
    as "the row holds the completed entry and is still one row"
  account_store_support.stop(store)
}

pub fn a_complete_row_is_never_made_incomplete_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let day = 134_410_736_000_000_000
  // Each case: the row the store holds, the entry saved over it, the answer and the row after.
  let cases = [
    #(
      "a complete row and an incomplete entry: the row is left",
      HeldAchievement(342, 7, 0, day),
      HeldAchievement(342, 6, 0, 0),
      AchievementsAlreadyStored,
      HeldAchievement(342, 7, 0, day),
    ),
    #(
      "an incomplete row and a complete entry: stored",
      HeldAchievement(346, 3, 0, 0),
      HeldAchievement(346, 7, 0, day),
      AchievementsSaved,
      HeldAchievement(346, 7, 0, day),
    ),
    #(
      "a complete row and a complete entry of other words: stored",
      HeldAchievement(352, 3, 0, day),
      HeldAchievement(352, 7, 1, day + 1),
      AchievementsSaved,
      HeldAchievement(352, 7, 1, day + 1),
    ),
  ]
  list.each(cases, fn(row) {
    let #(label, held, entry, answer, after) = row
    assert save(store:, account:, character_id: mine, epoch:, changes: [held])
      == AchievementsSaved
      as label
    assert save(store:, account:, character_id: mine, epoch:, changes: [entry])
      == answer
      as label
    assert list.contains(rows_of(store:, character_id: mine), after) as label
  })
  account_store_support.stop(store)
}

pub fn a_save_with_an_old_epoch_is_refused_and_leaves_the_rows_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let first_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let later_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert first_epoch != later_epoch as "a later login raised the epoch"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      changes: [counter(id: 342, progress: 3)],
    )
    == AchievementsSaved
    as "the current login saves"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      changes: [counter(id: 342, progress: 9), counter(id: 346, progress: 1)],
    )
    == AchievementsNotHeld
    as "a save with the older epoch is not held"
  assert rows_of(store:, character_id: mine) == [counter(id: 342, progress: 3)]
    as "the stale save changed neither the row it names nor wrote its other entry"
  assert save(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch: later_epoch,
      changes: [counter(id: 346, progress: 1)],
    )
    == AchievementsNotHeld
    as "a character the account does not hold is not held either"
  assert rows_of(store:, character_id: mine) == [counter(id: 342, progress: 3)]
  account_store_support.stop(store)
}

pub fn a_character_loads_only_its_own_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let their_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  let mine_saved = [
    counter(id: 1059, progress: 7),
    counter(id: 342, progress: 3),
  ]
  assert save(store:, account:, character_id: mine, epoch:, changes: mine_saved)
    == AchievementsSaved
    as "the first character saves two entries"
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      changes: [counter(id: 342, progress: 8), counter(id: 346, progress: 1)],
    )
    == AchievementsSaved
    as "the second character saves an entry of the same id and another"
  assert loaded(store:, account:, character_id: mine)
    == [counter(id: 342, progress: 3), counter(id: 1059, progress: 7)]
    as "the first character loads its two entries only, in achievement id order"
  assert loaded(store:, account:, character_id: theirs)
    == [counter(id: 342, progress: 8), counter(id: 346, progress: 1)]
    as "the second character loads its own, with its own words for the shared id"
  account_store_support.stop(store)
}

pub fn a_word_below_0_or_above_4294967295_is_refused_by_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), word_a_check)
    as "the worker maps the word A check by its name"
  assert list.contains(worker.mapped_constraints(), word_b_check)
    as "and the word B check"
  assert list.contains(worker.mapped_constraints(), filetime_check)
    as "and the completion time check"
  assert list.contains(worker.mapped_constraints(), id_check)
    as "and the id check"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let refused = fn(entry, check, label) {
    assert save(store:, account:, character_id: mine, epoch:, changes: [entry])
      == AchievementsRefused(constraint: check)
      as label
  }
  refused(
    HeldAchievement(342, -1, 0, 0),
    word_a_check,
    "word A below 0 is refused by its check",
  )
  refused(
    HeldAchievement(342, 4_294_967_296, 0, 0),
    word_a_check,
    "word A past the client's 32-bit word is refused by its check",
  )
  refused(
    HeldAchievement(342, 0, -1, 0),
    word_b_check,
    "word B below 0 is refused by its check",
  )
  refused(
    HeldAchievement(342, 0, 4_294_967_296, 0),
    word_b_check,
    "word B past the client's 32-bit word is refused by its check",
  )
  refused(
    HeldAchievement(342, 0, 0, -1),
    filetime_check,
    "a completion time below 0 is refused by its check, the encoder never meets one",
  )
  refused(
    HeldAchievement(0, 0, 0, 0),
    id_check,
    "an achievement id of 0 is refused by its check",
  )
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      counter(id: 346, progress: 1),
      HeldAchievement(342, 0, 4_294_967_296, 0),
    ])
    == AchievementsRefused(constraint: word_b_check)
    as "the second entry of a save is refused by the check"
  assert rows_of(store:, character_id: mine) == []
    as "a refused save writes nothing, the first entry of a refused save included"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      HeldAchievement(342, 4_294_967_295, 4_294_967_295, 0),
    ])
    == AchievementsSaved
    as "the worker went on after the refusals, and the top of the range is stored"
  account_store_support.stop(store)
}
