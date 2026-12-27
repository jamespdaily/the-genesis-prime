//// Runs a test body in a process the test owns, so what a test started stops
//// with it. A test's deadline only warns; the runner's limit ends a test. Every test body runs inside `run`.

import envoy
import gleam/bool
import gleam/dynamic.{type Dynamic}
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import support/fixed_seed
import support/owned_key
import tools/open_wait
import tools/test_progress
import tools/test_shard
import unitest

pub type Outcome(a) {
  Returned(a)
  Skipped
  /// The body's process ended without returning; `reason` is its exit reason
  /// written out, so a failed assertion or error names itself.
  Crashed(reason: String)
}

/// What the waiting caller hears: the body's end, a one-time build the body
/// opened or closed (`database_support.once`), or a wait the body began or
/// ended (`open_wait.named`).
type Event(a) {
  Finished(Outcome(a))
  Down(reason: String)
  BuildOpened(key: String)
  BuildClosed
  WaitOpened(what: String)
  WaitClosed
}

/// How long a one-time build may stay open, the body's own build or its wait
/// for another test's build of the same key, before the test prints a warning:
/// half the runner's limit (`runner_limit_ms`), so the warning is printed
/// while the test still runs and a test the runner ends has named its build.
const build_limit_ms = 30_000

/// How long the erasing of the terms a test stored may take before the test prints a
/// warning. It comes after the body, where no deadline counts it, but the runner's limit does.
const erase_limit_ms = 5000

/// The runner's limit on one test, in milliseconds (`genesis_prime_test` gives it to
/// unitest). No test's deadline is over it (`real_time_rule`).
pub const runner_limit_ms = 60_000

/// Runs a test body in its own process, with a deadline that warns. When the
/// body returns or crashes, that process is killed, so every process linked to
/// it stops too. A body that skips through `unitest.guard` is skipped in the
/// caller, so the runner reports a skip.
///
/// The deadline counts the body's own work. While the body is inside
/// `database_support.once`, building a value or waiting for another test's
/// build of it, the deadline waits, and goes on with the time it had left when
/// the value is there: a one-time build serves the whole run, so whichever test
/// asks first would otherwise pay for all of it. A call from a process the body
/// started is not the body's, so its time counts. A build open past
/// `build_limit_ms` prints one `check WARNING` line naming the keys, and the
/// test goes on.
///
/// A wait of the body (a read of the server's frames, a poll of a state) has no
/// limit of its own: it ends with the event it waits for. When the body passes
/// its deadline, one `check WARNING` line names the waits still open, the
/// innermost first, and the test goes on with no deadline: a machine that runs the
/// same work slower must not fail a test on its deadline, and a body that never
/// ends is ended by the runner at its limit (`runner_limit_ms`, or the limit of
/// its part in `check`), which names the test and whose log holds the warning.
///
/// A body that returns after more than half its deadline prints one
/// `check WARNING` line with the test's name, the milliseconds of its own work
/// and its deadline, which `./check`'s summary repeats.
///
/// A body that returns with persistent terms still stored under the keys it made
/// (`owned_key`) fails, and the terms are erased so the tests after it do not
/// pay for them. A body that crashes fails for that, and its terms are erased
/// too.
///
/// The body is the test body that `fixed_seed` names its connections' seeds for: a
/// body that crashes fails with the seed of each connection its listeners accepted,
/// the salt and the command that repeats the run, below the reason.
///
/// While `GENESIS_TEST_PROGRESS_FILE` names a file, the test is listed in it from
/// before its body starts until its process is gone (`test_progress`), which
/// `./check` reads when it stops a hung run, to name the tests still running.
///
/// While `GENESIS_TEST_TIME_FILE` names a file, the test's own time is written to it when its body
/// has ended: the time the deadline counts, so a shared build is left out. `./check` judges how
/// long a test takes by it.
///
/// The runner ends a test that passes its limit (`runner_limit_ms`) by killing the
/// process the test function runs in, which the body's process does not follow. A
/// reaper watches the caller: when the caller ends before the run has, it kills the
/// body's process and erases its terms, so the tests after it do not pay for them.
pub fn run(timeout_ms: Int, body: fn() -> a) -> a {
  run_from(get: envoy.get, timeout_ms:, body:)
}

