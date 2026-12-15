//// A character's shown title on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The client's 0x78E writes the title in 14 bits and 0x189 reads 14 (`opcode.0x189`), so the
////   column holds 0 (no title) to 16383 and the table's check refuses the rest.
//// - The store's contract in the doc comments of `SaveShownTitle`, `TitlesAnswer` and
////   `CharacterLoaded` (`genesis_prime/platform/store/store`): the save writes only while the
////   character's epoch is the request's and the account holds the character; it never reads the
////   owned set (the rule decides that) and never answers `TitleAlreadyStored`; a refusing check
////   is answered by its name and the transaction is rolled back; a load and the select list give
////   the saved value.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, CharacterLoaded, ForSelect, ForTitles,
  ListCharacters, Listed, SaveShownTitle, Select, TitleNotHeld, TitleRefused,
  TitleSaved, Titles,
}
import genesis_prime/platform/store/worker
import gleam/list
import platform/store/account_store_support.{type Store}
import tools/owned_test

const column = "shown_title_id"

const check = "character_shown_title_id_fits_14_bits"

fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  title_id title_id: Int,
) -> store.TitlesAnswer {
  let assert ForTitles(answer) =
    account_store_support.ask(
      store:,
      request: Titles(SaveShownTitle(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        title_id:,
      )),
    )
    as "a save is answered with the answer of the titles"
  answer
}

fn stored(store store: Store, character_id character_id: Int) -> Int {
  account_store_support.character_int(store:, column:, character_id:)
}

/// The shown title a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Int {
  let assert CharacterLoaded(character:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  character.shown_title_id
}

/// The shown title each character of the account is listed with, in creation order.
fn listed(store store: Store, account account: AccountId) -> List(Int) {
  let assert ForSelect(Listed(characters, _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "one ask answers the list"
  list.map(characters, fn(listed) { listed.character.shown_title_id })
}

pub fn the_shown_title_save_is_fenced_by_epoch_and_account_and_checked_for_range_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), check)
    as "the worker maps the range check by its name"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  // A character made new holds no title.
  assert stored(store:, character_id: mine) == 0
    as "a new character shows no title"
  assert loaded(store:, account:, character_id: mine) == 0
    as "a load gives 0 for a character with no saved title"
  let first_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  // The right epoch and account write the title, whatever the owned set holds.
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      title_id: 12,
    )
    == TitleSaved
    as "the current login saves the title it shows"
  assert stored(store:, character_id: mine) == 12
    as "the row holds the saved title"
  // The same title again is saved again, never `TitleAlreadyStored`: the rule skips a repeat.
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      title_id: 12,
    )
    == TitleSaved
    as "the store has no already-stored answer for a shown title"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      title_id: 0,
    )
    == TitleSaved
    as "0, no title, is accepted"
  assert stored(store:, character_id: mine) == 0 as "0 clears the title"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      title_id: 16_383,
    )
    == TitleSaved
    as "the largest 14-bit title is accepted"
  // A later login's epoch fences the earlier one.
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
      epoch: first_epoch,
      title_id: 5,
    )
    == TitleNotHeld
    as "a save with the older epoch is not held"
  assert stored(store:, character_id: mine) == 16_383
    as "the stale save wrote nothing"
  // An account that does not hold the character is fenced too.
  assert save(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch: later_epoch,
      title_id: 5,
    )
    == TitleNotHeld
    as "a character the account does not hold is not held either"
  assert stored(store:, character_id: mine) == 16_383
  // The range check refuses what the client cannot show, by its name, and nothing is written.
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      title_id: 16_384,
    )
    == TitleRefused(constraint: check)
    as "16384 does not fit the client's 14 bits"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      title_id: -1,
    )
    == TitleRefused(constraint: check)
    as "a negative id is refused"
  assert stored(store:, character_id: mine) == 16_383
    as "a refused save rolled back"
  // Each character holds its own.
  let their_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      title_id: 7,
    )
    == TitleSaved
  assert stored(store:, character_id: theirs) == 7
  assert stored(store:, character_id: mine) == 16_383
    as "the other character's save left this one's title"
  // A load and the select list give the saved value.
  assert loaded(store:, account:, character_id: theirs) == 7
    as "a load gives the saved title"
  assert listed(store:, account:) == [16_383, 7]
    as "character select lists each character with its saved title, in creation order"
  account_store_support.stop(store)
}
