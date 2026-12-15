//// The paired load run of the health report's cost: the server under the load harness's players
//// with the report off in one run and on in the other, the CPU time of the server's node
//// for the same players.
////
//// ```
//// PGDATABASE=<migrated, empty of accounts> gleam run -m load/load_health_pair -- health
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- a_a
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- planted
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- look
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- look_a_a
//// PGDATABASE=...                           gleam run -m load/load_health_pair -- look_planted
//// ```
////
//// Each mode takes `pairs` (15) and `players` (200) after its name. A pair is two runs, each on a
//// server of its own in a fresh node (`load/load_run`), in alternating order. The control run of
//// the first three modes has the schedulers' wall time off, since the harness's own sampler is
//// not started in either (`load_run.start_server_sampling`); the health run has the settings
//// `genesis_prime.with_health` gives, the sampler, which switches the flag on, and the looker.
//// The control run of the `look` modes has the same settings with `look: None`
//// (`load_run.with_health_of`), so the two runs differ in the look alone. The modes:
////
//// - `health`: control against the health report.
//// - `a_a`: control against control, the run's noise: its median absolute pair delta must be at
////   most 1 %.
//// - `planted`: control against control with 3 % of a control run's CPU time burnt by one
////   process (`load_health_pair_ffi:burn`): the median pair delta must be at least +2 %.
//// - `look`, `look_a_a`, `look_planted`: the same three, with the sampler alone as the control and,
////   in `look`, the sampler and the looker as the other run.
////
//// A run's number is the node's CPU time (`erlang:statistics(runtime)`, every thread of the
//// runtime) from before the first player arrives to after the step has drained, over the players
//// that finished. A pair's delta is the health (or planted) run's against the control's. A run
//// that has a failed player, a player with no local port or fewer finished players than were
//// sent stops the tool. In a run with the sampler the report file is read every 500 ms from this
//// node, and the mean `busy_share` of the reports written during the hold is set beside the
//// harness's own "server cores %" for the same hold (`load_sample.use_between`): both are the
//// share of the online normal schedulers' time that was busy.
////
//// In a run with the looker the look file is read every 500 ms as well, and the run stops unless,
//// over the reads first made during the hold: the last look holds the players that finished and
//// as many players as the report's `units.active` (every player here is a real-protocol player,
//// so each has a unit process); it holds spawns, as many as one ask of the running maps given
//// shortly before the hold's end; no look lists a map that did not answer or ended; and the
//// looks' distinct `seq` values are at least the hold divided by the looker's period plus the
//// longest `took_ms`, less one. Each such run prints the population of each count.

import argv
import genesis_prime
import genesis_prime/map/registry
import genesis_prime/platform/health/health
import genesis_prime/platform/health/look.{type Look}
import genesis_prime/platform/health/report.{type Report}
import genesis_prime/platform/health/tree
import genesis_prime/platform/step/runtime
import genesis_prime/root/server.{type Settings}
import gleam/bit_array
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import load/load_player
import load/load_run.{NoHealth, SamplerAndLook, SamplerOnly}
import load/load_sample
import load/load_step.{type Observation}
import load/load_wait_lock
import pog
import simplifile

/// What differs between the two runs of a pair: the health report the server starts with and
/// the CPU time one process burns as the step begins, when there is one.
type Arm {
  Arm(health: load_run.Health, burn_ms: Option(Int))
}

