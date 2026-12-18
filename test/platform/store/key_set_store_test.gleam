//// A player's saved key bindings on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Expected values come from these places.
//// - `opcode.0x56f` (client facts): a set is an action id of 14 bits with twelve 32-bit numbers
////   each, and the server answers a request with the set as saved, none saved giving an empty
////   set. The account's set (id 0) is the account's own, shared by its characters; the
////   character's set is the character's own.
//// - The store's contract in the doc comments of `LoadKeySet`, `SaveKeySet`, `SaveKeySetKind` and
////   `KeySetsAnswer` (`genesis_prime/platform/store/store`): a load is a read with no fence and
////   gives the bindings in the order of their action ids; a save replaces the whole set of the
////   scope in one transaction, only while the character's epoch is the request's and the account
////   holds the character; a refusing check is answered by its name with nothing saved.

import genesis_prime/platform/store/store.{
  AccountSet, CharacterLoaded, CharacterSet, KeySetNotHeld, KeySetRefused,
  KeySetSaved,
}
import genesis_prime/platform/store/worker
import gleam/list
import platform/store/account_store_support
import support/key_set_store_support
import tools/owned_test

const account_table = "account.account_key_binding"

const character_table = "\"character\".character_key_binding"

/// Each check of the key set tables that a save can break, by its name.
const checks = [
  "account_key_binding_words_fit_32_bits",
  "character_key_binding_words_fit_32_bits",
  "account_key_binding_action_id_fits_14_bits",
  "character_key_binding_action_id_fits_14_bits",
  "character_input_key_set_is_3_or_4",
]

pub fn key_set_request_account_answers_saved_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let mine_id = store.character_id(mine)
  let theirs_id = store.character_id(theirs)
  // Nothing saved: the set answered is empty, for each of the account's characters.
  assert key_set_store_support.loaded(
      store:,
      account:,
      character_id: mine_id,
      scope: AccountSet,
    )
    == Ok([])
    as "an account that saved no set is answered an empty set"
  let epoch =
    account_store_support.login_epoch(store:, account:, character_id: mine_id)
  // Saved out of order, answered in the order of the action ids.
  let saved = [
    key_set_store_support.binding(action_id: 9, first: 90),
    key_set_store_support.binding(action_id: 2, first: 20),
    key_set_store_support.binding(action_id: 5, first: 50),
  ]
  assert key_set_store_support.save(
      store:,
      account:,
      character_id: mine_id,
      epoch:,
      scope: AccountSet,
      bindings: saved,
    )
    == KeySetSaved
    as "the current login saves the account's set"
  let in_order = [
    key_set_store_support.binding(action_id: 2, first: 20),
    key_set_store_support.binding(action_id: 5, first: 50),
    key_set_store_support.binding(action_id: 9, first: 90),
  ]
  // The set is the account's: each of its characters is answered it, and no character's set
  // holds it.
  list.each([mine_id, theirs_id], fn(character_id) {
    assert key_set_store_support.loaded(
        store:,
        account:,
        character_id:,
        scope: AccountSet,
      )
      == Ok(in_order)
      as "each character of the account is answered the account's set as saved"
  })
  assert key_set_store_support.loaded(
      store:,
      account:,
      character_id: mine_id,
      scope: CharacterSet,
    )
    == Ok([])
    as "the account's set is no character's set"
  // Another account's characters are answered nothing.
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  assert key_set_store_support.loaded(
      store:,
      account: other,
      character_id: mine_id,
      scope: AccountSet,
    )
    == Ok([])
    as "another account is answered an empty set"
  account_store_support.stop(store)
}

pub fn key_set_request_character_answers_saved_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let mine_id = store.character_id(mine)
  let theirs_id = store.character_id(theirs)
  let epoch =
    account_store_support.login_epoch(store:, account:, character_id: mine_id)
  let saved = [
    key_set_store_support.binding(action_id: 3, first: 30),
    key_set_store_support.binding(action_id: 8, first: 80),
  ]
  assert key_set_store_support.save(
      store:,
      account:,
      character_id: mine_id,
      epoch:,
      scope: CharacterSet,
      bindings: saved,
    )
    == KeySetSaved
    as "the current login saves the character's set"
  assert key_set_store_support.loaded(
      store:,
      account:,
      character_id: mine_id,
      scope: CharacterSet,
    )
    == Ok(saved)
    as "the character is answered its set as saved"
  // The set is the character's own: the account's other character, and the account's set, hold
  // nothing of it.
  assert key_set_store_support.loaded(
      store:,
      account:,
      character_id: theirs_id,
      scope: CharacterSet,
    )
    == Ok([])
    as "the account's other character is answered an empty set"
  assert key_set_store_support.loaded(
      store:,
      account:,
      character_id: mine_id,
      scope: AccountSet,
    )
    == Ok([])
    as "the character's set is not the account's"
  // Another account is answered nothing for the character, and a login of it does not read it.
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  assert key_set_store_support.loaded(
      store:,
      account: other,
      character_id: mine_id,
      scope: CharacterSet,
    )
    == Ok([])
    as "an account that does not hold the character is answered nothing"
  account_store_support.stop(store)
}

