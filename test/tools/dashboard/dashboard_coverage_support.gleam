//// What the tests of the coverage runner share: the keys and the held states
//// they expect, a script that stands in for `coverage.sh` and that a test holds
//// and releases, a runner and its worker factory started as the dashboard
//// starts them (one rest-for-one subtree, the runner first) with a timer the
//// test fires and a clock it sets, the pages that join, and the planting of the
//// real `coverage.sh` in a git checkout of its own with a `gleam` that stands in
//// for the tool.
////
//// ```text
//// test ──hold / plant / release──► stand-in script (a file in its folder)
////   │                                   ▲ runs `stand-in.sh key|run`
////   ├──fire──► timer ──Tick──► runner ──start──► factory ──► worker ─┘
////   └── page ◄────────── Held ──────────┘
//// ```
////
//// The stand-in appends the call it was given (`key` or `run`) to its call log
//// when it starts, waits while the call's hold file exists, then prints what
//// the test planted for the call and ends with the status it planted. It
//// ends its wait when its folder is removed, so no script outlives its test.
//// No test here runs the real coverage tool.

import envoy
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import gleam/string
import root/ask_support
import scripts/workflow/play_service/play_service_support.{type Scene} as scene_support
import simplifile
import support/event_wait
import support/login_clock
import support/planted_table
import support/supervisor_children
import tools/dashboard
import tools/dashboard/coverage_reading.{
  type Held, type Kept, type Key, Held, Key,
}
import tools/dashboard/coverage_runner
import tools/dashboard/dashboard_page_support
import tools/dashboard/dashboard_timer_support
import tools/dashboard_support
import tools/open_wait

// ---------------------------------------------------------------------------
// Keys and held states

/// A key whose checkout has no tracked change.
pub fn key_a() -> Key {
  Key(commit: string.repeat("a", 40), changes: None)
}

/// A key whose checkout has changes: a different commit and a hash.
pub fn key_b() -> Key {
  Key(commit: string.repeat("b", 40), changes: Some(string.repeat("c", 40)))
}

/// What a page is handed before anything is read or run.
pub fn nothing_held() -> Held {
  Held(running: None, kept: None, note: None)
}

/// What a page is handed when nothing runs and this run is kept.
pub fn only_kept(kept kept: Kept) -> Held {
  Held(running: None, kept: Some(kept), note: None)
}

/// What a page is handed while the tool runs for this key and nothing is kept.
pub fn running_for(key key: Key) -> Held {
  Held(running: Some(key), kept: None, note: None)
}

/// The line `coverage.sh key` prints for a key.
pub fn key_line(key key: Key) -> String {
  "commit="
  <> key.commit
  <> " changes="
  <> option.unwrap(key.changes, "none")
  <> "\n"
}

// ---------------------------------------------------------------------------
// The stand-in script

/// A call the stand-in answers: the key of the checkout, or a run of the tool.
pub type Call {
  KeyCall
  RunCall
}

fn word(call call: Call) -> String {
  case call {
    KeyCall -> "key"
    RunCall -> "run"
  }
}

/// The stand-in's folder, which holds its control files, and its path.
pub type StandIn {
  StandIn(folder: String, script: String)
}