type Mode {
  Health
  ControlAgainstControl
  Plant
  Look
  SamplerAgainstSampler
  PlantOnSampler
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

/// A record and the monotonic millisecond this node first read it, with the size in bytes of the
/// text it was read from.
type Seen(record) {
  Seen(at_ms: Int, bytes: Int, record: record)
}

/// A file the poller reads and how it tells one record from the next.
type Reader(record) {
  Reader(
    file: String,
    decode: fn(String) -> Result(record, Nil),
    same: fn(record, record) -> Bool,
  )
}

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

/// How long before the hold's end the maps are asked for their spawns once, in milliseconds.
const ask_before_hold_end_ms = 3000

/// How long the maps have to list themselves and to answer that ask, in milliseconds.
const ask_wait_ms = 2000

const usage =
  "usage: load/load_health_pair -- health|a_a|planted|look|look_a_a|look_planted [pairs] [players]"

pub fn main() -> Nil {
  let #(mode, pairs, players) = case argv.load().arguments {
    ["health", ..rest] -> parsed(Health, rest)
    ["a_a", ..rest] -> parsed(ControlAgainstControl, rest)
    ["planted", ..rest] -> parsed(Plant, rest)
    ["look", ..rest] -> parsed(Look, rest)
    ["look_a_a", ..rest] -> parsed(SamplerAgainstSampler, rest)
    ["look_planted", ..rest] -> parsed(PlantOnSampler, rest)
    _ -> panic as usage
  }
  load_run.start_clients()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      what: "the pool for the accounts started",
    )
  let context = Context(pool: started.data, players:, arrival_ms:, hold_ms:)
  let control = case mode {
    Health | ControlAgainstControl | Plant ->
      Arm(health: NoHealth, burn_ms: None)
    Look | SamplerAgainstSampler | PlantOnSampler ->
      Arm(health: SamplerOnly, burn_ms: None)
  }
  let #(other, first_account) = case mode {
    Health | Look -> #(Arm(..control, health: SamplerAndLook), 0)
    ControlAgainstControl | SamplerAgainstSampler -> #(control, 0)
    Plant | PlantOnSampler -> {
      let pilot =
        measure(
          arm: control,
          folder: "build/health_pair/pilot",
          context:,
          first_account: 0,
          label: "pilot",
        )
      let burn_ms = pilot.cpu_ms * planted_basis_points / 10_000
      io.println(
        "planted: "
        <> int.to_string(burn_ms)
        <> " ms of CPU, 3 % of the pilot's "
        <> int.to_string(pilot.cpu_ms)
        <> " ms",
      )
      #(Arm(..control, burn_ms: Some(burn_ms)), players)
    }
  }
  io.println(
    "control: " <> describe(control) <> "; other run: " <> describe(other),
  )
  let results =
    run_pairs(
      control:,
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
    _ -> panic as usage
  }
}

fn number(text: String) -> Int {
  load_wait_lock.expect(int.parse(text), what: "an argument is a whole number")
}

