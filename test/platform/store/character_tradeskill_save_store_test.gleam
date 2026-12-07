//// The save of a character's tradeskill entries on the real store, against a migrated database of
//// the test's own (`test/support/database_support.gleam`). The cascade and both checks of the
//// table are tested in `character_tradeskill_store_test`; these tests cover the writer.
//// Expected values come from these places.
//// - `priv/migrations/0065_character_tradeskill.sql`: one row for each character and tradeskill,
////   and the checks that the tradeskill id is above 0 and the experience is 0 to 4294967295.
//// - The store's contract in the doc comments of `SaveTradeskills` and `TradeskillsAnswer`
////   (`genesis_prime/platform/store/store`): the statement writes the entries all or none, only
////   while the character's epoch is the request's; an entry the row already holds changes nothing,
////   so a retry answers `TradeskillsAlreadyStored`; a refusing check is answered by its name.
//// - The character reads the answers in `tradeskill_answered` (`character_rule`).
//// A save does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/platform/store/store.{
  type AccountId, AccountId, ForTradeskills, HeldTradeskill, SaveTradeskills,
  Tradeskills, TradeskillsAlreadyStored, TradeskillsNotHeld, TradeskillsRefused,
  TradeskillsSaved,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import support/tradeskill_learn_support as learning
import tools/owned_test

const id_check = "character_tradeskill_id_is_positive"

const experience_check = "character_tradeskill_experience_in_range"

/// The epoch a load of the character raised.
fn epoch_of(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> store.SessionEpoch {
  let #(number, _) =
    account_store_support.login(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  let assert Ok(epoch) = store.session_epoch(number)
    as "a load's epoch is one the store accepts"
  epoch
}

fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  changes changes: List(store.HeldTradeskill),
) -> store.TradeskillsAnswer {
  let assert ForTradeskills(answer) =
    account_store_support.ask(
      store:,
      request: Tradeskills(SaveTradeskills(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        changes:,
      )),
    )
    as "a save is answered with the answer of the tradeskills"
  answer
}

/// The rows the table holds for the character, in tradeskill id order, read without a load.
fn rows_of(
  store store: Store,
  character_id character_id: Int,
) -> List(store.HeldTradeskill) {
  let assert Ok(returned) =
    pog.query(
      "select tradeskill_id, experience, active from character_tradeskill where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use tradeskill_id <- decode.field(0, decode.int)
      use experience <- decode.field(1, decode.int)
      use active <- decode.field(2, decode.bool)
      decode.success(HeldTradeskill(tradeskill_id:, experience:, active:))
    })
    |> pog.execute(store.pool)
    as "the table is there to read"
  returned.rows
}

/// A row planted straight in the table, so a save finds it.
fn plant(
  store store: Store,
  character_id character_id: Int,
  entry entry: store.HeldTradeskill,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, $3, $4)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(entry.tradeskill_id))
    |> pog.parameter(pog.int(entry.experience))
    |> pog.parameter(pog.bool(entry.active))
    |> pog.execute(store.pool)
    as "the row was planted"
  Nil
}

pub fn a_tradeskill_save_keeps_one_row_for_each_character_and_tradeskill_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = epoch_of(store:, account:, character_id: mine)
  let their_epoch = epoch_of(store:, account:, character_id: theirs)
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(1, 0),
    ])
    == TradeskillsSaved
    as "a learn inserts the entry"
  assert rows_of(store:, character_id: mine) == [learning.held_active(1, 0)]
    as "the row holds the tradeskill with no experience, active"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(1, 0),
    ])
    == TradeskillsAlreadyStored
    as "the same learn again is already stored, so a retry is safe"
  assert rows_of(store:, character_id: mine) == [learning.held_active(1, 0)]
    as "one row for the character and the tradeskill"
  plant(store:, character_id: mine, entry: learning.held_inactive(13, 700))
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(13, 700),
    ])
    == TradeskillsSaved
    as "a relearn of an inactive row sets it active"
  assert rows_of(store:, character_id: mine)
    == [learning.held_active(1, 0), learning.held_active(13, 700)]
    as "the relearned row keeps its experience"
  assert rows_of(store:, character_id: theirs) == []
    as "another character's rows are not touched"
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      changes: [learning.held_active(1, 0)],
    )
    == TradeskillsSaved
    as "another character learns the same tradeskill: the key includes the character"
  assert rows_of(store:, character_id: theirs) == [learning.held_active(1, 0)]
  assert rows_of(store:, character_id: mine)
    == [learning.held_active(1, 0), learning.held_active(13, 700)]
    as "and the first character's rows stay as they were"
  account_store_support.stop(store)
}

