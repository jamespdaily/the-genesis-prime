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
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers before its backends end"
  let ended = backends(shared:, database:)
  end_backends(shared:, database:)
  await_new_backends(shared:, database:, ended:, count: 2)
  assert unanswered(store, asks_after_the_outage) == 0
    as "asks after Postgres ended both backends of the pool and the pool has two new ones"
  account_store_support.stop(store)
}

pub fn a_pool_connection_that_never_ran_a_query_is_replaced_too_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size: 10)
  // One ask, so at most one of the ten connections has run a query.
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers before its backends end"
  let ended = backends(shared:, database:)
  end_backends(shared:, database:)
  await_new_backends(shared:, database:, ended:, count: 10)
  assert unanswered(store, asks_after_the_outage) == 0
    as "asks after Postgres ended the ten backends of the pool, nine of which had run no query"
  account_store_support.stop(store)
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
  let first_relay = start_relay(through)
  let config =
    database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 2,
    )
    |> pog.host(through.host)
    |> pog.port(through.port)
  let store = account_store_support.start_store_on(config)
  readiness_support.await(tree: store.tree, store: store.name)
  assert ask_for_no_account(store) == ForLogin(NoSuchAccount)
    as "the pool answers through the relay"
  let ended = backends(shared:, database:)
  // The relay ends, and with it every connection the pool had; Postgres drops the
  // backends, and a new connection is refused until the relay is back.
  process.kill(first_relay)
  event_wait.until("Postgres to drop the backends the relay held", fn() {
    list.all(ended, fn(backend) {
      !list.contains(backends(shared:, database:), backend)
    })
  })
  ask_support.let_pass(ms: 3000)
  let _second_relay = start_relay(through)
  await_new_backends(shared:, database:, ended:, count: 2)
  assert unanswered(store, asks_after_the_outage) == 0
    as "asks after the relay was away 3 s and the pool has two new backends"
  account_store_support.stop(store)
}

/// The answer to one ask for a login name no row holds.
fn ask_for_no_account(store: Store) -> store.Answer {
  account_store_support.ask(store:, request: Login(FindAccount("login-none")))
}

/// How many of `count` asks, one after the other with nothing between them, are
/// not answered with their value.
fn unanswered(store: Store, count: Int) -> Int {
  list.repeat(Nil, count)
  |> list.map(fn(_) { ask_for_no_account(store) })
  |> list.filter(fn(answer) { answer != ForLogin(NoSuchAccount) })
  |> list.length
}

/// A relay on `through`'s port, running in a process of its own that no test
/// process is linked to; killing the process ends the relay and every connection
/// it holds.
fn start_relay(through: relay.Relay) -> process.Pid {
  let started = process.new_subject()
  let relay_process =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) = relay.forward(through) as "the relay listened"
      process.send(started, Nil)
      process.receive_forever(process.new_subject())
    })
  process.receive_forever(started)
  relay_process
}

/// The Postgres backends open on `database`.
fn backends(shared shared: Shared, database database: String) -> List(Int) {
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query("select pid from pg_stat_activity where datname = $1")
    |> pog.parameter(pog.text(database))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(shared.admin)
    as "Postgres lists the backends"
  rows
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

/// Waits until none of the backends `ended` is open and `count` others are, which
/// is the pool's own reconnect: Postgres sends the test no event when a backend
/// opens, so its list is read every millisecond (`event_wait`).
fn await_new_backends(
  shared shared: Shared,
  database database: String,
  ended ended: List(Int),
  count count: Int,
) -> Nil {
  event_wait.until(
    "the pool to have " <> int.to_string(count) <> " new backends",
    fn() {
      let open = backends(shared:, database:)
      list.length(open) >= count
      && list.all(ended, fn(backend) { !list.contains(open, backend) })
    },
  )
}
