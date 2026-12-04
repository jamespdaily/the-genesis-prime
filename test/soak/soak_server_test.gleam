//// The soak server's ports (`soak/soak_server`): a soak run plays against its own listeners,
//// never the play server's, and the realm hands the client to the listener that serves the
//// game. Layer: the settings rule, no process. Expected values come from these places.
//// - The play server's ports are the client's own: STS 6600, auth 23115, game 24000
////   (`genesis_prime.login`, `play-service/lib.sh`'s `game_port`). A soak run must hold none of
////   them, so it never meets the play server's connections.
//// - The client is handed to the realm's game endpoint (`auth_connection.Realm.game_server`),
////   so its port is the game listener's.
//// - The launcher gives the sitting bots the same three ports as `--ports` (its `soak_ports`).

import genesis_prime/data/message/bit_stream.{Endpoint}
import genesis_prime/platform/login/auth_connection
import genesis_prime/root/server
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/string
import pog
import simplifile
import soak/soak_server
import support/driven_time
import support/login_support
import tools/owned_test

pub fn the_soak_ports_and_the_realm_endpoint_are_none_of_the_play_servers_and_agree_test() -> Nil {
  use <- owned_test.run(10_000)
  let base =
    login_support.settings(
      pool: pog.default_config(process.new_name("pool")),
      time: driven_time.new(),
    )
  let settings = soak_server.on_soak_ports(settings: base)
  let ports = [
    settings.login.sts.port,
    settings.login.auth.port,
    settings.game.port,
  ]
  assert ports == [16_600, 33_115, 34_000]
    as "the soak's own ports: STS, auth and game"
  list.each(ports, fn(port) {
    assert !list.contains([6600, 23_115, 24_000], port)
      as "no soak port is a port of the play server"
  })
  assert list.unique(ports) == ports as "the three listeners hold three ports"
  let realm = settings.login.auth.settings.realm
  assert realm.game_server.port == settings.game.port
    as "the realm hands each client to the port the game listener holds"
  assert realm.game_server.address == base_address(base)
    as "only the realm's port changes, not the address it hands out"
  let assert Ok(launcher) = simplifile.read("scripts/workflow/soak/run.sh")
    as "the launcher script is in the repository"
  let ports_text = string.join(list.map(ports, int.to_string), ",")
  assert string.contains(launcher, "soak_ports=" <> ports_text <> "\n")
    as "the launcher plays the sitting bots on the same three ports"
}

fn base_address(settings: server.Settings) -> Int {
  let auth_connection.Realm(game_server: Endpoint(address:, ..), ..) =
    settings.login.auth.settings.realm
  address
}
