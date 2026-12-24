//// A character that ends while the store is unavailable, on the real tree and the driven clock:
//// its end save is refused, the connection waits on a retry timer of the clock (timer 19), and
//// the timer's firing asks the same save again, which the store answers once its database is
//// back, so the place the client last sent is in the row under the save's first number.
//// Expected values come from these places.
//// - The save is `Unavailable` while the database cannot be reached (`Answer.Unavailable`): a
////   relay (`platform/store/relay`) in front of Postgres that is not running refuses the pool's
////   connections as a server that is down does.
//// - The retry timer is `state.save_retry_timer` and is on the driven clock like every timer of
////   the connection (`driven_time.pending_of`); its wait is `save_retry.retry_wait_ms`.
//// - The first save of a connection is number 1 (`save_sequence`), and the same request is
////   asked again, so the row holds 1 and not 2.
//// The tree's ask deadline is beyond the test (`login_support.settings`), so the time the end
//// has is not what ends it.

import bots/game_client
import genesis_prime/connection/state as connection_state
import genesis_prime/root/server
import genesis_prime/shared/player/save_retry
import gleam/erlang/process
import gleam/list
import platform/store/relay
import pog
import root/ask_support
import support/character_support
import support/database_support
import support/driven_time
import support/event_wait
import support/login_support
import support/stop_save_support
import tools/owned_test

// Whole server: a character whose end save is refused while the store is unavailable waits on its retry timer and saves under the same number when the driven timer fires, across the connection, the store's pool and its reconnection
pub fn a_character_ending_while_the_store_is_unavailable_saves_when_the_driven_retry_timer_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let assert Ok(through) =
    relay.refusing(to: relay.Target(
      host: shared.settings.tcp_host,
      port: shared.settings.port,
    ))
    as "a free port for the relay"
  let first_relay = relay.forwarding_in_its_own_process(through)
  let started =
    login_support.start_on(time:, shared:, database:, change: fn(settings) {
      server.Settings(
        ..settings,
        // A short queue: the end save asked with no connection to take is refused
          // within a few hundred milliseconds, not after the test pools' usual 5 s target.
          pool: settings.pool
          |> pog.host(through.host)
          |> pog.port(through.port)
          |> pog.queue_target(50)
          |> pog.queue_interval(100),
      )
    })
  let player =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
    |> stop_save_support.moved(time:)
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let ended = database_support.backends(on: shared, database:)
  process.kill(first_relay)
  event_wait.until("Postgres to drop the backends the relay held", fn() {
    list.all(ended, fn(backend) {
      !list.contains(database_support.backends(on: shared, database:), backend)
    })
  })
  game_client.close(game: player.game)
  // A connection that ends at the refusal has no timer to wait for, so the wait also ends
  // with the connection and the assertion below names the missing timer.
  event_wait.until(
    "the connection to wait on its retry timer after the refused end save, or to end",
    fn() {
      list.contains(
        driven_time.pending_of(time:, owner: connection),
        connection_state.save_retry_timer,
      )
      || ask_support.connections_of(started.settings.game.listener) == []
    },
  )
  assert list.contains(
    driven_time.pending_of(time:, owner: connection),
    connection_state.save_retry_timer,
  )
    as "the refused end save leaves the connection waiting on its retry timer, not ended"
  let _second_relay = relay.forwarding_in_its_own_process(through)
  event_wait.until("the pool to reconnect through the relay", fn() {
    let open = database_support.backends(on: shared, database:)
    list.length(open) >= 2
    && list.all(ended, fn(backend) { !list.contains(open, backend) })
  })
  driven_time.advance(time:, ms: save_retry.retry_wait_ms)
  login_support.await_no_game_connection(started)
  let saved =
    character_support.place_row(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character_id: player.character_id,
    )
  assert saved.position == stop_save_support.moved_to
    && saved.rotation == stop_save_support.turned_to
    as "the place the client last sent is stored by the save the timer asked again"
  assert saved.save_sequence == 1
    as "under the number the refused ask had: the same request, not a new save"
  login_support.stop(started)
}
