//// What the store tests that race two requests for one row share: a store on its own with a
//// pool big enough to hold a lock of the test's, an account with characters and a token
//// total, the requests started on workers, and the wait until the database shows the
//// statements waiting for the lock the test holds (`table_lock_support`).

import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type SessionEpoch, AccountId,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import support/already_there
import support/character_support
import support/event_wait
import tools/open_wait

/// The service token's account currency type.
pub const token_type = 9

/// The account holds `amount` of the account currency `kind`, made by the statement a turn-in
/// adds with (add_account_currency.sql), which makes the row when the account has none.
pub fn insert_total(
  store store: Store,
  account account: Int,
  kind kind: Int,
  amount amount: Int,
) -> Nil {
  let assert Ok(_) =
    sql.add_account_currency(store.pool, account, [kind], [amount])
    as "the total was inserted"
  Nil
}

/// The account's totals, each as `#(type, amount)` in type order, read straight from the
/// database.
pub fn totals_of(
  store store: Store,
  account account: AccountId,
) -> List(#(Int, Int)) {
  let AccountId(account_number) = account
  let assert Ok(returned) =
    pog.query(
      "select account_currency_type_id, amount from account_currency where account_id = $1 order by account_currency_type_id",
    )
    |> pog.parameter(pog.int(account_number))
    |> pog.returning({
      use kind <- decode.field(0, decode.int)
      use amount <- decode.field(1, decode.int)
      decode.success(#(kind, amount))
    })
    |> pog.execute(store.pool)
    as "the totals were read"
  returned.rows
}

/// A request of a store on its own, in a pool big enough to hold a lock of the test's: the
/// account, its characters (each its path, its id and the epoch of a login that has just
/// read it) and the total of tokens the account holds. `arrivals` receives a message each
/// time a started request is answered.
pub type Scene {
  Scene(
    store: Store,
    account: AccountId,
    characters: List(Seated),
    arrivals: Subject(Nil),
  )
}

pub type Seated {
  Seated(id: CharacterId, path: Int, epoch: SessionEpoch)
}

pub fn scene(paths paths: List(Int), tokens tokens: Int) -> Scene {
  let store = account_store_support.start_store(pool_size: 5)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let AccountId(account_number) = account
  insert_total(
    store:,
    account: account_number,
    kind: token_type,
    amount: tokens,
  )
  let characters =
    list.index_map(paths, fn(path, index) {
      let id =
        store.character_id(character_support.insert(
          pool: store.pool,
          account:,
          name: "Ab C" <> string.slice("defgh", index, 1),
          class_id: 4,
          path:,
        ))
      Seated(
        id:,
        path:,
        epoch: account_store_support.login_epoch(
          store:,
          account:,
          character_id: id,
        ),
      )
    })
  Scene(store:, account:, characters:, arrivals: process.new_subject())
}

/// Starts a request of the store and gives the subject its answer comes on.
pub fn start(
  scene scene: Scene,
  request request: store.Request,
) -> Subject(store.Answer) {
  let replies = process.new_subject()
  let assert Ok(ToWorker(_)) =
    worker.ask(scene.store.name, request, fn(answer) {
      process.send(replies, answer)
      process.send(scene.arrivals, Nil)
    })
    as "the store started a worker"
  replies
}

pub fn answered(replies: Subject(store.Answer)) -> store.Answer {
  open_wait.received(from: replies, what: "the store's answer")
}

/// Returns once `count` statements of the database wait for a lock, which are the requests
/// waiting for what the test's transaction holds. Postgres sends no event for a statement
/// that starts to wait, so the test reads the database's own wait state every millisecond.
/// A request answered before the lock is released ends the wait too, and fails the test: it
/// did not wait for what the transaction holds.
pub fn await_waiting(scene scene: Scene, count count: Int) -> Nil {
  let waiting = fn() { load_wait_lock.waiting(pool: scene.store.pool) }
  event_wait.until(
    int.to_string(count) <> " statements of the database to wait for a lock",
    fn() {
      waiting() >= count
      || result.is_ok(already_there.look(
        from: scene.arrivals,
        because: "the wait looks again every millisecond, so an answer that has not arrived yet is found by a later look",
      ))
    },
  )
  assert waiting() >= count
    as "a request was answered before the lock was released: it does not wait for the row the other transaction holds"
}

/// Takes the lock of the account's token row, changing nothing.
pub fn lock_the_token_row(scene scene: Scene) -> fn(pog.Connection) -> Nil {
  let AccountId(account_number) = scene.account
  fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select amount from account_currency where account_id = $1 and account_currency_type_id = $2 for update",
      )
      |> pog.parameter(pog.int(account_number))
      |> pog.parameter(pog.int(token_type))
      |> pog.execute(connection)
      as "the token row was locked"
    Nil
  }
}
