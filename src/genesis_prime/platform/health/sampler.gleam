//// The sampler: one actor that, each tick, reads the runtime, the logger and the counters and
//// writes one framed record to the health file with one truncating write.

import genesis_prime/platform/health/health.{type Settings, type Tick, Tick}
import genesis_prime/platform/health/report.{type Reading, type Streak, Writing}
import gleam/erlang/process.{type Subject}
import gleam/option.{type Option, None}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}

/// What the sampler holds between ticks: its settings, its own subject, the
/// reading its next share is taken from and whether its last write failed.
type State {
  State(
    settings: Settings,
    subject: Subject(Tick),
    previous: Option(Reading),
    streak: Streak,
  )
}

/// The sampler as a permanent child of the status supervisor, with the
/// shutdown time the settings give.
pub fn supervised(settings: Settings) -> ChildSpecification(Subject(Tick)) {
  supervision.worker(fn() { start(settings) })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: settings.shutdown_ms)
}

fn start(settings: Settings) -> actor.StartResult(Subject(Tick)) {
  actor.new_with_initialiser(5000, fn(subject) {
    let _generation = health.next_generation(settings.counters)
    health.enable_wall_time()
    process.send(subject, Tick)
    Ok(
      actor.initialised(State(
        settings:,
        subject:,
        previous: None,
        streak: Writing,
      ))
      |> actor.returning(subject),
    )
  })
  |> actor.on_message(handle)
  |> actor.start
}

fn handle(state: State, _tick: Tick) -> actor.Next(State, Tick) {
  state.settings.schedule(state.subject, state.settings.period_ms)
  actor.continue(state)
}