/// The text of the stand-in script that works in `folder`.
fn stand_in_text(folder folder: String) -> String {
  string.replace(
    "#!/bin/bash
dir='FOLDER'
kind=\"$1\"
echo \"$kind\" >> \"$dir/calls\"
while [ -e \"$dir/hold-$kind\" ] && [ -d \"$dir\" ]; do sleep 0.02; done
cat \"$dir/out-$kind\"
exit \"$(cat \"$dir/status-$kind\")\"
",
    "FOLDER",
    folder,
  )
}

/// A stand-in in a folder of its own, removed afterwards. It answers a key
/// call with `key_a`'s line and a run call with "run text", both with status 0,
/// and holds nothing.
pub fn with_stand_in(body body: fn(StandIn) -> a) -> a {
  use folder <- planted_table.with_folder(result.unwrap(
    envoy.get("TMPDIR"),
    "/tmp",
  ))
  let stand_in = StandIn(folder:, script: folder <> "/stand-in.sh")
  put_back(stand_in:)
  plant(stand_in:, call: KeyCall, output: key_line(key: key_a()), status: 0)
  plant(stand_in:, call: RunCall, output: "run text", status: 0)
  body(stand_in)
}

/// Removes the script, so that a call of it finds no file.
pub fn withdraw(stand_in stand_in: StandIn) -> Nil {
  let assert Ok(Nil) = simplifile.delete_all([stand_in.script])
  Nil
}

/// Writes the script again.
pub fn put_back(stand_in stand_in: StandIn) -> Nil {
  scene_support.write_executable(
    stand_in.script,
    stand_in_text(folder: stand_in.folder),
  )
}

/// What the stand-in prints and the status it ends with, for the calls that
/// start after this.
pub fn plant(
  stand_in stand_in: StandIn,
  call call: Call,
  output output: String,
  status status: Int,
) -> Nil {
  let assert Ok(Nil) =
    simplifile.write(stand_in.folder <> "/out-" <> word(call:), output)
  let assert Ok(Nil) =
    simplifile.write(
      stand_in.folder <> "/status-" <> word(call:),
      int.to_string(status),
    )
  Nil
}

/// The stand-in waits at its start for each call of this kind that begins
/// after this, until `release`.
pub fn hold(stand_in stand_in: StandIn, call call: Call) -> Nil {
  let assert Ok(Nil) =
    simplifile.write(stand_in.folder <> "/hold-" <> word(call:), "")
  Nil
}

/// Lets the held calls of this kind go, and the ones that follow.
pub fn release(stand_in stand_in: StandIn, call call: Call) -> Nil {
  let assert Ok(Nil) =
    simplifile.delete_all([stand_in.folder <> "/hold-" <> word(call:)])
  Nil
}

/// The calls the stand-in has begun, in order: "key" or "run" each.
pub fn calls(stand_in stand_in: StandIn) -> List(String) {
  result.unwrap(simplifile.read(stand_in.folder <> "/calls"), "")
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
}

/// Waits until the stand-in has begun as many calls as `expected` lists, and
/// says that they are those. A call that is not one of them fails the test
/// at once, and the wait never goes on past a wrong call.
pub fn await_calls(
  stand_in stand_in: StandIn,
  expected expected: List(String),
) -> Nil {
  event_wait.until(
    "the stand-in to begin " <> string.join(expected, ", "),
    fn() { list.length(calls(stand_in:)) >= list.length(expected) },
  )
  assert calls(stand_in:) == expected as "the calls the stand-in began"
}

// ---------------------------------------------------------------------------
// The runner

/// A started runner: the names it and its workers are reached by, the timers
/// it armed (each as a message to the test) and the clock it reads.
pub type Rig {
  Rig(
    runner: Name(coverage_runner.Message),
    workers: Name(factory_supervisor.Message(coverage_runner.Job, Nil)),
    timers: Subject(dashboard_timer_support.Event),
    clock: login_clock.Clock,
  )
}

/// A runner of `script` and its worker factory, in one rest-for-one subtree as
/// the dashboard starts them, with a driven timer and a clock at 0. The text of
/// a run is cut at `cap_bytes`.
pub fn started(script script: String, cap_bytes cap_bytes: Int) -> Rig {
  let #(rig, runner) = prepared(script:, cap_bytes:)
  let _tree =
    in_a_tree(fn(tree) {
      tree
      |> static_supervisor.add(runner)
      |> static_supervisor.add(coverage_runner.worker_factory(name: rig.workers))
    })
  rig
}

/// A runner of `script` with no factory: the test starts the factory apart,
/// with `factory_apart`, when it needs one.
pub fn started_without_factory(
  script script: String,
  cap_bytes cap_bytes: Int,
) -> Rig {
  let #(rig, runner) = prepared(script:, cap_bytes:)
  let _tree = in_a_tree(fn(tree) { static_supervisor.add(tree, runner) })
  rig
}

fn prepared(
  script script: String,
  cap_bytes cap_bytes: Int,
) -> #(Rig, ChildSpecification(Subject(coverage_runner.Message))) {
  let runner = process.new_name("coverage_runner_test")
  let workers = process.new_name("coverage_workers_test")
  let timers = process.new_subject()
  let clock = login_clock.new()
  let settings =
    coverage_runner.Settings(
      script:,
      environment: [],
      key_deadline_ms: ask_support.beyond_the_test_ms,
      run_deadline_ms: ask_support.beyond_the_test_ms,
      interval_ms: 60_000,
      text_max_bytes: cap_bytes,
      now_ms: fn() { login_clock.read(clock) },
      arm: dashboard_timer_support.arm(events: timers),
      workers:,
    )
  #(
    Rig(runner:, workers:, timers:, clock:),
    coverage_runner.supervised(settings:, name: runner),
  )
}

/// Starts a rest-for-one supervisor, as the dashboard's subtrees are, of the
/// children `add` adds, unlinked from the test and ended with it. Gives its pid.
fn in_a_tree(
  add add: fn(static_supervisor.Builder) -> static_supervisor.Builder,
) -> Pid {
  let assert Ok(started) =
    static_supervisor.new(static_supervisor.RestForOne)
    |> static_supervisor.restart_tolerance(intensity: 3, period: 5)
    |> add
    |> static_supervisor.start
    as "the coverage runner's tree started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  started.pid
}

/// The factory of the rig's workers in a supervisor of its own, so that ending
/// that supervisor ends the factory for good, as a factory that is not running.
/// Gives the supervisor's pid.
pub fn factory_apart(rig rig: Rig) -> Pid {
  in_a_tree(fn(tree) {
    static_supervisor.add(
      tree,
      coverage_runner.worker_factory(name: rig.workers),
    )
  })
}

/// The pids of the workers the factory runs now, the oldest first.
pub fn workers_running(
  workers workers: Name(factory_supervisor.Message(coverage_runner.Job, Nil)),
) -> List(Pid) {
  case process.named(workers) {
    Ok(factory) -> supervisor_children.in_start_order(factory)
    Error(Nil) -> []
  }
}

