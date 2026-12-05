//// The status supervisor: owns the sampler only. It is a temporary child of the server's tree,
//// so when the sampler runs out of restarts the supervisor ends and the tree loses nothing.

import genesis_prime/platform/health/health.{type Settings}
import genesis_prime/platform/health/sampler
import gleam/otp/actor
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision.{type ChildSpecification}

/// The status supervisor as a temporary child of the server's tree.
pub fn supervised(
  settings: Settings,
) -> ChildSpecification(supervisor.Supervisor) {
  builder(settings)
  |> supervisor.supervised
  |> supervision.restart(supervision.Temporary)
}

/// Starts the status supervisor as a child of the calling process.
pub fn start(settings: Settings) -> actor.StartResult(supervisor.Supervisor) {
  builder(settings) |> supervisor.start
}

fn builder(settings: Settings) -> supervisor.Builder {
  supervisor.new(supervisor.OneForOne)
  |> supervisor.restart_tolerance(
    intensity: settings.restart_intensity,
    period: settings.restart_period_s,
  )
  |> supervisor.add(sampler.supervised(settings))
}
