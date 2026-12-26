//// A turn-in's achievement entries on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract in the doc comments of `TurnInQuest`, `SaveAchievements` and `AchievementsAnswer`
////   (`genesis_prime/platform/store/store`): the turn-in's quest, rewards and achievement entries
////   are saved together, all or none, only while the character's epoch is the request's and the
////   place's save sequence is new; an entry the row already holds changes nothing and is no
////   refusal; a check that refuses a row is answered by its name and rolls the whole turn-in back.
//// - The entry is what the client's 0xAE list carries (`opcode.0xae`, reader `0x14008c4d0`): an
////   Achievement id, two 32-bit words and a 64-bit completion time. The table's checks keep each
////   word within 0 to 4294967295.
//// - `save_place.sql`: a save sequence that is not newer than the stored one changes nothing, so
////   the exact request again is refused before any achievement statement runs.
//// - The character holds no credits, and the turn-in sets them from 0 to 0 and makes no stack,
////   so each row below tests the achievements and the quest, not the rewards.
//// - A turn-in's tradeskill entry is in the same transaction (`TurnInQuest`): the replay and the
////   stale epoch below carry one, which they leave as the contract says (a replay changes no row,
////   a refusal rolls it back with the rest). The check on its experience is in
////   `turn_in_tradeskill_store_test`.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/platform/store/store.{
  type AccountId, Achievements, AchievementsSaved, CharacterLoaded, CompletedRow,
  ForAchievements, ForItems, HeldAchievement, ItemsNotSaved, SaveAchievements,
  SaveRefused, TurnedIn,
}
import gleam/list
import platform/store/account_store_support.{type Store}
import support/achievement_support
import support/character_support
import tools/owned_test

const word_a_check = "character_achievement_word_a_in_range"

/// A completion time past 2^32 (100 ns ticks since 1601: a day of late 2026).
const a_filetime = 134_410_736_000_000_000

/// The quest the turn-ins complete.
const quest_id = 10_520

/// A tradeskill entry a turn-in carries: Tradeskill 1 with 40 experience, active.
const an_entry =
  store.HeldTradeskill(tradeskill_id: 1, experience: 40, active: True)

/// The one answer of a saved turn-in that holds no credits and makes no stack.
fn saved() -> store.Answer {
  ForItems(TurnedIn(credits: 0, made: [], account_currencies: []))
}

/// A turn-in of the quest under the login's epoch and the save sequence, carrying these achievement
/// entries.
fn turn_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  achievements achievements: List(store.HeldAchievement),
) -> store.Answer {
  turn_in_holding(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    tradeskills: [],
    achievements:,
  )
}

/// `turn_in` that also carries these tradeskill entries.
fn turn_in_holding(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: account_store_support.turn_in_request(
      account:,
      character_id: store.character_id(character_id),
      epoch:,
      sequence:,
      quests: [CompletedRow(quest_id:, at: 1_700_000_000)],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      credits_held: 0,
      credits_after: 0,
      currencies: [],
      placed: [],
      reputations: [],
      account_currencies: [],
      tradeskills:,
      achievements:,
      path_experience: character_support.no_path_experience,
    ),
  )
}

/// The quest rows and the achievement entries a load of the character gives. A load raises the
/// epoch, so a request after it is made under a new login's epoch.
fn stored(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(List(store.QuestRow), List(store.HeldAchievement)) {
  let assert CharacterLoaded(quests:, achievements:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  #(quests, achievements)
}

/// A login of the character: the epoch a request is made under.
fn login(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Int {
  account_store_support.login(
    store:,
    account:,
    character_id: store.character_id(character_id),
  ).0
}

/// An entry that ticks one slot of a checklist: the bit 2 of word A.
fn ticked(id id: Int) -> store.HeldAchievement {
  achievement_support.ticked(id:, word_a: 4)
}

/// An entry of a complete checklist of two slots.
fn complete(id id: Int) -> store.HeldAchievement {
  achievement_support.held(id:, word_a: 3, completed: a_filetime)
}

pub fn a_turn_in_saves_quest_and_achievements_in_one_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let entries = [ticked(id: 1059), complete(id: 1060)]
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: entries,
    )
    == saved()
    as "a turn-in with two entries is saved"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == entries
    as "the table holds each entry whole, the words and the completion time"
  assert stored(store:, account:, character_id: mine)
    == #([CompletedRow(quest_id:, at: 1_700_000_000)], entries)
    as "the next load gives the quest row and the entries the same save wrote"
  account_store_support.stop(store)
}

pub fn a_stale_epoch_rolls_back_the_quest_and_the_achievement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let older = login(store:, account:, character_id: mine)
  let epoch = login(store:, account:, character_id: mine)
  assert older < epoch as "the second login raised the epoch"
  assert turn_in_holding(
      store:,
      account:,
      character_id: mine,
      epoch: older,
      sequence: 1,
      tradeskills: [an_entry],
      achievements: [ticked(id: 1059)],
    )
    == ForItems(ItemsNotSaved)
    as "a turn-in under an epoch an older login held is not saved"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "no achievement row was written"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [account_store_support.cooking]
    as "no tradeskill row was written either: it is rolled back with the rest"
  assert stored(store:, account:, character_id: mine) == #([], [])
    as "and no quest row: the quest and the entries stand or fall together"
  let current = login(store:, account:, character_id: mine)
  assert turn_in_holding(
      store:,
      account:,
      character_id: mine,
      epoch: current,
      sequence: 1,
      tradeskills: [an_entry],
      achievements: [ticked(id: 1059)],
    )
    == saved()
    as "the same turn-in under the login's own epoch is saved: the refusal left nothing behind"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == [ticked(id: 1059)]
    as "and it writes the entry"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [an_entry, account_store_support.cooking]
    as "and the tradeskill row"
  account_store_support.stop(store)
}

