//// The paired load run of the health report's cost: the server under the load harness's players
//// with the report off in one run and on in the other, the CPU time of the server's node
//// for the same players.
////
//// ```
//// PGDATABASE=<migrated, empty of accounts> gleam run -m load/load_health_pair -- health
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- a_a
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- planted
//// ```
////
//// Each mode takes `pairs` (15) and `players` (200) after its name. A pair is two runs, each on a
//// server of its own in a fresh node (`load/load_run`), in alternating order: the control run has
//// the schedulers' wall time off, since the harness's own sampler is not started in either
//// (`load_run.start_server_sampling`); the health run has the settings `genesis_prime.with_health`
//// gives, whose sampler switches the flag on. The modes:
////
//// - `health`: control against the health report.
//// - `a_a`: control against control, the run's noise: its median absolute pair delta must be at
////   most 1 %.
//// - `planted`: control against control with 3 % of a control run's CPU time burnt by one
////   process (`load_health_pair_ffi:burn`): the median pair delta must be at least +2 %.
////
//// A run's number is the node's CPU time (`erlang:statistics(runtime)`, every thread of the
//// runtime) from before the first player arrives to after the step has drained, over the players
//// that finished. A pair's delta is the health (or planted) run's against the control's. A run
//// that has a failed player, a player with no local port or fewer finished players than were
//// sent stops the tool. In the health run the report file is read every 500 ms from this node,
//// and the mean `busy_share` of the reports written during the hold is set beside the
//// harness's own "server cores %" for the same hold (`load_sample.use_between`): both are the
//// share of the online normal schedulers' time that was busy.

import argv
import genesis_prime
import genesis_prime/platform/health/report.{type Report}
import genesis_prime/platform/step/runtime
import genesis_prime/root/server.{type Settings}
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import load/load_player
import load/load_run
import load/load_sample
import load/load_step
import load/load_wait_lock
import pog
import simplifile

/// What differs between the two runs of a pair.
type Arm {
  /// The server as the harness starts it, with no health report and the flag off.
  Off
  /// The server with the health report writing into `folder`.
  On(folder: String)
  /// The control, with one process that burns `burn_ms` milliseconds of CPU as the step begins.
  Planted(burn_ms: Int)
}

type Mode {
  Health
  ControlAgainstControl
  Plant
}

/// What one run measured.
type Measured {
  Measured(
    cpu_ms: Int,
    players: Int,
    pings: Int,
    /// The share of the server's cores in use (0.0 to 1.0) as `load_step.held` gives it, and over
    /// the hold alone, the window the reports' shares are taken in. The first is cut on this
    /// node's clock out of samples stamped on the server's, so it is not the hold (the two nodes'
    /// clocks start from different origins); the second takes the offset off.
    cores_share: Float,
    hold_share: Float,
    /// The `busy_share` of each report written during the hold.
    report_shares: List(Float),
  )
}

/// What a run needs that is not its arm.
type Context {
  Context(pool: pog.Connection, players: Int, arrival_ms: Int, hold_ms: Int)
}

/// A report and the monotonic millisecond this node first read it.
type Seen =
  #(Int, Report)

const default_pairs = 15

const default_players = 200

const arrival_ms = 5000

const hold_ms = 25_000

/// The planted cost, in hundredths of a percent of a control run's CPU time.
const planted_basis_points = 300

/// How often the report file is read, in milliseconds.
const read_every_ms = 500

/// The health report's period, in milliseconds (`genesis_prime.with_health`).
const report_period_ms = 5000

pub fn main() -> Nil {
  let #(mode, pairs, players) = case argv.load().arguments {
    ["health", ..rest] -> parsed(Health, rest)
    ["a_a", ..rest] -> parsed(ControlAgainstControl, rest)
    ["planted", ..rest] -> parsed(Plant, rest)
    _ ->
      panic as "usage: load/load_health_pair -- health|a_a|planted [pairs] [players]"
  }
  load_run.start_clients()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      what: "the pool for the accounts started",
    )
  let context = Context(pool: started.data, players:, arrival_ms:, hold_ms:)
  let #(other, first_account) = case mode {
    Plant -> {
      let pilot = measure(arm: Off, context:, first_account: 0, label: "pilot")
      let burn_ms = pilot.cpu_ms * planted_basis_points / 10_000
      io.println(
        "planted: "
        <> int.to_string(burn_ms)
        <> " ms of CPU, 3 % of the pilot's "
        <> int.to_string(pilot.cpu_ms)
        <> " ms",
      )
      #(Planted(burn_ms:), players)
    }
    Health | ControlAgainstControl -> #(Off, 0)
  }
  let results =
    run_pairs(
      mode:,
      other:,
      context:,
      pair: 1,
      pairs:,
      first_account:,
      done: [],
    )
  summarise(mode:, results:)
}

