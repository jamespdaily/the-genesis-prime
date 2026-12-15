//// What the store does with a place save asked again, which a save that was refused or never
//// answered is. Expected values come from these places.
//// - A save writes only when its number is above the last one stored for the login (`SavePlace`,
////   `save_place.sql`), so the same request asked after it was stored is answered `NothingSaved`
////   and changes nothing (`account_store_test`: a save of an older login or number changes
////   nothing).
//// - A save asked while no connection can be made is answered `Unavailable`, which writes
////   nothing (`Answer.Unavailable`: a save that did not run leaves the place saved before it),
////   so the same request asked once the database is back is the first to reach the row.
//// The backends are Postgres's own list (`pg_stat_activity`); every wait is for them, never for
//// a fixed time.

import genesis_prime/platform/store/store.{
  ForMove, NothingSaved, PlaceSaved, Unavailable,
}
import gleam/erlang/process
import gleam/int
import gleam/list
import platform/store/account_store_support
import platform/store/relay
import pog
import support/character_support
import support/database_support
import support/event_wait
import tools/owned_test

/// The request both tests ask: the save numbered 1 of the login, at the spot of
/// `save_at_a_spot`.
fn the_request(
  account account: store.AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
) -> store.Request {
  account_store_support.save_at_a_spot(
    account:,
    character_id:,
    epoch:,
    sequence: 1,
    saved_at_unix_ms: 1000,
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
  )
}

pub fn the_same_place_save_asked_twice_answers_saved_then_nothing_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let id =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(id),
    )
  let request = the_request(account:, character_id: id, epoch:)
  assert account_store_support.ask(store:, request:) == ForMove(PlaceSaved)
    as "the request the connection asks is stored"
  let stored = character_support.place_row(pool: store.pool, character_id: id)
  assert account_store_support.ask(store:, request:) == ForMove(NothingSaved)
    as "the same request asked again is answered NothingSaved: its number is not above the stored one"
  assert character_support.place_row(pool: store.pool, character_id: id)
    == stored
    as "and the row is as the first ask left it"
  account_store_support.stop(store)
}

pub fn a_place_save_refused_while_the_relay_is_down_is_stored_when_asked_again_after_it_is_up_test() -> Nil {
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
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let id =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(id),
    )
  let request = the_request(account:, character_id: id, epoch:)
  let before = character_support.place_row(pool: store.pool, character_id: id)
  let ended = database_support.backends(on: shared, database:)
  process.kill(first_relay)
  event_wait.until("Postgres to drop the backends the relay held", fn() {
    list.all(ended, fn(backend) {
      !list.contains(database_support.backends(on: shared, database:), backend)
    })
  })
  assert account_store_support.ask(store:, request:) == Unavailable
    as "the save asked while the relay is down is refused, and nothing is written"
  let _second_relay = start_relay(through)
  event_wait.until(
    "the pool to have " <> int.to_string(2) <> " new backends",
    fn() {
      let open = database_support.backends(on: shared, database:)
      list.length(open) >= 2
      && list.all(ended, fn(backend) { !list.contains(open, backend) })
    },
  )
  assert character_support.place_row(pool: store.pool, character_id: id)
    == before
    as "the refused save left the row as it was"
  assert account_store_support.ask(store:, request:) == ForMove(PlaceSaved)
    as "the same request asked again once the relay is up is stored"
  assert character_support.place_row(pool: store.pool, character_id: id).save_sequence
    == 1
    as "under the number the first ask had"
  account_store_support.stop(store)
}

/// A relay on `through`'s port, running in a process of its own that no test process is
/// linked to; killing the process ends the relay and every connection it holds.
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
