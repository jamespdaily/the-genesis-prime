//// A turn-in's tradeskill entries on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract in the doc comments of `TurnInQuest` and `SaveTradeskills`
////   (`genesis_prime/platform/store/store`): the turn-in's quest, rewards and tradeskill entries are
////   saved together, all or none, only while the character's epoch is the request's; each entry is
////   written whole (its experience and whether it is active); a check that refuses a row is
////   answered by its name and rolls the whole turn-in back.
//// - `priv/migrations/0065_character_tradeskill.sql`: one row for each character and tradeskill,
////   with the checks that the tradeskill id is above 0 and the experience is 0 to 4294967295.
//// - The character holds no credits, and the turn-in sets them from 0 to 0 and makes no stack,
////   so each row below tests the tradeskills and the quest, not the rewards.
//// The replay and the stale epoch of a turn-in with a tradeskill entry are in
//// `turn_in_achievement_store_test`.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/platform/store/store.{
  type AccountId, CharacterLoaded, CompletedRow, ForItems, HeldTradeskill,
  SaveRefused, TurnedIn,
}
import platform/store/account_store_support.{type Store}
import support/character_support
import tools/owned_test

const experience_check = "character_tradeskill_experience_in_range"

const id_check = "character_tradeskill_id_is_positive"

/// The quest the turn-ins complete.
const quest_id = 10_520

/// The one answer of a saved turn-in that holds no credits and makes no stack.
fn saved() -> store.Answer {
  ForItems(TurnedIn(credits: 0, made: [], account_currencies: []))
}

fn entry(
  id id: Int,
  experience experience: Int,
  active active: Bool,
) -> store.HeldTradeskill {
  HeldTradeskill(tradeskill_id: id, experience:, active:)
}

/// A turn-in of the quest under the login's epoch and the save sequence, carrying these tradeskill
/// entries.
fn turn_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  tradeskills tradeskills: List(store.HeldTradeskill),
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
      achievements: [],
      path_experience: character_support.no_path_experience,
    ),
  )
}

/// The quest rows a load of the character gives. A load raises the epoch, so a request after it
/// is made under a new login's epoch.
fn quests_of(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(store.QuestRow) {
  let assert CharacterLoaded(quests:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  quests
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

pub fn a_turn_in_saves_tradeskill_experience_with_the_rest_in_one_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  // The character holds one entry before: the turn-in writes the entries it changes whole.
  let held = [entry(id: 12, experience: 7, active: True)]
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      tradeskills: held,
    )
    == saved()
    as "a turn-in with one entry is saved"
  let changes = [
    entry(id: 12, experience: 4_294_967_295, active: True),
    entry(id: 21, experience: 0, active: True),
    entry(id: 1, experience: 109, active: False),
  ]
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 2,
      tradeskills: changes,
    )
    == saved()
    as "a turn-in with a changed entry, a new one and an inactive one is saved"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [
      entry(id: 1, experience: 109, active: False),
      account_store_support.cooking,
      entry(id: 12, experience: 4_294_967_295, active: True),
      entry(id: 21, experience: 0, active: True),
    ]
    as "the table holds each entry whole, the top value of the check too, and the one the turn-in did not name is not touched"
  assert quests_of(store:, account:, character_id: mine)
    == [CompletedRow(quest_id:, at: 1_700_000_000)]
    as "the next load gives the quest row the same save wrote"
  account_store_support.stop(store)
}

pub fn a_refused_tradeskill_row_rolls_back_the_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let good = entry(id: 1, experience: 18, active: True)
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      tradeskills: [
        good,
        entry(id: 12, experience: 4_294_967_296, active: True),
      ],
    )
    == ForItems(SaveRefused(constraint: experience_check))
    as "an experience past 4294967295 breaks the table's check, which the answer names"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [account_store_support.cooking]
    as "the entry before the refused one is not kept"
  assert quests_of(store:, account:, character_id: mine) == []
    as "and the quest row is not kept either"
  let epoch = login(store:, account:, character_id: mine)
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      tradeskills: [entry(id: 0, experience: 5, active: True)],
    )
    == ForItems(SaveRefused(constraint: id_check))
    as "a tradeskill id of 0 breaks the other check, which the answer names"
  assert quests_of(store:, account:, character_id: mine) == []
    as "and nothing is kept"
  let epoch = login(store:, account:, character_id: mine)
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      tradeskills: [good],
    )
    == saved()
    as "the refused attempts took no save sequence: the same sequence saves a turn-in whose entries are right"
  assert account_store_support.tradeskills_of(
      pool: store.pool,
      character_id: mine,
    )
    == [good, account_store_support.cooking]
    as "and it writes the entry"
  account_store_support.stop(store)
}
