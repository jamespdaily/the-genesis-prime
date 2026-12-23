//// The lock the wait load run holds on its buyers' characters (`load/load_wait_lock`),
//// against the real store on a database of the test's own. Expected values come from these
//// places.
//// - Every item statement of the store runs after the character's row lock in one transaction
////   (`platform/store/worker.gleam` `locked`, `lock_character_for_save.sql`, `buy_from_vendor.sql`), so a
////   statement of a character whose row another transaction holds waits until it ends.
//// - A statement that waits for a lock shows in `pg_stat_activity` with wait_event_type `Lock`
////   (`ask_test.gleam`'s `waiting_for_a_lock`).
//// Every wait is for an event, with a deadline a passing test never reaches.

import exception
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, AccountId, CharacterCreated, ForItems, ItemWords, Items,
}
import genesis_prime/platform/store/worker
import gleam/erlang/process
import gleam/option.{None}
import gleam/result
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import root/ask_support
import support/already_there
import support/character_support
import support/content_support
import support/database_support
import support/event_wait
import tools/open_wait
import tools/owned_test

/// A store on a database of its own, and a pool of two connections on the same database for
/// the holder, which is none of the store's.
type Scene {
  Scene(store: Store, locks: pog.Connection)
}

fn scene() -> Scene {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let locks =
    content_support.connect_with(config: database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("lock_pool"),
      pool_size: 2,
    ))
  Scene(store:, locks:)
}

/// A character of its own account, holding the 1,000 credits a new character starts with.
fn character(
  scene scene: Scene,
  login_name login_name: String,
  name name: String,
) -> #(AccountId, Int) {
  let account =
    account_store_support.insert_account(store: scene.store, login_name:)
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store: scene.store,
      account:,
      name:,
      slots: 1,
      items: [],
    )
    as "the character was created"
  #(account, store.character_id_number(id: character_id))
}

/// Runs the save's lock statement of the character in a transaction of the store's pool and
/// sends `done` when it returns.
fn lock_for_save(
  scene scene: Scene,
  account account: AccountId,
  character_id character_id: Int,
  done done: process.Subject(Nil),
) -> Nil {
  let AccountId(account_id) = account
  let _statement =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) =
        pog.transaction(scene.store.pool, fn(connection) {
          let assert Ok(_) =
            sql.lock_character_for_save(connection, character_id, account_id)
            as "the lock statement ran"
          Ok(Nil)
        })
        as "the transaction ended"
      process.send(done, Nil)
    })
  Nil
}

pub fn the_holders_lock_makes_the_saves_lock_statement_wait_until_it_is_released_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let #(account, character_id) =
    character(scene:, login_name: "login-1", name: "Ab Cd")
  let done = process.new_subject()
  load_wait_lock.holding(
    pool: scene.locks,
    character_ids: [character_id],
    body: fn() {
      lock_for_save(scene:, account:, character_id:, done:)
      event_wait.until("the save's lock statement waits for the holder", fn() {
        assert already_there.look(
            done,
            because: "the holder keeps the row lock for the whole body, so the statement cannot return; each poll looks again",
          )
          == Error(Nil)
          as "the statement returned while the holder held the row"
        load_wait_lock.waiting(pool: scene.locks) == 1
      })
    },
  )
  let _returned =
    open_wait.received(from: done, what: "the statement after the release")
  assert load_wait_lock.waiting(pool: scene.locks) == 0
    as "nothing waits once it has returned"
  account_store_support.stop(scene.store)
}

/// The epoch of a login of the character, which takes the character's row lock itself, so it is
/// made before a hold.
fn login(
  scene scene: Scene,
  account account: AccountId,
  character_id character_id: Int,
) -> Int {
  let #(epoch, _items) =
    account_store_support.login(
      store: scene.store,
      account:,
      character_id: store.character_id(number: character_id),
    )
  epoch
}

/// A buy of one Item2 for 100 credits of the 1,000 the character holds, under the login's
/// `epoch`, sent to the store; the answer comes to `reply`.
fn ask_buy(
  scene scene: Scene,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  reply reply: process.Subject(store.Answer),
) -> Nil {
  let assert Ok(_sent) =
    worker.ask(
      scene.store.name,
      Items(
        store.BuyFromVendor(
          account_id: account,
          character_id: store.character_id(number: character_id),
          session_epoch: character_support.epoch(epoch),
          currency_type_id: 1,
          held: 1000,
          cost: 100,
          grow: [],
          make: [
            store.NewStack(
              location: 1,
              bag_index: 5,
              stack_count: 1,
              words: ItemWords(
                random_stats: 0,
                charges: 0,
                item_flags: 0,
                expires_at_unix_ms: None,
                refund: None,
              ),
            ),
          ],
          item2_id: Item2Id(14_838),
          reuse_item_guid: None,
          satchel: [],
        ),
      ),
      account_store_support.ask_deadline(),
      fn(answer) { process.send(reply, answer) },
    )
    as "the store started a worker"
  Nil
}