/// The pairs from `pair` to `pairs`, each as the control run's measure and the other run's, in
/// pair order. The control runs first in an odd pair and second in an even one.
fn run_pairs(
  control control_arm: Arm,
  other other_arm: Arm,
  context context: Context,
  pair pair: Int,
  pairs pairs: Int,
  first_account first_account: Int,
  done done: List(#(Measured, Measured)),
) -> List(#(Measured, Measured)) {
  case pair > pairs {
    True -> list.reverse(done)
    False -> {
      let label = fn(which: String) {
        "pair " <> int.to_string(pair) <> " " <> which
      }
      let run_control = fn(first_account) {
        measure(
          arm: control_arm,
          folder: folder_for(pair, "control"),
          context:,
          first_account:,
          label: label("control"),
        )
      }
      let run_other = fn(first_account) {
        measure(
          arm: other_arm,
          folder: folder_for(pair, "other"),
          context:,
          first_account:,
          label: label(arm_name(other_arm)),
        )
      }
      let next = first_account + context.players
      let #(control, other) = case pair % 2 == 1 {
        True -> {
          let control = run_control(first_account)
          #(control, run_other(next))
        }
        False -> {
          let other = run_other(first_account)
          #(run_control(next), other)
        }
      }
      run_pairs(
        control: control_arm,
        other: other_arm,
        context:,
        pair: pair + 1,
        pairs:,
        first_account: next + context.players,
        done: [#(control, other), ..done],
      )
    }
  }
}

fn arm_name(arm: Arm) -> String {
  case arm.burn_ms, arm.health {
    Some(_), _ -> "planted"
    None, NoHealth -> "control (again)"
    None, SamplerOnly -> "sampler (again)"
    None, SamplerAndLook -> "sampler and look"
  }
}

/// What the arm starts the server with, in words.
fn describe(arm: Arm) -> String {
  case arm.health {
    NoHealth -> "no health report"
    SamplerOnly -> "the sampler alone"
    SamplerAndLook -> "the sampler and the looker"
  }
  <> case arm.burn_ms {
    Some(burn_ms) -> " and " <> int.to_string(burn_ms) <> " ms of CPU burnt"
    None -> ""
  }
}

fn folder_for(pair: Int, run: String) -> String {
  "build/health_pair/pair-" <> int.to_string(pair) <> "-" <> run
}

/// One run: a fresh server node with the arm's settings, the players of the harness's step, and
/// the node's CPU time over it. Prints the run's line, and for a run with the looker what the
/// look file held.
fn measure(
  arm arm: Arm,
  folder folder: String,
  context context: Context,
  first_account first_account: Int,
  label label: String,
) -> Measured {
  let peer = load_run.start_peer()
  case is_on(arm) {
    True -> load_run.fresh_folder(folder)
    False -> Nil
  }
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_sampling(sampling: False, change: fn(settings) {
        load_run.with_health_of(
          settings: load_run.on_free_ports(settings),
          arm: arm.health,
          folder:,
        )
      })
    })
  let flag_on = load_run.in_peer(peer, wall_time_on)
  assert flag_on == is_on(arm)
    as {
      label
      <> ": the schedulers' wall time is on exactly in a run that has the sampler"
    }
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let accounts =
    load_player.accounts(first: first_account, count: context.players)
  load_player.seed(pool: context.pool, accounts:)
  let report_poller = case is_on(arm) {
    True -> Some(start_poller(report_reader(folder <> "/health.rec")))
    False -> None
  }
  let look_poller = case arm.health {
    SamplerAndLook -> Some(start_poller(look_reader(folder <> "/look.rec")))
    NoHealth | SamplerOnly -> None
  }
  let spawns_asked = case arm.health {
    SamplerAndLook -> Some(ask_spawns_late(peer:, settings:, context:))
    NoHealth | SamplerOnly -> None
  }
  let clock_offset_ms = peer_clock_ahead_ms(peer)
  let cpu_before = load_run.in_peer(peer, cpu_ms)
  case arm.burn_ms {
    Some(burn_ms) -> load_run.in_peer(peer, fn() { burn(burn_ms) })
    None -> Nil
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
  let reports = option.map(report_poller, finish_poller) |> option.unwrap([])
  let looks = option.map(look_poller, finish_poller) |> option.unwrap([])
  let observation = outcome.observation
  let finished = list.length(outcome.stage_times)
  let ran_whole =
    observation.failures == 0
    && observation.unconnected == 0
    && finished == context.players
  // A run that did not finish its players is stopped below with its own cause; the ask is awaited
  // only for a run that passes those conditions, so it cannot hide the cause behind its own wait.
  let asked_spawns = case ran_whole {
    True -> option.map(spawns_asked, finish_ask)
    False -> None
  }
  load_run.stop_peer(peer)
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
        reports,
        from_ms: observation.arrived_ms + report_period_ms + read_every_ms,
        to_ms: observation.held_ms + read_every_ms,
      ),
    )
  io.println(line(label:, measured:))
  case asked_spawns {
    Some(asked_spawns) ->
      judge_look(
        label:,
        context:,
        observation:,
        period_ms: look_period_ms(settings),
        looks:,
        reports:,
        asked_spawns:,
        finished:,
      )
    None -> Nil
  }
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
  case arm.health {
    SamplerOnly | SamplerAndLook -> True
    NoHealth -> False
  }
}