/// `run` with the environment's variables (the shard, the progress file and the time file) read
/// through `get`.
pub fn run_from(
  get get: fn(String) -> Result(String, Nil),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  run_placed(
    get:,
    shard: get("GENESIS_TEST_SHARD")
      |> result.map(test_shard.parse)
      |> result.unwrap(None),
    timeout_ms:,
    body:,
  )
}

/// `run` for the shard given (`GENESIS_TEST_SHARD`, K of N), or none: a test of
/// another shard is skipped before its body starts, as unitest's skip, which the
/// runner reports. The test's module is the one its body was written in.
pub fn run_in_shard(
  shard shard: Option(#(Int, Int)),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  run_placed(get: envoy.get, shard:, timeout_ms:, body:)
}

/// The run of a test of the shard given, with the files `get` names.
fn run_placed(
  get get: fn(String) -> Result(String, Nil),
  shard shard: Option(#(Int, Int)),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  use <- unitest.guard(case shard {
    Some(#(number, count)) ->
      test_shard.owns(module: written_in(body).0, shard: number, count:)
    None -> True
  })
  run_salted(
    salt: fixed_seed.salt(),
    warn: io.println_error,
    progress_file: option.from_result(get("GENESIS_TEST_PROGRESS_FILE")),
    time_file: option.from_result(get("GENESIS_TEST_TIME_FILE")),
    timeout_ms:,
    body:,
  )
}

/// Where a body was written: its module, as the path below `test/` without `.gleam`, and its
/// function.
fn written_in(body: fn() -> a) -> #(String, String) {
  let assert [module, function] = string.split(body_name(body), ":")
  #(string.replace(module, "@", "/"), function)
}

/// `run` with the file that lists the running tests given, or none.
pub fn run_listed_in(
  progress_file progress_file: Option(String),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  run_warning_to(warn: io.println_error, progress_file:, timeout_ms:, body:)
}

/// `run_listed_in` with the place the warnings go given: every `check WARNING`
/// line of the run (a deadline passed, a build open too long, a wait that can
/// no longer end) is handed to `warn` in the process that called, instead of
/// being written to standard error.
pub fn run_warning_to(
  warn warn: fn(String) -> Nil,
  progress_file progress_file: Option(String),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  run_salted(
    salt: fixed_seed.salt(),
    warn:,
    progress_file:,
    time_file: None,
    timeout_ms:,
    body:,
  )
}

/// `run` with the salt of the connections' seeds given in place of the one the
/// environment holds (`fixed_seed`), for a test of what a failed body prints under
/// a salt, or of seeds that must not change with the run's salt.
pub fn run_under_salt(
  salt salt: String,
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  run_salted(
    salt:,
    warn: io.println_error,
    progress_file: None,
    time_file: None,
    timeout_ms:,
    body:,
  )
}

