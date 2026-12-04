//// The server a soak run plays against: the real start (`genesis_prime.run`) on listeners of its
//// own, so a soak never meets the play server's connections, with the password filter
//// installed (`soak/soak_log_filter`) and one memory line in its output each minute, which
//// the soak alarm reads (`soak/soak_alarm`). The ready line is the real start's, then the
//// first memory line follows at once.

import genesis_prime
import genesis_prime/data/message/bit_stream.{Endpoint}
import genesis_prime/platform/login/auth_connection
import genesis_prime/root/server
import gleam/erlang/process
import gleam/io
import soak/soak_log_filter

/// The STS login's port in a soak run.
pub const sts_port = 16_600

/// The auth login's port in a soak run.
pub const auth_port = 33_115

/// The game server's port in a soak run, which the realm hands each client to.
pub const game_port = 34_000

/// How often the server says its memory, in milliseconds.
const sample_every_ms = 60_000

/// One memory line of this node: `mem t=<epoch seconds> total=<MiB> processes=<MiB> ...`.
@external(erlang, "soak_server_ffi", "sample")
fn sample() -> String

pub fn main() -> Nil {
  soak_log_filter.install()
  genesis_prime.run(change: on_soak_ports, say: fn(line) {
    io.println(line)
    io.println(sample())
    let _sampler = process.spawn(fn() { say_memory() })
    Nil
  })
}

fn say_memory() -> Nil {
  process.sleep(sample_every_ms)
  io.println(sample())
  say_memory()
}

/// The settings with the three listeners on the soak ports and the realm's game endpoint on
/// the game port.
pub fn on_soak_ports(settings settings: server.Settings) -> server.Settings {
  let auth = settings.login.auth
  let realm = auth.settings.realm
  let realm =
    auth_connection.Realm(
      ..realm,
      game_server: Endpoint(..realm.game_server, port: game_port),
    )
  server.Settings(
    ..settings,
    login: server.Login(
      sts: server.Served(..settings.login.sts, port: sts_port),
      auth: server.Served(
        ..auth,
        port: auth_port,
        settings: auth_connection.Settings(..auth.settings, realm:),
      ),
    ),
    game: server.Served(..settings.game, port: game_port),
  )
}