fn parsed(mode: Mode, rest: List(String)) -> #(Mode, Int, Int) {
  case rest {
    [] -> #(mode, default_pairs, default_players)
    [pairs] -> #(mode, number(pairs), default_players)
    [pairs, players] -> #(mode, number(pairs), number(players))
    _ ->
      panic as "usage: load/load_health_pair -- health|a_a|planted [pairs] [players]"
  }
}

fn number(text: String) -> Int {
  load_wait_lock.expect(int.parse(text), what: "an argument is a whole number")
}

/// The pairs from `pair` to `pairs`, each as the control run's measure and the other run's, in
/// pair order. The control runs first in an odd pair and second in an even one.
fn run_pairs(
  mode mode: Mode,
  other other: Arm,
  context context: Context,
  pair pair: Int,
  pairs pairs: Int,
  first_account first_account: Int,
  done done: List(#(Measured, Measured)),
) -> List(#(Measured, Measured)) {
  case pair > pairs {
    True -> list.reverse(done)
    False -> {
      let other_arm = case mode {
        Health -> On(folder: folder_for(pair))
        ControlAgainstControl | Plant -> other
      }
      let label = fn(which: String) {
        "pair " <> int.to_string(pair) <> " " <> which
      }
      let next = first_account + context.players
      let #(control, second) = case pair % 2 == 1 {
        True -> {
          let control =
            measure(arm: Off, context:, first_account:, label: label("control"))
          let second =
            measure(
              arm: other_arm,
              context:,
              first_account: next,
              label: label(arm_name(other_arm)),
            )
          #(control, second)
        }
        False -> {
          let second =
            measure(
              arm: other_arm,
              context:,
              first_account:,
              label: label(arm_name(other_arm)),
            )
          let control =
            measure(
              arm: Off,
              context:,
              first_account: next,
              label: label("control"),
            )
          #(control, second)
        }
      }
      run_pairs(
        mode:,
        other:,
        context:,
        pair: pair + 1,
        pairs:,
        first_account: next + context.players,
        done: [#(control, second), ..done],
      )
    }
  }
}

fn arm_name(arm: Arm) -> String {
  case arm {
    Off -> "control (again)"
    On(folder: _) -> "health"
    Planted(burn_ms: _) -> "planted"
  }
}

/// An empty folder: an old report left in it would be read as the run's own.
fn fresh_folder(folder: String) -> Nil {
  case simplifile.delete(folder) {
    Ok(Nil) | Error(simplifile.Enoent) -> Nil
    Error(error) ->
      panic as { "the old report folder was removed: " <> string.inspect(error) }
  }
  load_wait_lock.expect(
    simplifile.create_directory_all(folder),
    what: "the report's folder was made",
  )
}

fn folder_for(pair: Int) -> String {
  "build/health_pair/pair-" <> int.to_string(pair)
}

/// One run: a fresh server node with the arm's settings, the players of the harness's step, and
/// the node's CPU time over it. Prints the run's line.
fn measure(
  arm arm: Arm,
  context context: Context,
  first_account first_account: Int,
  label label: String,
) -> Measured {
  let peer = load_run.start_peer()
  let file = case arm {
    On(folder:) -> {
      fresh_folder(folder)
      Some(folder <> "/health.rec")
    }
    Off | Planted(burn_ms: _) -> None
  }
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_sampling(sampling: False, change: with_arm(arm, _))
    })
  let flag_on = load_run.in_peer(peer, wall_time_on)
  assert flag_on == is_on(arm)
    as {
      label <> ": the schedulers' wall time is on exactly in the health run"
    }
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let accounts =
    load_player.accounts(first: first_account, count: context.players)
  load_player.seed(pool: context.pool, accounts:)
  let poller = option.map(file, start_poller)
  let clock_offset_ms = peer_clock_ahead_ms(peer)
  let cpu_before = load_run.in_peer(peer, cpu_ms)
  case arm {
    Planted(burn_ms:) -> load_run.in_peer(peer, fn() { burn(burn_ms) })
    Off | On(folder: _) -> Nil
  }
  let outcome =
    load_run.run_step_walking(
      ports:,
      accounts:,
      arrival_ms: context.arrival_ms,
      hold_ms: context.hold_ms,
      walking: False,
      presses_at_ms: [],
      reading: load_player.DropFrames,
      sample_server: fn() {
        load_run.in_peer(peer, fn() { load_sample.take(settings) })
      },
    )
  let cpu_after = load_run.in_peer(peer, cpu_ms)
  let seen = option.map(poller, finish_poller) |> option.unwrap([])
  load_run.stop_peer(peer)
  let observation = outcome.observation
  let finished = list.length(outcome.stage_times)
  assert observation.failures == 0 && observation.unconnected == 0
    as { label <> ": a player failed or found no local port" }
  assert finished == context.players
    as { label <> ": a player did not finish its path" }
  let measured =
    Measured(
      cpu_ms: cpu_after - cpu_before,
      players: finished,
      pings: list.length(observation.ping_round_trip_us),
      cores_share: load_sample.use_between(load_step.held(
        observation:,
        samples: observation.server,
      )),
      hold_share: load_sample.use_between(load_step.within(
        samples: observation.server,
        from: observation.arrived_ms + clock_offset_ms,
        to: observation.held_ms + clock_offset_ms,
      )),
      report_shares: shares_in(
        seen,
        from_ms: observation.arrived_ms + report_period_ms + read_every_ms,
        to_ms: observation.held_ms + read_every_ms,
      ),
    )
  io.println(line(label:, measured:))
  measured
}