pub fn key_set_save_replaces_set_and_survives_relogin_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.all(checks, fn(check) {
    list.contains(worker.mapped_constraints(), check)
  })
    as "the worker maps each check of the key set tables by its name"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let mine_id = store.character_id(mine)
  let first_epoch =
    account_store_support.login_epoch(store:, account:, character_id: mine_id)
  let save = fn(epoch, scope, bindings) {
    key_set_store_support.save(
      store:,
      account:,
      character_id: mine_id,
      epoch:,
      scope:,
      bindings:,
    )
  }
  let loaded = fn(scope) {
    key_set_store_support.loaded(
      store:,
      account:,
      character_id: mine_id,
      scope:,
    )
  }
  let first = [
    key_set_store_support.binding(action_id: 1, first: 10),
    key_set_store_support.binding(action_id: 2, first: 20),
    key_set_store_support.binding(action_id: 3, first: 30),
  ]
  assert save(first_epoch, AccountSet, first) == KeySetSaved
    as "a first save is kept"
  // A second save replaces the set whole: action 1 is gone, action 2 changed, action 4 added.
  let second = [
    key_set_store_support.binding(action_id: 2, first: 200),
    key_set_store_support.binding(action_id: 4, first: 40),
  ]
  assert save(first_epoch, AccountSet, second) == KeySetSaved
    as "a second save is kept"
  assert loaded(AccountSet) == Ok(second)
    as "the second save replaces the first whole"
  assert key_set_store_support.rows(
      pool: store.pool,
      table: account_table,
      owner_column: "account_id",
    )
    |> list.length
    == 2
    as "the table holds the two rows of the second set and none of the first"
  // A save of no bindings clears the set.
  assert save(first_epoch, CharacterSet, first) == KeySetSaved
    as "the character's set is saved"
  assert save(first_epoch, CharacterSet, []) == KeySetSaved
    as "a save of no bindings is kept"
  assert loaded(CharacterSet) == Ok([])
    as "a save of no bindings clears the set"
  assert key_set_store_support.rows(
      pool: store.pool,
      table: character_table,
      owner_column: "character_id",
    )
    == []
    as "the table holds no row of the cleared set"
  assert loaded(AccountSet) == Ok(second)
    as "clearing the character's set leaves the account's"
  // The character's kind of set is kept, and a login reads it back.
  assert key_set_store_support.save_kind(
      store:,
      account:,
      character_id: mine_id,
      epoch: first_epoch,
      kind: 4,
    )
    == KeySetSaved
    as "the kind the player chose is kept"
  // A relogin raises the epoch: the sets are what was saved, the kind is the one chosen, and a
  // save under the old epoch is answered not held and changes nothing. The load of the character
  // is the login, and its answer holds the new epoch.
  let assert CharacterLoaded(character:, session_epoch: second_epoch, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: mine_id,
    )
    as "the character loads"
  assert save(first_epoch, AccountSet, first) == KeySetNotHeld
    as "a save of an earlier login is not held"
  assert loaded(AccountSet) == Ok(second)
    as "the set after a relogin is what was saved, the earlier login's save changed nothing"
  assert character.input_key_set == 4
    as "the relogin finds the kind the player chose"
  assert save(second_epoch, AccountSet, first) == KeySetSaved
    as "the new login saves"
  assert loaded(AccountSet) == Ok(first) as "and its save is what a load gives"
  // A value outside 32 bits, an action id outside 14 bits and a kind other than 3 and 4 are each
  // refused by the table's check, with nothing saved.
  let third_epoch =
    account_store_support.login_epoch(store:, account:, character_id: mine_id)
  let too_wide =
    store.KeyBinding(action_id: 6, words: [
      4_294_967_296,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ])
  assert save(third_epoch, AccountSet, [too_wide])
    == KeySetRefused(constraint: "account_key_binding_words_fit_32_bits")
    as "a number of 33 bits is refused by the account table's check"
  assert save(third_epoch, CharacterSet, [too_wide])
    == KeySetRefused(constraint: "character_key_binding_words_fit_32_bits")
    as "a number of 33 bits is refused by the character table's check"
  let too_high =
    store.KeyBinding(
      ..key_set_store_support.binding(action_id: 6, first: 1),
      action_id: 16_384,
    )
  assert save(third_epoch, AccountSet, [too_high])
    == KeySetRefused(constraint: "account_key_binding_action_id_fits_14_bits")
    as "an action id of 15 bits is refused by the account table's check"
  assert key_set_store_support.save_kind(
      store:,
      account:,
      character_id: mine_id,
      epoch: third_epoch,
      kind: 5,
    )
    == KeySetRefused(constraint: "character_input_key_set_is_3_or_4")
    as "a kind of 5 is refused by the character table's check"
  assert loaded(AccountSet) == Ok(first)
    as "a refused save leaves the set as it was"
  account_store_support.stop(store)
}
