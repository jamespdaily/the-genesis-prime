//// The server a soak run plays against. Not written yet: `on_soak_ports` changes nothing.

import genesis_prime/root/server

/// The STS login's port in a soak run.
pub const sts_port = 16_600

/// The auth login's port in a soak run.
pub const auth_port = 33_115

/// The game server's port in a soak run, which the realm hands each client to.
pub const game_port = 34_000

/// The settings with the three listeners on the soak ports and the realm's game endpoint on
/// the game port.
pub fn on_soak_ports(settings settings: server.Settings) -> server.Settings {
  settings
}