/// How far the server node's monotonic clock is ahead of this node's, in milliseconds. Each node
/// counts from its own start, so a sample the server stamped is read against a time of this node
/// only with the offset taken off. The server's clock is read between two readings of this one
/// and the middle of those two is taken as the moment.
fn peer_clock_ahead_ms(peer: load_run.Peer) -> Int {
  let before = runtime.now().monotonic_ms
  let theirs = load_run.in_peer(peer, fn() { runtime.now().monotonic_ms })
  let after = runtime.now().monotonic_ms
  theirs - { before + after } / 2
}

/// Whether the arm's server has the schedulers' wall time on: the health sampler switches it on
/// and nothing else in the run does.
fn is_on(arm: Arm) -> Bool {
  case arm {
    On(folder: _) -> True
    Off | Planted(burn_ms: _) -> False
  }
}

fn with_arm(arm: Arm, settings: Settings) -> Settings {
  let settings = load_run.on_free_ports(settings)
  case arm {
    On(folder:) ->
      genesis_prime.with_health(settings:, read: fn(_name) { Ok(folder) })
    Off | Planted(burn_ms: _) -> settings
  }
}

/// A run's line: its CPU time, its players, its CPU time for each, its pings, and the two
/// busy shares of its hold (the report's only in a health run).
fn line(label label: String, measured measured: Measured) -> String {
  label
  <> ": cpu "
  <> int.to_string(measured.cpu_ms)
  <> " ms, players "
  <> int.to_string(measured.players)
  <> ", cpu per player "
  <> float.to_string(per_player(measured))
  <> " ms, pings "
  <> int.to_string(measured.pings)
  <> ", server cores in the hold "
  <> percent(measured.hold_share)
  <> " (load_step.held gives "
  <> percent(measured.cores_share)
  <> ")"
  <> ", report busy share "
  <> case measured.report_shares {
    [] -> "none"
    shares ->
      percent(float.sum(shares) /. int.to_float(list.length(shares)))
      <> " over "
      <> int.to_string(list.length(shares))
      <> " reports"
  }
}

fn per_player(measured: Measured) -> Float {
  int.to_float(measured.cpu_ms) /. int.to_float(measured.players)
}

fn percent(share: Float) -> String {
  float.to_string(int.to_float(float.round(share *. 1000.0)) /. 10.0) <> " %"
}

/// The `busy_share` of each report first read from `from_ms` to `to_ms`.
fn shares_in(
  seen: List(Seen),
  from_ms from_ms: Int,
  to_ms to_ms: Int,
) -> List(Float) {
  list.filter_map(seen, fn(entry) {
    case entry.0 >= from_ms && entry.0 <= to_ms {
      True -> option.to_result(entry.1.busy_share, Nil)
      False -> Error(Nil)
    }
  })
}

/// The reader of the report file: it reads every `read_every_ms` and keeps each report that
/// differs from the one before, until it is told to stop, and then sends what it kept. The
/// subject it is stopped through is made in its own process, which alone may receive on it.
fn start_poller(file: String) -> #(Subject(Nil), Subject(List(Seen))) {
  let told = process.new_subject()
  let announced = process.new_subject()
  let _poller =
    process.spawn_unlinked(fn() {
      let stop = process.new_subject()
      process.send(announced, stop)
      poll(file:, stop:, told:, seen: [])
    })
  let stop =
    load_wait_lock.expect(
      process.receive(announced, within: 5000),
      what: "the reader of the report file began",
    )
  #(stop, told)
}

