//// The looker: one actor that, each tick, lists the running maps, asks each once for its look,
//// gathers the answers and writes one record of them.

import genesis_prime/platform/health/health.{type LookSettings, type Tick}
import gleam/erlang/process.{type Subject}
import gleam/otp/actor

/// Starts a looker with the settings. It sends itself its first tick, as the sampler does, and
/// gives the subject a tick is sent to.
pub fn start(
  _settings: LookSettings(running),
) -> actor.StartResult(Subject(Tick)) {
  panic as "not built"
}