pub fn a_tradeskill_swap_saves_both_rows_in_one_transaction_or_neither_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = epoch_of(store:, account:, character_id: mine)
  plant(store:, character_id: mine, entry: learning.held_active(12, 300))
  plant(store:, character_id: mine, entry: learning.held_active(13, 700))
  let swap = [learning.held_inactive(13, 700), learning.held_active(1, 0)]
  assert save(store:, account:, character_id: mine, epoch:, changes: swap)
    == TradeskillsSaved
    as "a swap changes both rows"
  assert rows_of(store:, character_id: mine)
    == [
      learning.held_active(1, 0),
      learning.held_active(12, 300),
      learning.held_inactive(13, 700),
    ]
    as "the replaced row is inactive with its experience and the new one is active, together"
  assert save(store:, account:, character_id: mine, epoch:, changes: swap)
    == TradeskillsAlreadyStored
    as "a swap repeated whole finds both rows holding the values (held 1, stored 0)"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_inactive(13, 700),
      learning.held_active(1, 5),
    ])
    == TradeskillsSaved
    as "a swap in which only one row differs is saved (held 1, stored 1)"
  assert rows_of(store:, character_id: mine)
    == [
      learning.held_active(1, 5),
      learning.held_active(12, 300),
      learning.held_inactive(13, 700),
    ]
    as "only the differing row changed"
  assert save(
      store:,
      account: AccountId(0),
      character_id: mine,
      epoch:,
      changes: swap,
    )
    == TradeskillsNotHeld
    as "a character the account does not hold is not held (held 0), never already stored"
  // The second entry of the swap is refused by the id check: neither row may change.
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_inactive(12, 300),
      learning.held_active(0, 0),
    ])
    == TradeskillsRefused(constraint: id_check)
    as "the second entry is refused by the check"
  assert rows_of(store:, character_id: mine)
    == [
      learning.held_active(1, 5),
      learning.held_active(12, 300),
      learning.held_inactive(13, 700),
    ]
    as "the first entry of the refused swap was not written either"
  account_store_support.stop(store)
}

pub fn a_tradeskill_save_from_a_stale_login_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let first_epoch = epoch_of(store:, account:, character_id: mine)
  let later_epoch = epoch_of(store:, account:, character_id: mine)
  assert first_epoch != later_epoch as "a later login raised the epoch"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      changes: [learning.held_active(1, 0)],
    )
    == TradeskillsNotHeld
    as "a save with the older epoch is not held"
  assert rows_of(store:, character_id: mine) == [] as "and changes no row"
  plant(store:, character_id: mine, entry: learning.held_active(12, 300))
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: first_epoch,
      changes: [learning.held_inactive(12, 300), learning.held_active(1, 0)],
    )
    == TradeskillsNotHeld
    as "a stale swap is not held either"
  assert rows_of(store:, character_id: mine) == [learning.held_active(12, 300)]
    as "a stale save leaves an existing row as it was"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: later_epoch,
      changes: [learning.held_active(1, 0)],
    )
    == TradeskillsSaved
    as "the current login saves"
  account_store_support.stop(store)
}

pub fn a_tradeskill_save_the_table_refuses_answers_a_mapped_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), id_check)
    as "the worker maps the id check by its name"
  assert list.contains(worker.mapped_constraints(), experience_check)
    as "and the experience check"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = epoch_of(store:, account:, character_id: mine)
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(0, 0),
    ])
    == TradeskillsRefused(constraint: id_check)
    as "tradeskill id 0 is answered with the check's name"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(-3, 0),
    ])
    == TradeskillsRefused(constraint: id_check)
    as "a negative id is refused by the same check"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(1, 4_294_967_296),
    ])
    == TradeskillsRefused(constraint: experience_check)
    as "an experience past the client's 32-bit word is refused by its check"
  assert rows_of(store:, character_id: mine) == []
    as "a refused save writes nothing"
  assert save(store:, account:, character_id: mine, epoch:, changes: [
      learning.held_active(1, 0),
    ])
    == TradeskillsSaved
    as "the worker went on after the refusals: it is a value, not a crash"
  account_store_support.stop(store)
}
