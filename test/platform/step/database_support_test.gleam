//// `database_support.once`: callers of one key wait for the first caller's
//// load and are woken when it ends, whether it returns or crashes. The load a
//// waiter waits for is not on the waiter's deadline: a key's waiters returned
//// up to seconds after the load ended when they slept between tries.
//// `database_support.sweep`: a run drops the databases of runs that ended, beside the tests: the
//// build of the shared template never waits for it, and it says how many it dropped and how long
//// it took.

import gleam/erlang/process.{type Pid}
import gleam/int
import gleam/list
import gleam/string
import support/already_there
import support/database_support
import support/event_wait
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

/// Eight waiters that arrive while the first caller loads wait on the key's
/// lock, which wakes each when the load ends, and every caller returns the
/// first caller's value. The game rule: a shared load is paid by one test and
/// costs every other test no more than that load. A waiter that slept between
/// tries would not be among the processes waiting on the lock, so it would
/// never be seen waiting.
pub fn waiters_return_as_soon_as_the_first_load_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let key = "database_support_test waiters return at once"
  let waiters = 8
  let inside = process.new_subject()
  let returned = process.new_subject()
  let _first =
    process.spawn(fn() {
      process.send(
        returned,
        database_support.once(key, fn() {
          let finish = process.new_subject()
          process.send(inside, finish)
          let Nil =
            open_wait.received(
              from: finish,
              what: "the first caller to be told to end its load",
            )
          7
        }),
      )
    })
  let finish =
    open_wait.received(from: inside, what: "the first caller to start its load")
  list.repeat(Nil, waiters)
  |> list.map(fn(_) {
    process.spawn(fn() {
      process.send(
        returned,
        database_support.once(key, fn() { panic as "a waiter loaded" }),
      )
    })
  })
  |> list.each(wait_until_waiting(key, _))
  assert list.length(lock_waiters(key)) == waiters
    as "each waiter waits on the key's lock, which wakes it when the load ends"
  process.send(finish, Nil)
  let values =
    list.repeat(Nil, waiters + 1)
    |> list.map(fn(_) {
      open_wait.received(
        from: returned,
        what: "a caller to return the first caller's value",
      )
    })
  assert values == list.repeat(7, waiters + 1)
}

/// A holder that crashes inside its load frees the key: a waiter then runs its
/// own load and every later caller gets that value.
pub fn a_waiter_loads_for_itself_when_the_holder_crashes_test() -> Nil {
  use <- owned_test.run(10_000)
  let key = "database_support_test holder crashes"
  let inside = process.new_subject()
  let waiter_value = process.new_subject()
  let _holder =
    process.spawn_unlinked(fn() {
      database_support.once(key, fn() {
        let crash = process.new_subject()
        process.send(inside, crash)
        let Nil =
          open_wait.received(
            from: crash,
            what: "the holder to be told to crash",
          )
        panic as "the holder crashed inside its load"
      })
    })
  let crash =
    open_wait.received(from: inside, what: "the holder to start its load")
  let waiter =
    process.spawn(fn() {
      process.send(waiter_value, database_support.once(key, fn() { 42 }))
    })
  wait_until_waiting(key, waiter)
  process.send(crash, Nil)
  let assert 42 =
    open_wait.received(
      from: waiter_value,
      what: "the waiter to load for itself after the holder crashed",
    )
  assert database_support.once(key, fn() { panic as "loaded again" }) == 42
}

