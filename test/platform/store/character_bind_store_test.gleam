//// The character's bind point on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0061_character_bind_point.sql`: one column of the character, 0 for a
////   character that never bound, and the check that the id is what 16 bits hold (the client reads
////   the id in 16 bits in 0x016D and 0x025E: `opcode.0x16d`).
//// - `save_bind_point.sql` and the store's contract in the doc comments of `SaveBindPoint` and
////   `BindAnswer` (`genesis_prime/platform/store/store`): one fenced statement that writes only
////   while the epoch is the request's and the save number is above the stored one, as
////   `save_place.sql` does, and the second bind overwrites the first.
//// - `load_character.sql`: the id loads with the character, and a load raises the epoch and
////   starts the login's save numbers again at 0.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, BindNotHeld, BindRefused, BindSaved,
  CharacterLoaded, ForBind, ForWorld, LoadCharacter, SaveBindPoint, World,
}
import genesis_prime/platform/store/worker
import gleam/list
import platform/store/account_store_support.{type Store}
import tools/owned_test

const bit_check = "character_bind_point_id_is_16_bits"

/// What a load of the character gives: the epoch it raised and the bind point the row holds.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(store.SessionEpoch, Int) {
  let assert ForWorld(CharacterLoaded(session_epoch:, bind_point_id:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(session_epoch, bind_point_id)
}

fn bind(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  sequence sequence: Int,
  bind_point_id bind_point_id: Int,
) -> store.BindAnswer {
  let assert ForBind(answer) =
    account_store_support.ask(
      store:,
      request: store.Bind(SaveBindPoint(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        save_sequence: sequence,
        bind_point_id:,
      )),
    )
    as "a bind is answered with the answer of the bind"
  answer
}

fn row_of(store store: Store, character_id character_id: Int) -> #(Int, Int) {
  account_store_support.bind_point_and_sequence_of(
    pool: store.pool,
    character_id:,
  )
}

pub fn a_bind_is_saved_in_its_own_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  assert row_of(store:, character_id: mine) == #(0, 0)
    as "a character that never bound holds 0 and has made no save"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      bind_point_id: 6,
    )
    == BindSaved
    as "a bind of the held login in the next save number is stored"
  assert row_of(store:, character_id: mine) == #(6, 1)
    as "the row holds the id and the save number the bind took"
  assert row_of(store:, character_id: theirs) == #(0, 0)
    as "another character of the account is not changed"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 2,
      bind_point_id: 8,
    )
    == BindSaved
    as "a second bind is stored"
  assert row_of(store:, character_id: mine) == #(8, 2)
    as "and overwrites the first"
  list.each([2, 1, 0], fn(sequence) {
    assert bind(
        store:,
        account:,
        character_id: mine,
        epoch:,
        sequence:,
        bind_point_id: 32,
      )
      == BindNotHeld
      as "a save number that is not above the stored one is refused: a write older than the last of its login matches no row"
  })
  assert row_of(store:, character_id: mine) == #(8, 2)
    as "a bind that matched no row changes nothing"
  assert bind(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch:,
      sequence: 3,
      bind_point_id: 32,
    )
    == BindNotHeld
    as "the account has no such character"
  let #(newer, held) = loaded(store:, account:, character_id: mine)
  assert held == 8 as "the next login loads the stored id"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      bind_point_id: 32,
    )
    == BindNotHeld
    as "a login that came after holds the character: the older login's bind changes nothing"
  assert row_of(store:, character_id: mine) == #(8, 0)
    as "the id stays and the load started the save numbers again"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch: newer,
      sequence: 1,
      bind_point_id: 32,
    )
    == BindSaved
    as "the newer login binds from save number 1 again"
  assert row_of(store:, character_id: mine) == #(32, 1)
  list.each([-1, 65_536], fn(id) {
    assert bind(
        store:,
        account:,
        character_id: mine,
        epoch: newer,
        sequence: 2,
        bind_point_id: id,
      )
      == BindRefused(constraint: bit_check)
      as "an id outside 16 bits is refused by the check"
  })
  assert row_of(store:, character_id: mine) == #(32, 1)
    as "a refused id stores nothing and takes no save number"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch: newer,
      sequence: 2,
      bind_point_id: 65_535,
    )
    == BindSaved
    as "the largest id of 16 bits is stored"
  assert row_of(store:, character_id: mine) == #(65_535, 2)
  assert list.contains(worker.mapped_constraints(), bit_check)
    as "the worker maps the check by its name, so a refused id is answered, not a crash"
  account_store_support.stop(store)
}

pub fn the_bind_point_loads_at_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, held) = loaded(store:, account:, character_id: mine)
  assert held == 0
    as "migration 0061's default: a character that never bound loads 0, the client's no bind point"
  assert bind(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      bind_point_id: 25,
    )
    == BindSaved
    as "a bind of the held login in the next save number is stored"
  assert loaded(store:, account:, character_id: mine).1 == 25
    as "the saved id loads with the character"
  assert loaded(store:, account:, character_id: theirs).1 == 0
    as "and no one else's"
  account_store_support.stop(store)
}