/// The looker's period in the settings the server started with, in milliseconds.
fn look_period_ms(settings: Settings) -> Int {
  case settings.health {
    Some(health.Settings(look: Some(health.LookChild(period_ms:, ..)), ..)) ->
      period_ms
    _ ->
      panic as "the server with the looker has health settings that hold the looker"
  }
}

/// Gives, from a process of its own, the number of spawns the running maps answer with when the
/// hold has `ask_before_hold_end_ms` left: the subject receives it once. The hold begins
/// `context.arrival_ms` after the step does, and the step begins just after this call.
fn ask_spawns_late(
  peer peer: load_run.Peer,
  settings settings: Settings,
  context context: Context,
) -> Subject(Int) {
  let asked = process.new_subject()
  let ask_at_ms =
    runtime.now().monotonic_ms
    + context.arrival_ms
    + context.hold_ms
    - ask_before_hold_end_ms
  let _asker =
    process.spawn_unlinked(fn() {
      process.sleep(int.max(0, ask_at_ms - runtime.now().monotonic_ms))
      process.send(
        asked,
        load_run.in_peer(peer, fn() { spawns_in_the_maps(settings) }),
      )
    })
  asked
}

fn finish_ask(asked: Subject(Int)) -> Int {
  load_wait_lock.expect(
    process.receive(asked, within: ask_wait_ms * 2),
    what: "the maps were asked for their spawns",
  )
}

/// Runs in the server's node: sends every running map one `Look` as the looker does
/// (`genesis_prime.target_of_running`), and gives the number of spawns they answer with in all.
fn spawns_in_the_maps(settings: Settings) -> Int {
  let running =
    load_wait_lock.expect(
      registry.running(
        maps: settings.world.maps,
        deadline_ms: runtime.now().monotonic_ms + ask_wait_ms,
      ),
      what: "the registry listed the running maps",
    )
  let answers = process.new_subject()
  list.each(running, fn(map) {
    let _map_pid =
      load_wait_lock.expect(
        genesis_prime.target_of_running(map).ask(fn(answer) {
          process.send(answers, answer)
        }),
        what: "a running map took the Look",
      )
    Nil
  })
  list.fold(running, 0, fn(total, _map) {
    let answer =
      load_wait_lock.expect(
        process.receive(answers, within: ask_wait_ms),
        what: "a running map answered the Look",
      )
    case answer() {
      look.Answered(spawns:, ..) -> total + list.length(spawns)
      look.NotAnswering | look.EndedBeforeAnswer ->
        panic as "a map's answer to a Look makes an answered outcome"
    }
  })
}