/// Waits until the factory runs this many workers, and gives them.
pub fn await_workers(
  workers workers: Name(factory_supervisor.Message(coverage_runner.Job, Nil)),
  count count: Int,
) -> List(Pid) {
  event_wait.until(
    "the factory to run " <> int.to_string(count) <> " worker(s)",
    fn() { list.length(workers_running(workers:)) == count },
  )
  workers_running(workers:)
}

/// The process that holds the name.
pub fn holder(name name: Name(message)) -> Pid {
  let assert Ok(pid) = process.named(name) as "a process holds the name"
  pid
}

/// Ends the process that holds the name, as a crash does, and gives its pid.
pub fn kill_holder(name name: Name(message)) -> Pid {
  let pid = holder(name:)
  process.kill(pid)
  pid
}

// ---------------------------------------------------------------------------
// The timer and the clock

/// The next timer the runner armed: the milliseconds it waits and a call that
/// fires it, which sends the runner the tick the timer would send. A timer
/// that was cancelled instead fails the test.
pub fn await_armed(rig rig: Rig) -> #(Int, fn() -> Nil) {
  case open_wait.received(from: rig.timers, what: "the runner's next timer") {
    dashboard_timer_support.Armed(after_ms:, fire:, timer: _) -> #(
      after_ms,
      fire,
    )
    dashboard_timer_support.Cancelled(timer: _) ->
      panic as "the runner cancelled a timer where it was to arm one"
  }
}

// ---------------------------------------------------------------------------
// The pages

/// A page that is the test itself: the runner sends what it holds to a subject
/// the test owns, so what the runner sent before its answer to a later call is
/// already in the test's mailbox.
pub fn page_joined(
  runner runner: Name(coverage_runner.Message),
) -> Subject(Held) {
  let seen = process.new_subject()
  let assert Ok(Nil) = coverage_runner.subscribe(runner:, subscriber: seen)
    as "the page joined the runner"
  seen
}

/// A page that is a process of its own, which the test ends as a closed tab
/// ends a page; what it is handed arrives at `seen`, one hop later. Gives the
/// page's pid.
pub fn another_page_joined(
  runner runner: Name(coverage_runner.Message),
  seen seen: Subject(Held),
) -> Pid {
  let #(page, subject) = dashboard_page_support.a_page(seen)
  let assert Ok(Nil) = coverage_runner.subscribe(runner:, subscriber: subject)
    as "the page joined the runner"
  page
}

/// The next thing the page is handed.
pub fn handed(seen seen: Subject(Held), what what: String) -> Held {
  open_wait.received(from: seen, what:)
}

// ---------------------------------------------------------------------------
// The real script

/// The planted checkout the real `coverage.sh` runs in: the script that starts
/// it as the runner starts a script, and the commit the checkout stands on.
pub type Checkout {
  Checkout(script: String, commit: String)
}

const script_folder = "scripts/workflow/play_service"

/// Plants a git checkout with copies of `coverage.sh` and `lib.sh` at their own
/// places, the scene's `env.sh`, a `gleam` that stands first on the script's
/// path and is the text `tool`, and a wrapper that runs the script as
/// `play_service_support.run_script_with` does and hands on its arguments.
pub fn real_checkout(scene scene: Scene, tool tool: String) -> Checkout {
  let checkout = scene.folder <> "/checkout"
  list.each(["coverage.sh", "lib.sh"], fn(name) {
    let assert Ok(text) = simplifile.read(script_folder <> "/" <> name)
      as { "the repository holds " <> name }
    scene_support.write_executable(
      checkout <> "/" <> script_folder <> "/" <> name,
      text,
    )
  })
  let assert Ok(Nil) = simplifile.write(checkout <> "/tracked.txt", "one\n")
  let committed =
    scene_support.run_shell(
      scene:,
      commands: "cd '"
        <> checkout
        <> "' && git init -q && git add -A && git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m planted",
      extra: [],
    )
  assert committed.status == 0 as committed.output
  let head =
    scene_support.run_shell(
      scene:,
      commands: "git -C '" <> checkout <> "' rev-parse HEAD",
      extra: [],
    )
  assert head.status == 0 as head.output
  scene_support.write_executable(scene.fakes <> "/gleam", tool)
  scene_support.plant_environment(scene)
  let wrapper = scene.folder <> "/coverage-wrapper.sh"
  scene_support.write_executable(
    wrapper,
    string.drop_end(
      scene_support.wrapper(
        scene:,
        script: checkout <> "/" <> script_folder <> "/coverage.sh",
      ),
      up_to: 1,
    )
      <> " \"$@\"\n",
  )
  Checkout(script: wrapper, commit: string.trim(head.output))
}

// ---------------------------------------------------------------------------
// The dashboard

/// The dashboard started with `script` as its coverage script.
pub fn dashboard_started(
  home home: String,
  script script: String,
) -> dashboard.Running {
  let assert Ok(running) =
    dashboard.start(
      dashboard.Settings(
        ..dashboard_support.settings(home),
        coverage_script: script,
      ),
    )
    as "the dashboard started"
  running
}