/// The one runner: every other `run` fills in what it is not given. The body's
/// connections' seeds are told to a log of this call, which a crash prints and the
/// end of the body drops, so a seed issued after the body ended is told to nothing.
fn run_salted(
  salt salt: String,
  warn warn: fn(String) -> Nil,
  progress_file progress_file: Option(String),
  time_file time_file: Option(String),
  timeout_ms timeout_ms: Int,
  body body: fn() -> a,
) -> a {
  let #(reaper, listed, worker_told) =
    start_reaper(
      caller: process.self(),
      progress_file:,
      test_name: body_name(body),
    )
  let reply = process.new_subject()
  let seed_log = fixed_seed.new_log()
  let worker =
    process.spawn_unlinked(fn() {
      fixed_seed.enter(name: body_name(body), salt:, log: seed_log)
      open_wait.reporting(
        slot: open_wait.Build,
        opened: fn(key) { process.send(reply, BuildOpened(key)) },
        closed: fn() { process.send(reply, BuildClosed) },
      )
      open_wait.reporting(
        slot: open_wait.Wait,
        opened: fn(what) { process.send(reply, WaitOpened(what)) },
        closed: fn() { process.send(reply, WaitClosed) },
      )
      process.send(
        reply,
        Finished(case run_unless_skipped(body) {
          Ok(value) -> Returned(value)
          Error(Nil) -> Skipped
        }),
      )
      process.sleep_forever()
    })
  process.send(worker_told, worker)
  let monitor = process.monitor(worker)
  let started = monotonic_milliseconds()
  let #(outcome, own_left) =
    wait(
      reply:,
      monitor:,
      warn:,
      test_name: body_name(body),
      timeout_ms:,
      own_left: timeout_ms,
      open: [],
      waiting: [],
      build_began: started,
      since: started,
      deadline_warned: False,
      build_warned: False,
    )
  let used = timeout_ms - own_left
  case time_file {
    Some(file) -> {
      let #(module, function) = written_in(body)
      test_progress.took(into: file, module:, function:, milliseconds: used)
    }
    None -> Nil
  }
  process.kill(reaper)
  // The body is ended first, so it puts nothing more, and then its terms are
  // counted and erased, whatever ended it: its return or a crash.
  process.kill(worker)
  wait_until_dead(worker)
  // wait_until_dead's own monitor can end before this one's DOWN arrives: Erlang
  // does not order two monitors' DOWN signals. A flushed demonitor drops it and
  // guarantees none comes later, so a run leaves its owner's mailbox as it was.
  process.demonitor_process(monitor)
  let left_behind = owned_key.left_behind(worker)
  let erase_began = monotonic_milliseconds()
  owned_key.erase_left(worker)
  erase_warning(
    test_name: body_name(body),
    took_ms: monotonic_milliseconds() - erase_began,
  )
  |> option.map(warn)
  let seeds = case outcome {
    Crashed(..) ->
      fixed_seed.report(log: seed_log, name: body_name(body), salt:)
    Returned(_) | Skipped -> ""
  }
  fixed_seed.drop_log(seed_log)
  case listed {
    Some(#(file, id)) -> test_progress.ended(file, id)
    None -> Nil
  }
  case outcome {
    Returned(value) ->
      case left_behind {
        0 -> {
          warn_when_near_deadline(body:, used:, timeout_ms:)
          value
        }
        count ->
          panic as {
            "the test left "
            <> int.to_string(count)
            <> " persistent terms behind under the keys it made, which stay in the literal area for the rest of the run: erase them"
          }
      }
    Skipped ->
      unitest.guard(False, fn() { panic as "a skipped body does not run" })
    Crashed(reason:) ->
      panic as {
        "the test body crashed: "
        <> reason
        <> case seeds {
          "" -> ""
          _ -> "\n" <> seeds
        }
      }
  }
}

/// A process that, when the caller ends before `process.kill` stops it, ends the body's
/// process, erases its terms and writes the test's end line when it is `listed`: the
/// caller of a test the runner killed (its limit passed) cannot do any of it. The
/// reaper watches the caller before it writes the start line, so a caller killed at
/// any point after that line still gets its end line, and it is told the body's
/// process once that exists. Returns the reaper, the file and id of the test's lines
/// when it is listed, and where to send the body's process.
fn start_reaper(
  caller caller: process.Pid,
  progress_file progress_file: Option(String),
  test_name test_name: String,
) -> #(process.Pid, Option(#(String, String)), process.Subject(process.Pid)) {
  let told = process.new_subject()
  let reaper =
    process.spawn_unlinked(fn() {
      let worker_told = process.new_subject()
      let selector =
        process.new_selector()
        |> process.select_specific_monitor(process.monitor(caller), fn(_down) {
          CallerEnded
        })
        |> process.select_map(worker_told, WorkerIs)
      let listed = case progress_file {
        Some(file) -> Some(#(file, test_progress.started(file, test_name)))
        None -> None
      }
      process.send(told, #(listed, worker_told))
      reap(selector:, listed:, worker: None)
    })
  let #(listed, worker_told) = process.receive_forever(told)
  #(reaper, listed, worker_told)
}

type Reaping {
  CallerEnded
  WorkerIs(process.Pid)
}

/// The reaper's wait: the body's process is told first (the caller sends it before
/// it can end), then the caller's end brings the body's end and the end line.
fn reap(
  selector selector: process.Selector(Reaping),
  listed listed: Option(#(String, String)),
  worker worker: Option(process.Pid),
) -> Nil {
  case process.selector_receive_forever(selector) {
    WorkerIs(pid) -> reap(selector:, listed:, worker: Some(pid))
    CallerEnded -> {
      case worker {
        Some(pid) -> {
          process.kill(pid)
          wait_until_dead(pid)
          owned_key.erase_left(pid)
        }
        None -> Nil
      }
      case listed {
        Some(#(file, id)) -> test_progress.ended(file, id)
        None -> Nil
      }
    }
  }
}

/// The warning for a body that passed its deadline: the waits it is inside,
/// the innermost first (`waiting`).
pub fn deadline_warning(
  test_name test_name: String,
  timeout_ms timeout_ms: Int,
  waiting waiting: List(String),
) -> String {
  "check WARNING: test "
  <> test_name
  <> " passed its "
  <> int.to_string(timeout_ms)
  <> " ms deadline "
  <> case waiting {
    [] -> "with no wait open"
    _ -> "while waiting for: " <> string.join(waiting, " > ")
  }
}

/// The warning for a one-time build open past `build_limit_ms`: the keys of the
/// builds the body is inside (`open`, the innermost first), the outermost first.
pub fn build_warning(
  test_name test_name: String,
  open open: List(String),
) -> String {
  "check WARNING: test "
  <> test_name
  <> " has a one-time build open past "
  <> int.to_string(build_limit_ms)
  <> " ms: "
  <> string.join(list.reverse(open), " > ")
}

/// The warning for a test whose stored terms took this long to erase after its body had
/// ended, when that is longer than `erase_limit_ms`.
pub fn erase_warning(
  test_name test_name: String,
  took_ms took_ms: Int,
) -> Option(String) {
  use <- bool.guard(when: took_ms <= erase_limit_ms, return: None)
  Some(
    "check WARNING: test "
    <> test_name
    <> " took "
    <> int.to_string(took_ms)
    <> " ms to erase the terms it stored, after its body had ended: store fewer, or share a key between its worlds",
  )
}

/// Waits for the body's end and returns it with the deadline left, which is
/// negative once the deadline has passed. `own_left` is the deadline not yet
/// used, `open` the keys of the builds the body is inside (the innermost first),
/// `build_began` when the outermost of them opened and `since` when the last
/// event came. The time with a build open is not taken from `own_left`.
/// `waiting` holds the names of the waits the body is inside, the innermost
/// first; they do not stop the deadline. Once the deadline, or the build limit
/// of the builds open, has passed and been warned of (`deadline_warned`,
/// `build_warned`), the wait has no limit.
fn wait(
  reply reply: process.Subject(Event(a)),
  monitor monitor: process.Monitor,
  warn warn: fn(String) -> Nil,
  test_name test_name: String,
  timeout_ms timeout_ms: Int,
  own_left own_left: Int,
  open open: List(String),
  waiting waiting: List(String),
  build_began build_began: Int,
  since since: Int,
  deadline_warned deadline_warned: Bool,
  build_warned build_warned: Bool,
) -> #(Outcome(a), Int) {
  let within = case open, deadline_warned, build_warned {
    [], False, _ -> Some(int.max(own_left, 0))
    [], True, _ -> None
    _, _, False -> Some(int.max(build_limit_ms - { since - build_began }, 0))
    _, _, True -> None
  }
  let selector =
    process.new_selector()
    |> process.select(reply)
    |> process.select_specific_monitor(monitor, fn(down) {
      Down(reason: exit_reason_text(down.reason))
    })
  let received = case within {
    Some(milliseconds) ->
      process.selector_receive(selector, within: milliseconds)
    None -> Ok(process.selector_receive_forever(selector))
  }
  let now = monotonic_milliseconds()
  let own_left = case open {
    [] -> own_left - { now - since }
    _ -> own_left
  }
  case received {
    Error(Nil) ->
      case open {
        [] -> {
          warn(deadline_warning(test_name:, timeout_ms:, waiting:))
          wait(
            reply:,
            monitor:,
            warn:,
            test_name:,
            timeout_ms:,
            own_left:,
            open:,
            waiting:,
            build_began:,
            since: now,
            deadline_warned: True,
            build_warned:,
          )
        }
        _ -> {
          warn(build_warning(test_name:, open:))
          wait(
            reply:,
            monitor:,
            warn:,
            test_name:,
            timeout_ms:,
            own_left:,
            open:,
            waiting:,
            build_began:,
            since: now,
            deadline_warned:,
            build_warned: True,
          )
        }
      }
    Ok(Finished(outcome)) -> #(outcome, own_left)
    Ok(Down(reason:)) -> #(Crashed(reason:), own_left)
    Ok(BuildOpened(key)) ->
      wait(
        reply:,
        monitor:,
        warn:,
        test_name:,
        timeout_ms:,
        own_left:,
        open: [key, ..open],
        waiting:,
        build_began: case open {
          [] -> now
          _ -> build_began
        },
        since: now,
        deadline_warned:,
        build_warned:,
      )
    Ok(BuildClosed) -> {
      let open = list.drop(open, 1)
      wait(
        reply:,
        monitor:,
        warn:,
        test_name:,
        timeout_ms:,
        own_left:,
        open:,
        waiting:,
        build_began:,
        since: now,
        deadline_warned:,
        build_warned: build_warned && open != [],
      )
    }
    Ok(WaitOpened(what)) ->
      wait(
        reply:,
        monitor:,
        warn:,
        test_name:,
        timeout_ms:,
        own_left:,
        open:,
        waiting: [what, ..waiting],
        build_began:,
        since: now,
        deadline_warned:,
        build_warned:,
      )
    Ok(WaitClosed) ->
      wait(
        reply:,
        monitor:,
        warn:,
        test_name:,
        timeout_ms:,
        own_left:,
        open:,
        waiting: list.drop(waiting, 1),
        build_began:,
        since: now,
        deadline_warned:,
        build_warned:,
      )
  }
}

fn warn_when_near_deadline(
  body body: fn() -> a,
  used used: Int,
  timeout_ms timeout_ms: Int,
) -> Nil {
  use <- bool.guard(used * 2 <= timeout_ms, Nil)
  io.println_error(
    "check WARNING: test "
    <> body_name(body)
    <> " used "
    <> int.to_string(used)
    <> " ms of its "
    <> int.to_string(timeout_ms)
    <> " ms deadline",
  )
}

/// A process's exit reason as text: for a crashed body, its panic or failed
/// assertion with the expression's values, its module, function and line, and
/// the stack.
fn exit_reason_text(reason: process.ExitReason) -> String {
  case reason {
    process.Normal -> "it ended normally without returning"
    process.Killed -> "it was killed"
    process.Abnormal(reason:) -> written_term(reason)
  }
}

@external(erlang, "owned_test_ffi", "written_term")
fn written_term(term: Dynamic) -> String

/// Runs the body, returning Error when it throws unitest's skip
/// (`{gleam_unitest, skip}`, unitest_ffi:skip/0).
@external(erlang, "owned_test_ffi", "run_unless_skipped")
fn run_unless_skipped(body: fn() -> a) -> Result(a, Nil)

/// Returns when the process has ended, at once if it already has.
@external(erlang, "owned_key_ffi", "wait_until_dead")
fn wait_until_dead(pid: process.Pid) -> Nil

/// Milliseconds on the VM's monotonic clock, for the time a body used.
@external(erlang, "owned_test_ffi", "monotonic_milliseconds")
pub fn monotonic_milliseconds() -> Int

/// The module and function a body closure was written in, as `module:function`.
@external(erlang, "owned_test_ffi", "body_name")
fn body_name(body: fn() -> a) -> String