/// Stops the run unless the look file held what the hold's players and maps hold, and prints the
/// population of each count. Only the reads first made from the hold's start to its end count: a
/// read after the end could show the players leaving.
fn judge_look(
  label label: String,
  context context: Context,
  observation observation: Observation,
  period_ms period_ms: Int,
  looks looks: List(Seen(Look)),
  reports reports: List(Seen(Report)),
  asked_spawns asked_spawns: Int,
  finished finished: Int,
) -> Nil {
  let in_hold = fn(seen: List(Seen(record))) {
    list.filter(seen, fn(entry) {
      entry.at_ms >= observation.arrived_ms
      && entry.at_ms <= observation.held_ms
    })
  }
  let hold_looks = in_hold(looks)
  let last =
    load_wait_lock.expect(
      list.last(hold_looks),
      what: label <> ": the look file held no look during the hold",
    )
  let totals = last.record.totals
  assert totals.players == finished
    as {
      label
      <> ": the last look of the hold holds "
      <> int.to_string(totals.players)
      <> " players, not the "
      <> int.to_string(finished)
      <> " that finished"
    }
  assert totals.spawns > 0
    as { label <> ": the last look of the hold holds no spawn" }
  assert totals.spawns == asked_spawns
    as {
      label
      <> ": the last look of the hold holds "
      <> int.to_string(totals.spawns)
      <> " spawns, the running maps' own answer "
      <> int.to_string(asked_spawns)
    }
  assert list.all(hold_looks, fn(entry) {
    entry.record.totals.not_answering == 0 && entry.record.totals.ended == 0
  })
    as {
      label <> ": a look of the hold lists a map that did not answer or ended"
    }
  let longest_took_ms =
    list.fold(hold_looks, 0, fn(most, entry) {
      int.max(most, entry.record.took_ms)
    })
  let distinct =
    list.map(hold_looks, fn(entry) { entry.record.seq })
    |> list.unique
    |> list.length
  let at_least = context.hold_ms / { period_ms + longest_took_ms } - 1
  assert distinct >= at_least
    as {
      label
      <> ": the hold holds "
      <> int.to_string(distinct)
      <> " distinct looks, fewer than "
      <> int.to_string(at_least)
    }
  let hold_reports = in_hold(reports)
  let units =
    load_wait_lock.expect(
      active_in(hold_reports, tree.Units),
      what: label <> ": the last report of the hold gives no units.active",
    )
  let creatures = active_in(hold_reports, tree.Creatures)
  assert units == totals.players
    as {
      label
      <> ": the look holds "
      <> int.to_string(totals.players)
      <> " players and the report's units.active is "
      <> int.to_string(units)
    }
  let known = fn(count: Result(Int, Nil)) {
    result.map(count, int.to_string) |> result.unwrap("unknown")
  }
  io.println(
    label
    <> " look: players "
    <> int.to_string(totals.players)
    <> " (every player in the running maps, walkers included) and units.active "
    <> int.to_string(units)
    <> " (the unit supervisor's children, one for each real-protocol player); spawns "
    <> int.to_string(totals.spawns)
    <> " (the running maps' spawns that are not dormant; their own answer "
    <> int.to_string(asked_spawns)
    <> ") and creatures.active "
    <> known(creatures)
    <> " (the creature supervisor's children); look.rec "
    <> int.to_string(last.bytes)
    <> " bytes; "
    <> int.to_string(distinct)
    <> " distinct looks in the hold (at least "
    <> int.to_string(at_least)
    <> "), longest took "
    <> int.to_string(longest_took_ms)
    <> " ms",
  )
}

/// The count of active children of the supervisor under `key` in the last of the reports, or an
/// error when there is no report or the supervisor gave no count.
fn active_in(reports: List(Seen(Report)), key: tree.Key) -> Result(Int, Nil) {
  use last <- result.try(list.last(reports))
  use entries <- result.try(option.to_result(last.record.tree, Nil))
  use entry <- result.try(dict.get(entries, key))
  use counted <- result.map(option.to_result(entry, Nil))
  counted.active
}

/// A run's line: its CPU time, its players, its CPU time for each, its pings, and the two
/// busy shares of its hold (the report's only in a run with the sampler).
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
  seen: List(Seen(Report)),
  from_ms from_ms: Int,
  to_ms to_ms: Int,
) -> List(Float) {
  list.filter_map(seen, fn(entry) {
    case entry.at_ms >= from_ms && entry.at_ms <= to_ms {
      True -> option.to_result(entry.record.busy_share, Nil)
      False -> Error(Nil)
    }
  })
}

/// The report file: a text that is not one whole report is none, and a report is the same as
/// another when its generation and sequence number are.
fn report_reader(file: String) -> Reader(Report) {
  Reader(
    file:,
    decode: fn(text) { option.to_result(report.latest(text), Nil) },
    same: fn(last, current) {
      last.generation == current.generation && last.seq == current.seq
    },
  )
}

/// The look file: a text that is not one whole look is none, and a look is the same as another
/// when its generation and sequence number are.
fn look_reader(file: String) -> Reader(Look) {
  Reader(file:, decode: look.decode, same: fn(last, current) {
    last.generation == current.generation && last.seq == current.seq
  })
}

