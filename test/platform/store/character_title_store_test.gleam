//// A character's owned titles on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The entry is what the client's 0x18B list carries (`opcode.0x18b`) and 0x18A one title of
////   (`opcode.0x18a`): a title id of 14 bits and the revoked bit. The id is 1 to 16383 here, since
////   the 14 bits reach 16383 and id 0 is no title the grant gives.
//// - The client keeps each title once in its owned set, so a character has one row for each id,
////   and a second save of the id adds nothing.
//// - The store's contract in the doc comments of `SaveTitle`, `TitlesAnswer` and `CharacterLoaded`
////   (`genesis_prime/platform/store/store`): a save writes only while the character's epoch is the
////   request's; a title the row already holds changes nothing, so a retry answers
////   `TitleAlreadyStored` and a revoked row stays revoked; a refusing check is answered by its
////   name; a load gives a character's own rows, in title id order. Whether a CharacterTitle row
////   exists for an id is the rule's to decide: the store holds any id of 1 to 16383.
//// A save does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, CharacterLoaded, ForTitles, HeldTitle, RevokeTitle,
  SaveTitle, TitleAlreadyStored, TitleNotHeld, TitleNotOwned, TitleRefused,
  TitleSaved, Titles,
}
import genesis_prime/platform/store/worker
import gleam/list
import platform/store/account_store_support.{type Store}
import tools/owned_test

const id_check = "character_title_id_fits_14_bits"

fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  title_id title_id: Int,
) -> store.TitlesAnswer {
  save_at(store:, account:, character_id:, epoch:, title_id:, received: 0)
}

/// A save of the title received at `received` Unix seconds.
fn save_at(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  title_id title_id: Int,
  received received_unix_seconds: Int,
) -> store.TitlesAnswer {
  let assert ForTitles(answer) =
    account_store_support.ask(
      store:,
      request: Titles(SaveTitle(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        title_id:,
        received_unix_seconds:,
      )),
    )
    as "a save is answered with the answer of the titles"
  answer
}

fn revoke(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  title_id title_id: Int,
) -> store.TitlesAnswer {
  let assert ForTitles(answer) =
    account_store_support.ask(
      store:,
      request: Titles(RevokeTitle(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        title_id:,
      )),
    )
    as "a revoke is answered with the answer of the titles"
  answer
}

/// The rows the table holds for the character, in title id order, read without a load.
fn rows_of(
  store store: Store,
  character_id character_id: Int,
) -> List(store.HeldTitle) {
  account_store_support.titles_of(pool: store.pool, character_id:)
}

/// The held titles a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(store.HeldTitle) {
  let assert CharacterLoaded(titles:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  titles
}

fn owned(id id: Int) -> store.HeldTitle {
  HeldTitle(title_id: id, revoked: False, received_unix_seconds: 0)
}

pub fn a_saved_title_loads_with_its_revoked_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  assert loaded(store:, account:, character_id: mine) == []
    as "a character with no row loads no titles"
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(store:, account:, character_id: mine, epoch:, title_id: 12)
    == TitleSaved
    as "the first save stores the title"
  assert save(store:, account:, character_id: mine, epoch:, title_id: 3)
    == TitleSaved
    as "a second title is stored beside it"
  assert rows_of(store:, character_id: mine) == [owned(3), owned(12)]
    as "the table holds each title once, with the revoked bit off"
  account_store_support.insert_title(
    pool: store.pool,
    character_id: mine,
    title_id: 9,
    revoked: True,
  )
  assert loaded(store:, account:, character_id: mine)
    == [
      owned(3),
      HeldTitle(title_id: 9, revoked: True, received_unix_seconds: 0),
      owned(12),
    ]
    as "a load gives the three rows in title id order, the revoked bit as the row holds it"
  // A save that committed under one login is read by the next login's load: the save took the
  // character's row lock first, so the load that raises the epoch waits for it and then reads it.
  let held_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: held_epoch,
      title_id: 16_383,
    )
    == TitleSaved
    as "the title with the highest id of the 14 bits is stored"
  assert loaded(store:, account:, character_id: mine)
    == [
      owned(3),
      HeldTitle(title_id: 9, revoked: True, received_unix_seconds: 0),
      owned(12),
      owned(16_383),
    ]
    as "the later login's load reads the save that committed before it"
  account_store_support.stop(store)
}