fn poll(
  file file: String,
  stop stop: Subject(Nil),
  told told: Subject(List(Seen)),
  seen seen: List(Seen),
) -> Nil {
  case process.receive(stop, within: read_every_ms) {
    Ok(Nil) -> process.send(told, list.reverse(seen))
    Error(Nil) -> {
      let now = runtime.now().monotonic_ms
      poll(file:, stop:, told:, seen: newest(file:, now:, seen:))
    }
  }
}

/// The report in the file, added to `seen` with the time `now` when it is one that `seen` lacks.
/// A file that is not there yet, or holds no whole record (the writer truncates it before it
/// writes), adds nothing; any other failure to read stops the tool.
fn newest(
  file file: String,
  now now: Int,
  seen seen: List(Seen),
) -> List(Seen) {
  case simplifile.read(file) {
    Error(simplifile.Enoent) -> seen
    Error(error) ->
      panic as { "the report file was read: " <> string.inspect(error) }
    Ok(text) ->
      case report.latest(text), seen {
        None, _ -> seen
        Some(current), [#(_, last), ..]
          if last.seq == current.seq && last.generation == current.generation
        -> seen
        Some(current), _ -> [#(now, current), ..seen]
      }
  }
}

fn finish_poller(poller: #(Subject(Nil), Subject(List(Seen)))) -> List(Seen) {
  process.send(poller.0, Nil)
  load_wait_lock.expect(
    process.receive(poller.1, within: 5000),
    what: "the reader of the report file ended",
  )
}

/// The pairs' deltas, the gate of the mode and the verdict.
fn summarise(
  mode mode: Mode,
  results results: List(#(Measured, Measured)),
) -> Nil {
  let deltas =
    list.map(results, fn(pair) { delta_basis_points(pair.0, pair.1) })
  let median = load_step.percentile(values: deltas, percent: 50)
  let median_absolute =
    load_step.percentile(
      values: list.map(deltas, int.absolute_value),
      percent: 50,
    )
  let lowest = fn(measures: List(Measured)) {
    list.map(measures, per_player)
    |> list.reduce(float.min)
    |> result.unwrap(0.0)
  }
  let min_delta =
    float.round(
      {
        lowest(list.map(results, fn(pair) { pair.1 }))
        /. lowest(list.map(results, fn(pair) { pair.0 }))
        -. 1.0
      }
      *. 10_000.0,
    )
  io.println(
    "pair deltas: " <> string.join(list.map(deltas, basis_points), ", "),
  )
  io.println(
    "median pair delta "
    <> basis_points(median)
    <> "; median absolute pair delta "
    <> basis_points(median_absolute)
    <> "; delta of the lowest cpu per player of each arm "
    <> basis_points(min_delta),
  )
  io.println(case mode {
    Health ->
      "health: median pair delta "
      <> basis_points(median)
      <> case median <= 100 {
        True -> " is within +1 % (pass if the A/A and planted runs resolve it)"
        False -> " is above +1 %"
      }
    ControlAgainstControl ->
      "A/A: median absolute pair delta "
      <> basis_points(median_absolute)
      <> case median_absolute <= 100 {
        True -> " is within 1 %"
        False ->
          " is above 1 %: unresolved at " <> basis_points(median_absolute)
      }
    Plant ->
      "planted +3 % seen as median "
      <> basis_points(median)
      <> case median >= 200 {
        True -> " (at least +2 %)"
        False -> " (under +2 %): unresolved"
      }
  })
}

/// The other run's CPU time for each player against the control's, in hundredths of a percent.
fn delta_basis_points(control: Measured, other: Measured) -> Int {
  float.round({ per_player(other) /. per_player(control) -. 1.0 } *. 10_000.0)
}

fn basis_points(value: Int) -> String {
  let sign = case value < 0 {
    True -> "-"
    False -> "+"
  }
  let size = int.absolute_value(value)
  let fraction = int.to_string(size % 100)
  sign
  <> int.to_string(size / 100)
  <> "."
  <> string.pad_start(fraction, to: 2, with: "0")
  <> " %"
}

@external(erlang, "load_health_pair_ffi", "cpu_ms")
fn cpu_ms() -> Int

@external(erlang, "load_health_pair_ffi", "wall_time_on")
fn wall_time_on() -> Bool

@external(erlang, "load_health_pair_ffi", "burn")
fn burn(ms: Int) -> Nil