/// The reader of a file: it reads every `read_every_ms` and keeps each record that differs from
/// the one before, until it is told to stop, and then sends what it kept. The subject it is
/// stopped through is made in its own process, which alone may receive on it.
fn start_poller(
  reader: Reader(record),
) -> #(Subject(Nil), Subject(List(Seen(record)))) {
  let told = process.new_subject()
  let announced = process.new_subject()
  let _poller =
    process.spawn_unlinked(fn() {
      let stop = process.new_subject()
      process.send(announced, stop)
      poll(reader:, stop:, told:, seen: [])
    })
  let stop =
    load_wait_lock.expect(
      process.receive(announced, within: 5000),
      what: "the reader of " <> reader.file <> " began",
    )
  #(stop, told)
}

fn poll(
  reader reader: Reader(record),
  stop stop: Subject(Nil),
  told told: Subject(List(Seen(record))),
  seen seen: List(Seen(record)),
) -> Nil {
  case process.receive(stop, within: read_every_ms) {
    Ok(Nil) -> process.send(told, list.reverse(seen))
    Error(Nil) -> {
      let now = runtime.now().monotonic_ms
      poll(reader:, stop:, told:, seen: newest(reader:, now:, seen:))
    }
  }
}

/// The record in the file, added to `seen` with the time `now` when it is one that `seen` lacks.
/// A file that is not there yet, or holds no whole record (the report's writer truncates it
/// before it writes), adds nothing; any other failure to read stops the tool.
fn newest(
  reader reader: Reader(record),
  now now: Int,
  seen seen: List(Seen(record)),
) -> List(Seen(record)) {
  case simplifile.read(reader.file) {
    Error(simplifile.Enoent) -> seen
    Error(error) ->
      panic as {
        "the file " <> reader.file <> " was read: " <> string.inspect(error)
      }
    Ok(text) ->
      case reader.decode(text) {
        Error(Nil) -> seen
        Ok(current) -> {
          let known = case seen {
            [last, ..] -> reader.same(last.record, current)
            [] -> False
          }
          case known {
            True -> seen
            False -> [
              Seen(
                at_ms: now,
                bytes: bit_array.byte_size(bit_array.from_string(text)),
                record: current,
              ),
              ..seen
            ]
          }
        }
      }
  }
}

fn finish_poller(
  poller: #(Subject(Nil), Subject(List(Seen(record)))),
) -> List(Seen(record)) {
  process.send(poller.0, Nil)
  load_wait_lock.expect(
    process.receive(poller.1, within: 5000),
    what: "the reader of a file ended",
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
    Health | Look ->
      mode_name(mode)
      <> ": median pair delta "
      <> basis_points(median)
      <> case median <= 100 {
        True -> " is within +1 % (pass if the A/A and planted runs resolve it)"
        False -> " is above +1 %"
      }
    ControlAgainstControl | SamplerAgainstSampler ->
      mode_name(mode)
      <> ": median absolute pair delta "
      <> basis_points(median_absolute)
      <> case median_absolute <= 100 {
        True -> " is within 1 %"
        False ->
          " is above 1 %: unresolved at " <> basis_points(median_absolute)
      }
    Plant | PlantOnSampler ->
      mode_name(mode)
      <> " +3 % seen as median "
      <> basis_points(median)
      <> case median >= 200 {
        True -> " (at least +2 %)"
        False -> " (under +2 %): unresolved"
      }
  })
}

/// The mode's name in the verdict line.
fn mode_name(mode: Mode) -> String {
  case mode {
    Health -> "health"
    ControlAgainstControl -> "A/A"
    Plant -> "planted"
    Look -> "look"
    SamplerAgainstSampler -> "look A/A"
    PlantOnSampler -> "look planted"
  }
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