/// A build that crashed is built again by the next caller, and that caller says so: the log names
/// the key and what the first run crashed with. The world-data part's cold build of the client's
/// tables takes over 120 s, so a second build in one run is time the log must account for; a
/// caller after a build that worked, or the first caller of a key, logs nothing. Evidence: the
/// failing job's log, where a second load of the same build ran after the first test crashed and
/// nothing said it was a retry.
pub fn a_retried_once_build_says_so_test() -> Nil {
  use <- owned_test.run(10_000)
  let key = "database_support_test a retried build"
  let first =
    process.spawn_unlinked(fn() {
      let _never =
        database_support.once(key, fn() {
          panic as "the first build crashed on this"
        })
      Nil
    })
  let selector =
    process.new_selector()
    |> process.select_specific_monitor(process.monitor(first), fn(_down) { Nil })
  let Nil =
    open_wait.selected(
      selector:,
      what: "the first caller to end with its crash",
    )
  let lines = process.new_subject()
  let capture = log_capture.start(from: process.self(), into: lines)
  let second = database_support.once(key, fn() { 42 })
  assert second == 42 as "the second caller built for itself"
  let third = database_support.once(key, fn() { panic as "built a third time" })
  assert third == 42 as "the third caller got the second's value"
  let clean_key = "database_support_test a build that worked"
  assert database_support.once(clean_key, fn() { 7 }) == 7
  assert database_support.once(clean_key, fn() { 8 }) == 7
  log_capture.stop(capture)
  let logged =
    already_there.drained(
      from: lines,
      because: "the lines were logged by this process, which the capture reads as they are written",
    )
  let told = list.filter(logged, fn(line) { string.contains(line.1, key) })
  assert list.length(told) == 1
    as "one line names the key, the second caller's, and none the third's"
  let assert [#(level, text)] = told
  assert level == "warning" as "the line is a warning"
  assert string.contains(text, "the first build crashed on this")
    as { "the line names what the first build crashed with: " <> text }
  assert !list.any(logged, fn(line) { string.contains(line.1, clean_key) })
    as "a key whose first build worked is not logged"
}

/// A shared start whose work crashes gives the crash as its cause, so a start that fails on
/// the server's connection limit says so instead of "did not start". Evidence: the ask-flake
/// runs 5, 6 and 9, whose test output said only that the shared state did not start while the
/// worker's exit held `FATAL:  sorry, too many clients already`.
pub fn a_shared_start_whose_worker_crashes_gives_the_crash_as_its_cause_test() -> Nil {
  use <- owned_test.run(10_000)
  let line = "psql: FATAL:  sorry, too many clients already"
  let started =
    database_support.start_for_the_run(fn() {
      let assert Ok(_) = psql_that_fails(line)
      7
    })
  let assert Error(database_support.StartFailed(cause)) = started
  assert string.contains(cause, line)
    as { "the cause names the psql line the work crashed on: " <> cause }
}

/// What `psql` gives when the server refuses it; a function, so the compiler does not see that
/// the pattern `Ok(_)` it is matched against can never match.
fn psql_that_fails(
  line: String,
) -> Result(String, database_support.CommandFailed) {
  Error(database_support.CommandFailed(line))
}

/// A shared start whose work returns gives its value, and the worker stays alive after it,
/// because it holds the pool the work started. Evidence: the function's own doc comment.
pub fn a_shared_start_that_returns_gives_its_value_test() -> Nil {
  use <- owned_test.run(10_000)
  let started = process.new_subject()
  let result =
    database_support.start_for_the_run(fn() {
      process.send(started, process.self())
      7
    })
  assert result == Ok(7)
  let worker =
    open_wait.received(
      from: started,
      what: "the work to say which process ran it",
    )
  assert process.is_alive(worker) as "the worker that holds the pool is alive"
}

/// The processes waiting for the lock on `key`.
@external(erlang, "database_support_ffi", "lock_waiters")
fn lock_waiters(key: String) -> List(Pid)

/// Waits until `waiter` is among the processes waiting for the lock on `key`,
/// so the holder ends while the waiter waits for it. The lock sends the test no
/// event when a process starts to wait for it, so the test reads its waiters
/// every millisecond; the wait has no limit of its own, and the test's deadline
/// only warns while it goes on (`event_wait`).
fn wait_until_waiting(key: String, waiter: Pid) -> Nil {
  event_wait.until("the waiter to wait for the lock on " <> key, fn() {
    list.contains(lock_waiters(key), waiter)
  })
}

/// A run drops the databases of runs that ended and keeps the rest. The game
/// rule: a killed run's watcher dies with it, so its databases stay unless the
/// next run clears them; the pid in a database's name tells whether its run
/// can still be going, and a pid that any program holds is kept, so a run in
/// another worktree is never touched.
pub fn only_the_databases_of_dead_runs_are_swept_test() -> Nil {
  use <- owned_test.run(5000)
  let live = [100, 4242, 99_999]
  assert database_support.abandoned(
      names: [
        "genesis_test_77_1700000000000_template",
        "genesis_test_77_1700000000000_5",
        "genesis_test_100_1700000000000_template",
        "genesis_test_4242_1700000000000_9",
        "genesis_test_5_1_x",
      ],
      live_pids: live,
    )
    == [
      "genesis_test_77_1700000000000_template",
      "genesis_test_77_1700000000000_5",
      "genesis_test_5_1_x",
    ]
    as "a database whose pid no program holds is dropped, one whose pid is alive is kept"
}

/// Names that are not a run's databases are never dropped, whatever pids are
/// alive: another database on the server, a name with no run after the pid,
/// and a pid that is not plain digits.
pub fn names_that_are_not_a_runs_are_never_swept_test() -> Nil {
  use <- owned_test.run(5000)
  assert database_support.abandoned(
      names: [
        "postgres",
        "genesis_play",
        "genesis_test_",
        "genesis_test_77",
        "genesis_test_abc_1_x",
        "genesis_test_-5_1_x",
        "genesis_test_+5_1_x",
        "genesis_test__1_x",
        "other_genesis_test_77_1_x",
      ],
      live_pids: [],
    )
    == []
    as "only genesis_test_<pid>_<rest> names are a run's"
}

/// The sweep against the real server: a database named for a pid no program
/// holds is gone afterwards, and the database of this run, one named for a pid
/// that is alive (pid 1) and one that is not a run's stay.
pub fn the_sweep_drops_a_dead_runs_database_and_keeps_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  // The run's own sweep drops every abandoned database it lists, so `dead` is made after it ended.
  database_support.wait_for_the_runs_sweep(on: shared)
  // The run word of this VM (os pid and start time) is in every name, so a VM
  // that runs this test at the same time makes none of the same names; the
  // unique number alone counts from 1 in each VM.
  let suffix =
    string.replace(
      database_support.unused_name(on: shared),
      "genesis_test_",
      "",
    )
  let dead = "genesis_test_" <> ended_pid() <> "_1_" <> suffix
  let alive = "genesis_test_1_1_" <> suffix
  let foreign = "genesis_swept_elsewhere_" <> suffix
  let own = database_support.new_database(on: shared)
  [dead, alive, foreign]
  |> list.each(database_support.create_database(
    on: shared,
    name: _,
    options: "",
  ))
  let swept = database_support.sweep(on: shared)
  let exists = database_support.database_exists(on: shared, name: _)
  let dead_left = exists(dead)
  let kept = [exists(own), exists(alive), exists(foreign)]
  // Dropped before the assertions, so a failure leaves nothing behind.
  [dead, alive, foreign]
  |> list.each(fn(name) {
    let assert Ok(Nil) =
      database_support.execute(
        on: shared,
        sql: "drop database if exists \"" <> name <> "\" with (force)",
      )
      as "a database the test made was not dropped"
  })
  assert dead_left == False
    as "the database of a run that ended was not dropped"
  assert swept >= 1 as "the sweep counted the database of the run that ended"
  assert kept == [True, True, True]
    as "a database of this run, of a live pid or of no run was dropped"
}

