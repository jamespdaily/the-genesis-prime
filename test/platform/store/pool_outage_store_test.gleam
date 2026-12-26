//// The store's pool after Postgres ends its connections: the pool hands out no
//// connection whose socket Postgres has closed, so every ask is answered once the pool
//// has connections again. A connection ends in two ways: `pg_terminate_backend`, which
//// closes a backend and leaves the server up, and a relay (`platform/store/relay`) that
//// stops, which closes the sockets and refuses new ones as a server that is down does.
//// Expected values: an account no row holds is answered `NoSuchAccount`
//// (`account_store_test`); a pool that has a connection answers every ask, and `Unavailable` is
//// the answer only for a pool that cannot reach a database (`worker.attempt`).
//// The backends are Postgres's own list (`pg_stat_activity`); every wait is for them, never
//// for a fixed time, except the relay's time away, which is the outage the test is about.

import genesis_prime/platform/store/store.{
  FindAccount, ForLogin, Login, NoSuchAccount,
}
import gleam/bool
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import platform/readiness_support
import platform/store/account_store_support.{type Store}
import platform/store/relay
import pog
import root/ask_support
import support/database_support.{type Shared}
import support/event_wait
import tools/owned_test

const asks_after_the_outage = 20

pub fn after_every_pool_backend_ends_all_twenty_asks_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  asks_answer_after_the_backends_end(
    pool_size: 2,
    reason: "asks after Postgres ended both backends of the pool and the pool has two new ones",
  )
}

pub fn a_pool_connection_that_never_ran_a_query_is_replaced_too_test() -> Nil {
  use <- owned_test.run(60_000)
  // One ask, so at most one of the ten connections has run a query.
  asks_answer_after_the_backends_end(
    pool_size: 10,
    reason: "asks after Postgres ended the ten backends of the pool, nine of which had run no query",
  )
}

pub fn asks_answer_once_the_pool_reconnects_after_postgres_was_away_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(through) =
    relay.refusing(to: relay.Target(
      host: shared.settings.tcp_host,
      port: shared.settings.port,
    ))
    as "a free port for the relay"
  let first_relay = relay.forwarding_in_its_own_process(through)
  let config =
    database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 2,
    )
    |> pog.host(through.host)
    |> pog.port(through.port)
    |> database_support.refusing_soon
  let store = account_store_support.start_store_on(config)
  readiness_support.await(tree: store.tree, store: store.name)
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers through the relay"
  let ended = database_support.backends(on: shared, database:)
  // The relay ends, and with it every connection the pool had; Postgres drops the
  // backends, and a new connection is refused until the relay is back.
  process.kill(first_relay)
  event_wait.until("Postgres to drop the backends the relay held", fn() {
    list.all(ended, fn(backend) {
      !list.contains(database_support.backends(on: shared, database:), backend)
    })
  })
  // The outage lasts 3 s, then the relay is back. A worker asks every 25 ms through it
  // and on until the pool has new backends: the load under which a pool that hands out a
  // dead connection's holder, which queued at its connection's end, answers `closed`.
  let outage_ends_ms = ask_support.monotonic_ms() + 3000
  ask_every_25_ms_until(store, fn() {
    ask_support.monotonic_ms() >= outage_ends_ms
  })
  let _second_relay = relay.forwarding_in_its_own_process(through)
  ask_every_25_ms_until(store, fn() {
    has_new_backends(shared:, database:, ended:, count: 2)
  })
  assert unanswered(store, asks_after_the_outage, pause_ms: 25) == 0
    as "asks every 25 ms after the relay was away 3 s and the pool has two new backends"
  account_store_support.stop(store)
}

pub fn after_three_outages_of_a_pool_of_ten_within_ten_seconds_every_ask_is_answered_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each outage ends more connections than pgo's connection supervisor restarts in its 10 s
  // (`vendor/pgo/src/pgo_connection_sup.erl`, 5), so the pool's own supervisor starts it again.
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size: 10)
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers before its backends end"
  let began_ms = ask_support.monotonic_ms()
  list.each([1, 2, 3], fn(_) {
    let ended = database_support.backends(on: shared, database:)
    end_backends(shared:, database:)
    await_new_backends(shared:, database:, ended:, count: 10)
  })
  // The outages are the test's only when they fell within the supervisors' 10 s.
  assert ask_support.monotonic_ms() - began_ms < 10_000
    as "three outages fell within the ten seconds of the restart limits"
  assert unanswered(store, asks_after_the_outage, pause_ms: 0) == 0
    as "asks after the pool's ten backends ended three times within ten seconds"
  account_store_support.stop(store)
}

/// Starts a pool of `pool_size`, ends every backend it holds, waits for as many new ones and
/// asserts that every ask after that is answered.
fn asks_answer_after_the_backends_end(
  pool_size pool_size: Int,
  reason reason: String,
) -> Nil {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size:)
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers before its backends end"
  let ended = database_support.backends(on: shared, database:)
  end_backends(shared:, database:)
  await_new_backends(shared:, database:, ended:, count: pool_size)
  assert unanswered(store, asks_after_the_outage, pause_ms: 0) == 0 as reason
  account_store_support.stop(store)
}

/// The answer to one ask for a login name no row holds.
fn ask_for_no_account(store: Store) -> store.Answer {
  account_store_support.ask(store:, request: Login(FindAccount("login-none")))
}

/// How many of `count` asks, one after the other with `pause_ms` between them, are not
/// answered with their value.
fn unanswered(store: Store, count: Int, pause_ms pause_ms: Int) -> Int {
  list.repeat(Nil, count)
  |> list.map(fn(_) {
    let answer = ask_for_no_account(store)
    ask_support.let_pass(ms: pause_ms)
    answer
  })
  |> list.filter(fn(answer) { answer != ForLogin(NoSuchAccount) })
  |> list.length
}

/// Asks, then waits 25 ms, again and again, until `done` holds; the answers are not
/// looked at, because the pool is not expected to answer while it has no connection.
fn ask_every_25_ms_until(store: Store, done: fn() -> Bool) -> Nil {
  use <- bool.guard(when: done(), return: Nil)
  let _answer = ask_for_no_account(store)
  ask_support.let_pass(ms: 25)
  ask_every_25_ms_until(store, done)
}

/// Ends every backend open on `database`, as Postgres does when it drops its
/// connections.
fn end_backends(shared shared: Shared, database database: String) -> Nil {
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(
      "select pg_terminate_backend(pid) from pg_stat_activity where datname = $1",
    )
    |> pog.parameter(pog.text(database))
    |> pog.returning(decode.at([0], decode.bool))
    |> pog.execute(shared.admin)
    as "Postgres ended the backends"
  assert !list.is_empty(rows) as "the pool had backends to end"
  Nil
}

/// Whether none of the backends `ended` is open and `count` others are, which is the
/// pool's own reconnect.
fn has_new_backends(
  shared shared: Shared,
  database database: String,
  ended ended: List(Int),
  count count: Int,
) -> Bool {
  let open = database_support.backends(on: shared, database:)
  list.length(open) >= count
  && list.all(ended, fn(backend) { !list.contains(open, backend) })
}

/// Waits until the pool has reconnected: Postgres sends the test no event when a backend
/// opens, so its list is read every millisecond (`event_wait`).
fn await_new_backends(
  shared shared: Shared,
  database database: String,
  ended ended: List(Int),
  count count: Int,
) -> Nil {
  event_wait.until(
    "the pool to have " <> int.to_string(count) <> " new backends",
    fn() { has_new_backends(shared:, database:, ended:, count:) },
  )
}