pub fn a_refused_achievement_row_rolls_back_the_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let too_big =
    HeldAchievement(
      achievement_id: 1060,
      word_a: 4_294_967_296,
      word_b: 0,
      completed_filetime: 0,
    )
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: [ticked(id: 1059), too_big],
    )
    == ForItems(SaveRefused(constraint: word_a_check))
    as "a word above 4294967295 breaks the table's check, which the answer names"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "the entry before the refused one is not kept"
  assert stored(store:, account:, character_id: mine) == #([], [])
    as "and the quest row is not kept either"
  let epoch = login(store:, account:, character_id: mine)
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: [ticked(id: 1059)],
    )
    == saved()
    as "the refused attempt took no save sequence: the same sequence saves a turn-in whose entries are right"
  account_store_support.stop(store)
}

pub fn a_replayed_turn_in_changes_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let entries = [ticked(id: 1059), complete(id: 1060)]
  let request = fn() {
    turn_in_holding(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      tradeskills: [an_entry],
      achievements: entries,
    )
  }
  assert request() == saved() as "the first turn-in is saved"
  assert request() == ForItems(ItemsNotSaved)
    as "the exact request again is refused: its save sequence is not newer"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == entries
    as "the replay changed no achievement row"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [an_entry, account_store_support.cooking]
    as "and no tradeskill row: the entry is as the first turn-in wrote it"
  assert stored(store:, account:, character_id: mine)
    == #([CompletedRow(quest_id:, at: 1_700_000_000)], entries)
    as "and no quest row"
  account_store_support.stop(store)
}

pub fn a_fresh_turn_in_succeeds_when_the_achievement_row_already_matches_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let entries = [ticked(id: 1059)]
  let assert ForAchievements(AchievementsSaved) =
    account_store_support.ask(
      store:,
      request: Achievements(SaveAchievements(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch: character_support.epoch(number: epoch),
        changes: entries,
      )),
    )
    as "the row is stored before the turn-in"
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: entries,
    )
    == saved()
    as "a new turn-in whose entry the row already holds is saved: a row that matches is no refusal"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == entries
    as "the row is as it was"
  // One entry the row holds and one it does not: the matching one changes nothing, the other is
  // stored, and the turn-in is saved.
  let more = [ticked(id: 1059), complete(id: 1060)]
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 2,
      achievements: more,
    )
    == saved()
    as "a turn-in with a matching entry and a new one is saved"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == more
    as "the new entry is stored beside the one that matched"
  account_store_support.stop(store)
}

pub fn a_turn_in_with_no_achievement_changes_saves_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let held = [complete(id: 346)]
  let assert ForAchievements(AchievementsSaved) =
    account_store_support.ask(
      store:,
      request: Achievements(SaveAchievements(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch: character_support.epoch(number: epoch),
        changes: held,
      )),
    )
    as "a row is held before the turn-in"
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: [],
    )
    == saved()
    as "a turn-in that carries no entry is saved"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == held
    as "the rows the character held are as they were"
  assert stored(store:, account:, character_id: mine).0
    == [CompletedRow(quest_id:, at: 1_700_000_000)]
    as "and the quest row is saved"
  account_store_support.stop(store)
}

pub fn a_hidden_row_is_saved_and_loaded_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  // Achievement 7203 has the flag bit 2 (hidden): the store keeps its entry like any other.
  let hidden = ticked(id: 7203)
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      achievements: [hidden],
    )
    == saved()
    as "a turn-in whose entry is a hidden row's is saved"
  assert account_store_support.achievements_of(
      pool: store.pool,
      character_id: mine,
    )
    == [hidden]
    as "the table holds it"
  assert list.map(stored(store:, account:, character_id: mine).1, fn(entry) {
      entry.achievement_id
    })
    == [7203]
    as "the next load gives it back"
  account_store_support.stop(store)
}