/// The build of `shared` returns, and a database can be made from its template, while a sweep
/// that never ends is still running. The game rule: a test that asks for the run's shared
/// template waits for the template and for nothing else. Evidence: CI run 49757619082, where the
/// sweep of the first VM's 11-second-old databases ran inside the one-time build, which took
/// 55,590 ms against 5,004 ms in the first VM, and a test timed out at 60,000 ms. The sweep
/// that never ends stands for that wait. The existing guard for what the sweep drops and keeps
/// is `the_sweep_drops_a_dead_runs_database_and_keeps_the_rest_test`.
pub fn the_shared_build_returns_while_the_leftover_sweep_is_still_running_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let sweeps = process.new_subject()
  // The build runs in this process, so the probe's watcher, its pool and its databases end
  // with the test.
  let probe =
    database_support.build_shared(
      run: database_support.shared().run <> "_probe",
      sweeping: fn(_shared) {
        process.send(sweeps, process.self())
        process.sleep_forever()
      },
    )
  let sweeper = open_wait.received(from: sweeps, what: "the sweep to start")
  assert process.is_alive(sweeper)
    as "the sweep is still running when the build has returned"
  let copy = database_support.new_database(on: probe)
  assert database_support.database_exists(on: probe, name: copy)
    as "a database was made from the template of the build that returned"
  process.kill(sweeper)
}