pub fn a_buy_asked_of_the_store_waits_while_the_holder_holds_the_buyers_row_and_is_answered_after_the_release_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let #(account, character_id) =
    character(scene:, login_name: "login-1", name: "Ab Cd")
  let epoch = login(scene:, account:, character_id:)
  let replies = process.new_subject()
  load_wait_lock.holding(
    pool: scene.locks,
    character_ids: [character_id],
    body: fn() {
      ask_buy(scene:, account:, character_id:, epoch:, reply: replies)
      event_wait.until("the buy's statement waits for the holder", fn() {
        assert already_there.look(
            replies,
            because: "the holder keeps the row lock for the whole body, so the buy cannot be answered; each poll looks again",
          )
          == Error(Nil)
          as "the buy was answered while the holder held the character's row"
        load_wait_lock.waiting(pool: scene.locks) >= 1
      })
    },
  )
  let answer =
    open_wait.received(
      from: replies,
      what: "the buy's answer after the release",
    )
  let assert ForItems(store.Bought(amount: 900, ..)) = answer
    as "the buy is answered once the row is free, with the credits left"
  account_store_support.stop(scene.store)
}

pub fn a_hold_on_the_buyers_rows_leaves_another_characters_ask_answered_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let #(_account, held) =
    character(scene:, login_name: "login-1", name: "Ab Cd")
  let #(other_account, other) =
    character(scene:, login_name: "login-2", name: "Ef Gh")
  let epoch = login(scene:, account: other_account, character_id: other)
  let replies = process.new_subject()
  load_wait_lock.holding(pool: scene.locks, character_ids: [held], body: fn() {
    ask_buy(
      scene:,
      account: other_account,
      character_id: other,
      epoch:,
      reply: replies,
    )
    let answer =
      open_wait.received(
        from: replies,
        what: "the other character's buy while the row of another is held",
      )
    let assert ForItems(store.Bought(amount: 900, ..)) = answer
      as "the holder locks exactly the ids it is given"
    assert load_wait_lock.waiting(pool: scene.locks) == 0
      as "no statement waited"
  })
  account_store_support.stop(scene.store)
}

/// Whether the rows of the character are free: a lock that would wait is refused at once.
fn free(scene scene: Scene, character_id character_id: Int) -> Bool {
  pog.query(
    "select character_id from character where character_id = any($1) for update nowait",
  )
  |> pog.parameter(pog.array(pog.int, [character_id]))
  |> pog.execute(scene.locks)
  |> result.is_ok
}

pub fn a_body_that_crashes_inside_a_hold_releases_the_lock_and_the_crash_comes_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let #(_account, character_id) =
    character(scene:, login_name: "login-1", name: "Ab Cd")
  let outcome =
    exception.rescue(fn() {
      load_wait_lock.holding(
        pool: scene.locks,
        character_ids: [character_id],
        body: fn() {
          assert !free(scene:, character_id:)
            as "the rows are held inside the hold"
          panic as "the body failed"
        },
      )
    })
  assert result.is_error(outcome) as "the crash comes out of the hold"
  assert free(scene:, character_id:) as "and the rows are free after it"
  account_store_support.stop(scene.store)
}

pub fn a_holder_whose_lock_statement_fails_ends_the_hold_with_its_cause_and_does_not_wait_for_ever_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let assert Ok(_) =
    pog.query("drop table character cascade") |> pog.execute(scene.locks)
    as "the table the lock statement reads was dropped"
  let ended =
    exception.rescue(fn() {
      load_wait_lock.holding(pool: scene.locks, character_ids: [1], body: fn() {
        Nil
      })
    })
  let assert Error(exception.Errored(raised)) = ended
    as "the hold ended in a failure instead of waiting for a holder that is gone"
  assert string.contains(ask_support.panic_message(raised), "undefined_table")
    as "and the failure names the lock statement's own cause, Postgres's 42P01"
  account_store_support.stop(scene.store)
}