pub fn a_title_save_with_an_old_epoch_is_refused_and_leaves_the_rows_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), id_check)
    as "the worker maps the id check by its name"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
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
      title_id: 5,
    )
    == TitleSaved
    as "the current login saves"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      title_id: 5,
    )
    == TitleAlreadyStored
    as "the same title again is already stored, so a retry is safe"
  assert rows_of(store:, character_id: mine) == [owned(5)]
    as "the title is one row"
  account_store_support.insert_title(
    pool: store.pool,
    character_id: mine,
    title_id: 8,
    revoked: True,
  )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      title_id: 8,
    )
    == TitleAlreadyStored
    as "a revoked title saved again is already stored"
  assert rows_of(store:, character_id: mine)
    == [
      owned(5),
      HeldTitle(title_id: 8, revoked: True, received_unix_seconds: 0),
    ]
    as "the revoked row stays revoked"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      title_id: 6,
    )
    == TitleNotHeld
    as "a save with the older epoch is not held"
  assert rows_of(store:, character_id: mine)
    == [
      owned(5),
      HeldTitle(title_id: 8, revoked: True, received_unix_seconds: 0),
    ]
    as "the stale save wrote nothing"
  assert save(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch: later_epoch,
      title_id: 6,
    )
    == TitleNotHeld
    as "a character the account does not hold is not held either"
  assert rows_of(store:, character_id: mine)
    == [
      owned(5),
      HeldTitle(title_id: 8, revoked: True, received_unix_seconds: 0),
    ]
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
      title_id: 5,
    )
    == TitleSaved
    as "the other character stores the same title id, its own row"
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      title_id: 7,
    )
    == TitleSaved
  assert loaded(store:, account:, character_id: mine)
    == [
      owned(5),
      HeldTitle(title_id: 8, revoked: True, received_unix_seconds: 0),
    ]
    as "a character loads only its own rows"
  assert loaded(store:, account:, character_id: theirs) == [owned(5), owned(7)]
    as "the other character loads its own two"
  let mine_now =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let refused = fn(title_id, label) {
    assert save(
        store:,
        account:,
        character_id: mine,
        epoch: mine_now,
        title_id:,
      )
      == TitleRefused(constraint: id_check)
      as label
  }
  refused(0, "an id of 0 is refused by the table's check")
  refused(
    16_384,
    "an id of 16384, past the 14 bits the client's messages carry, is refused by the table's check",
  )
  refused(-1, "an id below 0 is refused by the table's check")
  assert rows_of(store:, character_id: mine)
    == [
      owned(5),
      HeldTitle(title_id: 8, revoked: True, received_unix_seconds: 0),
    ]
    as "a refused save wrote nothing"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: mine_now,
      title_id: 16_383,
    )
    == TitleSaved
    as "the worker went on after the refusals, and the top of the range is stored"
  account_store_support.stop(store)
}

pub fn a_titles_received_time_and_revoked_flag_round_trip_through_the_store_test() -> Nil {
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
  let received = 1_745_526_400
  assert save_at(
      store:,
      account:,
      character_id: mine,
      epoch:,
      title_id: 4,
      received:,
    )
    == TitleSaved
    as "a title with a lifetime is stored with the time it was received"
  assert loaded(store:, account:, character_id: mine)
    == [HeldTitle(title_id: 4, revoked: False, received_unix_seconds: received)]
    as "a load gives the received time back"
  // The load raised the epoch, so the next save asks under the epoch of a new login.
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save_at(
      store:,
      account:,
      character_id: mine,
      epoch:,
      title_id: 4,
      received: received + 60,
    )
    == TitleAlreadyStored
    as "a second save of the title adds nothing and keeps the first time"
  assert loaded(store:, account:, character_id: mine)
    == [HeldTitle(title_id: 4, revoked: False, received_unix_seconds: received)]
    as "the received time is the first save's"
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert revoke(store:, account:, character_id: mine, epoch:, title_id: 5)
    == TitleNotOwned
    as "a revoke of a title the character has no row for finds none"
  assert revoke(store:, account:, character_id: mine, epoch:, title_id: 4)
    == TitleSaved
    as "a revoke of an owned title sets its flag"
  assert loaded(store:, account:, character_id: mine)
    == [HeldTitle(title_id: 4, revoked: True, received_unix_seconds: received)]
    as "a load gives the flag set and the received time kept"
  // The load raised the epoch again.
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert revoke(store:, account:, character_id: mine, epoch:, title_id: 4)
    == TitleAlreadyStored
    as "a second revoke changes nothing"
  let newer =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert revoke(store:, account:, character_id: mine, epoch:, title_id: 4)
    == TitleNotHeld
    as "a revoke under an epoch a later login has passed changes nothing"
  assert newer != epoch as "the later login raised the epoch"
  account_store_support.stop(store)
}