/// A test that waits for the run's own sweep gets back only after that sweep has ended. The game
/// rule: the run's background sweep drops every abandoned database it lists, so a test that
/// counts the abandoned database it made must make it after the sweep has ended, or the sweep
/// may drop it first and the count is 0. The sweep here never ends by itself; a helper ends it
/// once the test has asked to wait.
pub fn the_wait_for_the_runs_sweep_returns_only_after_the_sweep_has_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let sweeps = process.new_subject()
  let probe =
    database_support.build_shared(
      run: database_support.shared().run <> "_wait",
      sweeping: fn(_shared) {
        process.send(sweeps, process.self())
        process.sleep_forever()
      },
    )
  let sweeper = open_wait.received(from: sweeps, what: "the sweep to start")
  let helpers = process.new_subject()
  process.spawn(fn() {
    let go = process.new_subject()
    process.send(helpers, go)
    process.receive_forever(go)
    process.kill(sweeper)
  })
  let go = open_wait.received(from: helpers, what: "the helper to start")
  process.send(go, Nil)
  database_support.wait_for_the_runs_sweep(on: probe)
  assert !process.is_alive(sweeper)
    as "the wait returned while the sweep was still running"
}

/// The sweep says how many databases it dropped and how long it took, as one notice, so a
/// reader of a run's log sees what the sweep cost apart from the template's build. Evidence: the
/// same CI log, whose lines said the build was slow and not why.
pub fn the_sweep_logs_how_many_databases_it_swept_and_how_long_it_took_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  // The run's own sweep drops every abandoned database it lists, so `dead` is made after it ended.
  database_support.wait_for_the_runs_sweep(on: shared)
  let dead =
    "genesis_test_"
    <> ended_pid()
    <> "_1_"
    <> string.replace(
      database_support.unused_name(on: shared),
      "genesis_test_",
      "",
    )
  database_support.create_database(on: shared, name: dead, options: "")
  let lines = process.new_subject()
  let capture = log_capture.start(from: process.self(), into: lines)
  database_support.sweep_and_log(shared)
  log_capture.stop(capture)
  let logged =
    already_there.drained(
      from: lines,
      because: "the lines were logged by this process, which the capture reads as they are written",
    )
  let told = list.filter(logged, fn(line) { string.contains(line.1, "swept") })
  let assert [#(level, text)] = told as "one line says what the sweep did"
  assert level == "notice" as "the line is a notice"
  let assert Ok(#(_, after)) = string.split_once(text, "swept ")
  let assert Ok(#(count, rest)) = string.split_once(after, " databases in ")
  let assert Ok(#(took, "")) = string.split_once(rest, " ms")
    as { "the line ends with the milliseconds: " <> text }
  let assert Ok(count) = int.parse(count) as { "a count in: " <> text }
  let assert Ok(_) = int.parse(took) as { "a time in: " <> text }
  assert count >= 1 as { "the database the test left is counted: " <> text }
  assert !database_support.database_exists(on: shared, name: dead)
    as "the database of the run that ended was dropped"
}

/// The pid of a program that has ended.
fn ended_pid() -> String {
  let assert Ok(output) =
    database_support.run_command("sh", ["-c", "echo $$"], [])
    as "a program did not run"
  string.trim(output)
}

/// What the database's settings are: the statements `scripts/data/database_settings.sh` prints
/// for them, for one fixed copy name, so two databases with the same settings give the same lines.
fn settings_of(
  shared: database_support.Shared,
  database: String,
) -> List(String) {
  database_support.settings_statements(of: database, for: "copy", on: shared)
}

/// `CREATE DATABASE ... TEMPLATE` copies the tables and not the database's settings (the
/// Postgres documentation, CREATE DATABASE), and the tables are found through the setting.
pub fn a_test_database_copy_has_its_templates_settings_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let template = settings_of(shared, shared.template)
  assert list.any(template, string.contains(_, "search_path="))
    as "the migrated template carries a search_path"
  assert settings_of(shared, database_support.new_database(on: shared))
    == template
    as "a database a test makes from it has the same settings"
}
