//// What a game connection holds of the shared content, on a server started with the settings
//// the program's own start makes (`genesis_prime.settings`) over content planted under a key
//// of the test's. Expected values come from these places.
//// - A server with the play content's size, measured before the listener stopped holding the
////   content: Ranch copies a listener's options out of its ETS table into every connection, and
////   a game connection held 41 MB when accepted.
//// - `erts_debug:same`: whether two terms are the very same words, which a term read from a
////   persistent term is and a copy of it out of ETS is not.
//// - `erts_debug:flat_size`: the words a term takes when it is copied whole.

import bots/login_client
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/platform/socket/listener
import genesis_prime/root/content/class_resource as content_class_resource
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/server
import gleam/erlang/process.{type Name, type Pid}
import gleam/int
import gleam/list
import gleam/result
import mug
import root/ask_support
import shared/creature/spawn_support
import support/driven_time
import support/event_wait
import support/literal_area
import support/login_support
import tools/owned_test

@external(erlang, "connection_actor_support_ffi", "rule_state")
fn rule_state(connection: Pid) -> game_connection.State

@external(erlang, "connection_actor_support_ffi", "collected_memory")
fn collected_memory(connection: Pid) -> Int

@external(erlang, "connection_actor_support_ffi", "listener_supervisor")
fn listener_supervisor(listener: Name(Nil)) -> Result(Pid, Nil)

/// The bytes of one word of the runtime.
const word_bytes = 8

fn ids(from from: Int, count count: Int) -> List(SpawnId) {
  int.range(from:, to: from + count, with: [], run: fn(found, id) {
    [SpawnId(id), ..found]
  })
}

/// A server whose listeners and maps run over the content under `key`, its game listener
/// made as the program's own start makes it.
fn started_over(
  key key: Key,
  time time: driven_time.Time,
) -> login_support.Started {
  let own = login_support.servers_settings_on_over(time:, spawns: key)
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: own.game.settings),
      world: server.World(..settings.world, spawns: key),
    )
  })
}

/// A client connected to the game server that has had its first message, and the one
/// connection the listener then holds.
fn connected(started: login_support.Started) -> #(mug.Socket, Pid) {
  let client = login_client.connect(login_support.ports(started).game_port)
  let assert Ok(_hello) = mug.receive(client, ask_support.beyond_the_test_ms)
    as "the game server says hello to a new connection"
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the listener holds the one client's connection"
  #(client, connection)
}

fn held(connection: Pid) -> connection_state.Settings {
  game_connection.settings_of(rule_state(connection))
}

/// Whether the connection's content is the very terms the load put under `key`.
fn reads(connection connection: Pid, key key: Key) -> Bool {
  let settings = held(connection)
  literal_area.same_term(
    settings.loaded_spawns,
    content_spawn.loaded_spawns(key:),
  )
  && literal_area.same_term(
    settings.class_resources,
    content_class_resource.classes(key:),
  )
}

// Whole server: the copy is made by Ranch between two processes, which no rule sees
pub fn a_game_connections_memory_does_not_grow_with_the_content_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let small_key = spawn_support.key_without_spawns()
  let large_key =
    spawn_support.key_with_loaded_spawns(ids(from: 1, count: 100_000))
  let large_bytes =
    literal_area.flat_size(content_spawn.loaded_spawns(key: large_key))
    * word_bytes
  assert large_bytes > 1_000_000 as "the planted content is large"
  let small = started_over(key: small_key, time:)
  let large = started_over(key: large_key, time:)
  let #(_small_client, small_connection) = connected(small)
  let #(_large_client, large_connection) = connected(large)
  // The read of the state returns once the connection has taken its first input.
  let _taken = #(rule_state(small_connection), rule_state(large_connection))
  let grown =
    collected_memory(large_connection) - collected_memory(small_connection)
  assert int.absolute_value(grown) < large_bytes / 10
    as {
      "the connection of the large content holds "
      <> int.to_string(grown)
      <> " bytes more than the connection of the small one, of content of "
      <> int.to_string(large_bytes)
      <> " bytes"
    }
  login_support.stop(small)
  login_support.stop(large)
}

// Whole server: a listener is restarted by the server's supervisor, which only a started tree has
pub fn a_listener_started_again_gives_its_connections_the_same_content_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let key = spawn_support.key_with_loaded_spawns(ids(from: 1, count: 100))
  let started = started_over(key:, time:)
  let #(_client, first) = connected(started)
  assert reads(connection: first, key:)
    as "a connection reads the content from the load's terms"
  let listener_name = started.settings.game.listener
  let assert Ok(before) = listener_supervisor(listener_name)
    as "the game listener runs"
  process.kill(before)
  event_wait.until("the game listener to be started again", fn() {
    // The name has a port only once the listener that took the old one's place listens.
    result.is_ok(listener.port(listener_name))
    && case listener_supervisor(listener_name) {
      Ok(now) -> now != before
      // No listener is registered yet, and Ranch fails a question about its connections.
      Error(Nil) -> False
    }
    && ask_support.connections_of(listener_name) == []
  })
  let #(_client, again) = connected(started)
  assert again != first as "the restarted listener made a new connection"
  assert reads(connection: again, key:)
    as "a connection of the restarted listener reads the same terms"
  login_support.stop(started)
}

// Whole server: two trees in one VM, each with a listener of its own
pub fn two_servers_in_one_vm_keep_their_content_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let one_key = spawn_support.key_with_loaded_spawns(ids(from: 1, count: 100))
  let other_key =
    spawn_support.key_with_loaded_spawns(ids(from: 1001, count: 100))
  let one = started_over(key: one_key, time:)
  let other = started_over(key: other_key, time:)
  let #(_one_client, one_connection) = connected(one)
  let #(_other_client, other_connection) = connected(other)
  list.each(
    [#(one_connection, one_key), #(other_connection, other_key)],
    fn(pair) {
      assert reads(connection: pair.0, key: pair.1)
        as "a connection reads the terms of its own server's key"
    },
  )
  assert held(one_connection).loaded_spawns
    != held(other_connection).loaded_spawns
    as "the two servers' connections hold different content"
  login_support.stop(one)
  login_support.stop(other)
}
