//// The coverage runner, run as its own process under a supervisor, with its
//// timer driven, its clock set and its pages the test's own subjects (or
//// processes of their own, when the test ends one). The script the runner calls
//// is a stand-in that the test holds and releases (`dashboard_coverage_support`)
//// in every test but two: SH1 and SH7 run the real `coverage.sh` of the
//// repository in a planted checkout, with a `gleam` of their own for the tool.
////
//// Expected values are the rule's (`coverage_reading`, tested apart) as the
//// process carries them out: a page is handed what is held when it joins and at
//// each change; a read or a run is a worker of the runner's factory, so the
//// workers a factory runs say what the runner started; and every time the test
//// asks the runner for its page count, the runner has handled everything sent to
//// it before (its sends to the test's own subject precede the reply), so what a
//// test finds in its mailbox after that is all there is. SH7 to SH9 start the
//// dashboard and ask by the names it holds.

import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import root/ask_support
import scripts/workflow/play_service/play_service_support as scene_support
import support/already_there
import support/event_wait
import support/login_clock
import tools/dashboard/coverage_reading.{Cut, Failed, Held, Kept, Key, Ran}
import tools/dashboard/coverage_runner
import tools/dashboard/dashboard_coverage_support.{KeyCall, RunCall}
import tools/dashboard_support
import tools/owned_test
import unitest

// ---------------------------------------------------------------------------
// Shared by the tests

/// Fires the timer's tick this many times. The tick of the chain that is
/// current is accepted each time, and each one arms the next timer.
fn fire_times(fire fire: fn() -> Nil, times times: Int) -> Nil {
  case times {
    0 -> Nil
    _ -> {
      fire()
      fire_times(fire:, times: times - 1)
    }
  }
}

/// A `gleam` that prints on both streams, records its call and ends with status
/// 1, as the coverage tool ends when it finds a gap. The password in its text is
/// in the form the dashboard hides.
const failing_tool =
  "#!/bin/bash
echo \"gleam $*\" >> \"$FAKE_DIR/calls\"
echo 'connect password => \"hunter2\" failed'
echo \"the tool's complaint\" >&2
exit 1
"

/// A `gleam` that notes its process id, says it runs and waits until the scene's
/// folder is removed, so that only the script's end ends it.
const waiting_tool =
  "#!/bin/bash
echo \"gleam $*\" >> \"$FAKE_DIR/calls\"
echo \"$$\" >> \"$FAKE_DIR/gleam.pids\"
echo \"the tool runs\"
while [ -d \"$FAKE_DIR\" ]; do sleep 0.05; done
"

/// The process ids the waiting tool noted, in the order its runs began.
fn tool_pids(scene scene: scene_support.Scene) -> List(Int) {
  scene_support.lines_of(scene, "gleam.pids")
  |> list.map(fn(line) {
    let assert Ok(pid) = int.parse(line) as "the tool noted a process id"
    pid
  })
}

// ---------------------------------------------------------------------------
// SH1

pub fn a_joined_page_is_handed_the_kept_run_with_its_key_raw_status_and_end_time_and_a_password_in_the_text_is_hidden_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- scene_support.with_scene
  let checkout =
    dashboard_coverage_support.real_checkout(scene:, tool: failing_tool)
  let rig =
    dashboard_coverage_support.started(
      script: checkout.script,
      cap_bytes: 1_000_000,
    )
  login_clock.set(rig.clock, 4200)

  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  let key = Key(commit: checkout.commit, changes: None)

  // The page is handed what is held when it joins, then the key that runs, then
  // the run: its text with the password hidden and the tool's own complaint
  // after it (the script merges the streams), its raw status 1 and the clock's
  // time when it ended.
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(key:)
  assert dashboard_coverage_support.handed(seen:, what: "the kept run")
    == dashboard_coverage_support.only_kept(Kept(
      key:,
      outcome: Ran(
        text: "connect password => \"[hidden]\" failed\nthe tool's complaint\n",
        cut: None,
        status: 1,
        ended_ms: 4200,
      ),
    ))

  // The tool was run once, by the script, as `gleam run -m tools/coverage`.
  assert scene_support.calls(scene) == ["gleam run -m tools/coverage"]
}

// ---------------------------------------------------------------------------
// SH2

pub fn ticks_queued_while_a_key_read_or_a_run_is_in_flight_start_nothing_and_publish_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  dashboard_coverage_support.hold(stand_in:, call: KeyCall)
  dashboard_coverage_support.hold(stand_in:, call: RunCall)
  let rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  let #(_, fire) = dashboard_coverage_support.await_armed(rig:)

  // Five ticks while the key read is held: the one key read goes on, no second
  // worker starts, and the page is handed nothing more.
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key"])
  fire_times(fire:, times: 5)
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert list.length(dashboard_coverage_support.workers_running(
      workers: rig.workers,
    ))
    == 1
    as "the one worker of the key read"
  already_there.nothing(
    on: seen,
    because: "the runner sends before it answers the count that was asked after the ticks",
  )

  // The key is released: the run starts, the page is handed the key that runs.
  dashboard_coverage_support.release(stand_in:, call: KeyCall)
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key", "run"])
  let _worker =
    dashboard_coverage_support.await_workers(workers: rig.workers, count: 1)

  // Five ticks while the run is held: no key is read, no second run starts, and
  // the page is handed nothing more.
  fire_times(fire:, times: 5)
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert list.length(dashboard_coverage_support.workers_running(
      workers: rig.workers,
    ))
    == 1
    as "the one worker of the run"
  already_there.nothing(
    on: seen,
    because: "the runner sends before it answers the count that was asked after the ticks",
  )

  // The run is released: the page is handed it, and the stand-in was called
  // once for each.
  dashboard_coverage_support.release(stand_in:, call: RunCall)
  assert dashboard_coverage_support.handed(seen:, what: "the kept run")
    == dashboard_coverage_support.only_kept(Kept(
      key: dashboard_coverage_support.key_a(),
      outcome: Ran(text: "run text", cut: None, status: 0, ended_ms: 0),
    ))
  assert dashboard_coverage_support.calls(stand_in:) == ["key", "run"]
}

// ---------------------------------------------------------------------------
// SH3a

pub fn a_page_that_leaves_during_a_key_read_starts_no_run_and_the_next_page_to_join_gets_the_run_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  dashboard_coverage_support.hold(stand_in:, call: KeyCall)
  dashboard_coverage_support.hold(stand_in:, call: RunCall)
  let rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )

  // The only page joins and ends while the key read is held.
  let seen_by_the_first = process.new_subject()
  let first =
    dashboard_coverage_support.another_page_joined(
      runner: rig.runner,
      seen: seen_by_the_first,
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key"])
  process.kill(first)
  event_wait.until("the runner to drop the page that ended", fn() {
    coverage_runner.subscriber_count(runner: rig.runner) == 0
  })

  // The key is released and read: no run starts, for no page is there. The
  // worker of the read ends before the runner is asked again, so the read has
  // been handled by then.
  dashboard_coverage_support.release(stand_in:, call: KeyCall)
  event_wait.until("the key read's worker to end", fn() {
    dashboard_coverage_support.workers_running(workers: rig.workers) == []
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 0
  assert dashboard_coverage_support.workers_running(workers: rig.workers) == []
    as "a run's worker, which waits at the held run"
  assert dashboard_coverage_support.calls(stand_in:) == ["key"]

  // The next page to join starts a read, and the run for its key.
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: [
    "key",
    "key",
    "run",
  ])
  dashboard_coverage_support.release(stand_in:, call: RunCall)
  assert dashboard_coverage_support.handed(seen:, what: "the kept run")
    == dashboard_coverage_support.only_kept(Kept(
      key: dashboard_coverage_support.key_a(),
      outcome: Ran(text: "run text", cut: None, status: 0, ended_ms: 0),
    ))
}

// ---------------------------------------------------------------------------
// SH3b

pub fn a_page_that_leaves_during_a_run_does_not_stop_it_and_the_next_page_is_handed_its_text_without_a_second_run_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  dashboard_coverage_support.hold(stand_in:, call: RunCall)
  let rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )

  // The only page joins, sees the run start and ends while the run is held.
  let seen_by_the_first = process.new_subject()
  let first =
    dashboard_coverage_support.another_page_joined(
      runner: rig.runner,
      seen: seen_by_the_first,
    )
  assert dashboard_coverage_support.handed(
      seen: seen_by_the_first,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(
      seen: seen_by_the_first,
      what: "the key that runs",
    )
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key", "run"])
  let assert [worker] =
    dashboard_coverage_support.await_workers(workers: rig.workers, count: 1)
  process.kill(first)
  event_wait.until("the runner to drop the page that ended", fn() {
    coverage_runner.subscriber_count(runner: rig.runner) == 0
  })

  // The run goes on without a page: its worker is the one that was running.
  assert dashboard_coverage_support.workers_running(workers: rig.workers)
    == [worker]

  // The run ends. A second run would wait at the hold again, and shows as a
  // worker, so the hold is set again before the next page joins.
  dashboard_coverage_support.release(stand_in:, call: RunCall)
  event_wait.until("the run's worker to end", fn() {
    dashboard_coverage_support.workers_running(workers: rig.workers) == []
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 0
  dashboard_coverage_support.hold(stand_in:, call: RunCall)

  // The next page is handed the text first; its read finds the key kept, so no
  // second run starts.
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.only_kept(Kept(
      key: dashboard_coverage_support.key_a(),
      outcome: Ran(text: "run text", cut: None, status: 0, ended_ms: 0),
    ))
  dashboard_coverage_support.await_calls(stand_in:, expected: [
    "key",
    "run",
    "key",
  ])
  event_wait.until("the second key read's worker to end", fn() {
    dashboard_coverage_support.workers_running(workers: rig.workers) == []
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert dashboard_coverage_support.workers_running(workers: rig.workers) == []
    as "a second run's worker, which waits at the held run"
  assert dashboard_coverage_support.calls(stand_in:) == ["key", "run", "key"]
  already_there.nothing(
    on: seen,
    because: "the runner sends before it answers the count that was asked after the read",
  )
}

// ---------------------------------------------------------------------------
// SH4a

pub fn a_worker_that_cannot_be_started_is_fed_back_as_a_start_failure_and_the_key_is_not_run_again_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  dashboard_coverage_support.hold(stand_in:, call: KeyCall)
  dashboard_coverage_support.hold(stand_in:, call: RunCall)

  // The factory is in a tree of its own, which the test ends while the runner
  // is stopped, after the key read's worker has answered: the key is read, and
  // the run's worker cannot be started.
  let rig =
    dashboard_coverage_support.started_without_factory(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )
  let tree = dashboard_coverage_support.factory_apart(rig:)
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key"])
  ask_support.while_suspended(
    process: dashboard_coverage_support.holder(name: rig.runner),
    body: fn() {
      dashboard_coverage_support.release(stand_in:, call: KeyCall)
      event_wait.until("the key read's worker to end", fn() {
        dashboard_coverage_support.workers_running(workers: rig.workers) == []
      })
      process.kill(tree)
      event_wait.until("the factory to be gone", fn() {
        process.named(rig.workers) == Error(Nil)
      })
    },
  )

  // The page is handed the key as it runs, then the failure kept for the key,
  // with the factory's own reason.
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  assert dashboard_coverage_support.handed(
      seen:,
      what: "the failure kept for the key",
    )
    == dashboard_coverage_support.only_kept(Kept(
      key: dashboard_coverage_support.key_a(),
      outcome: Failed(
        reason: "the coverage worker was not started: the supervisor is not running",
      ),
    ))

  // A factory is there again, and a tick reads the key again: it is the kept
  // key, so no second try starts.
  let #(_after_ms, fire) = dashboard_coverage_support.await_armed(rig:)
  let _tree = dashboard_coverage_support.factory_apart(rig:)
  dashboard_coverage_support.release(stand_in:, call: KeyCall)
  fire()
  dashboard_coverage_support.await_calls(stand_in:, expected: ["key", "key"])
  event_wait.until("the second key read's worker to end", fn() {
    dashboard_coverage_support.workers_running(workers: rig.workers) == []
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert dashboard_coverage_support.workers_running(workers: rig.workers) == []
    as "a second try's worker, which waits at the held run"
  assert dashboard_coverage_support.calls(stand_in:) == ["key", "key"]
  already_there.nothing(
    on: seen,
    because: "the runner sends before it answers the count that was asked after the read",
  )
}

// ---------------------------------------------------------------------------
// SH4b

pub fn a_worker_killed_during_a_run_is_held_as_a_failure_for_its_key_and_the_key_is_not_run_again_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  let rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )

  // A first run, for key A, is kept.
  dashboard_coverage_support.plant(
    stand_in:,
    call: RunCall,
    output: "first text",
    status: 0,
  )
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  let #(_after_ms, fire) = dashboard_coverage_support.await_armed(rig:)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  let first =
    Kept(
      key: dashboard_coverage_support.key_a(),
      outcome: Ran(text: "first text", cut: None, status: 0, ended_ms: 0),
    )
  assert dashboard_coverage_support.handed(seen:, what: "the first kept run")
    == dashboard_coverage_support.only_kept(first)

  // The checkout is now key B, and its run is held. The worker is ended as a
  // crash ends it.
  dashboard_coverage_support.plant(
    stand_in:,
    call: KeyCall,
    output: dashboard_coverage_support.key_line(
      key: dashboard_coverage_support.key_b(),
    ),
    status: 0,
  )
  dashboard_coverage_support.hold(stand_in:, call: RunCall)
  fire()
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == Held(
      running: Some(dashboard_coverage_support.key_b()),
      kept: Some(first),
      note: None,
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: [
    "key",
    "run",
    "key",
    "run",
  ])
  let assert [worker] =
    dashboard_coverage_support.await_workers(workers: rig.workers, count: 1)
  process.kill(worker)

  // The page is handed a failure for key B, which replaces A's text.
  assert dashboard_coverage_support.handed(
      seen:,
      what: "the failure kept for key B",
    )
    == dashboard_coverage_support.only_kept(Kept(
      key: dashboard_coverage_support.key_b(),
      outcome: Failed(
        reason: "the coverage worker ended before it answered: killed",
      ),
    ))

  // Ticks read key B again and start no run for it. A tick that comes while a
  // read is in flight starts nothing (SH2), so each tick is fired once the read
  // before it has ended.
  dashboard_coverage_support.release(stand_in:, call: RunCall)
  list.each([1, 2, 3], fn(reads) {
    fire()
    dashboard_coverage_support.await_calls(
      stand_in:,
      expected: list.append(
        ["key", "run", "key", "run"],
        list.repeat("key", reads),
      ),
    )
    event_wait.until("the key read's worker to end", fn() {
      dashboard_coverage_support.workers_running(workers: rig.workers) == []
    })
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert dashboard_coverage_support.calls(stand_in:)
    == list.append(["key", "run", "key", "run"], list.repeat("key", 3))
    as "the calls: no run after the failure"
  already_there.nothing(
    on: seen,
    because: "the runner sends before it answers the count that was asked after the reads",
  )
}

// ---------------------------------------------------------------------------
// SH5

pub fn a_key_script_that_is_missing_or_fails_is_held_in_words_and_the_next_tick_reads_it_again_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  dashboard_coverage_support.withdraw(stand_in:)
  let rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: 1_000_000,
    )
  let seen = dashboard_coverage_support.page_joined(runner: rig.runner)
  let #(_after_ms, fire) = dashboard_coverage_support.await_armed(rig:)

  // The script is not there: a note in words, and no run.
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(
      seen:,
      what: "the note of the missing script",
    )
    == Held(
      running: None,
      kept: None,
      note: Some("the key script is not found: " <> stand_in.script),
    )

  // The script is there and ends with status 1: the next tick reads it again,
  // and the note says so, with the script's first line.
  dashboard_coverage_support.put_back(stand_in:)
  dashboard_coverage_support.plant(
    stand_in:,
    call: KeyCall,
    output: "not a checkout\nmore\n",
    status: 1,
  )
  fire()
  assert dashboard_coverage_support.handed(
      seen:,
      what: "the note of the failing script",
    )
    == Held(
      running: None,
      kept: None,
      note: Some("the key script exited with status 1: not a checkout"),
    )
  event_wait.until("the key read's worker to end", fn() {
    dashboard_coverage_support.workers_running(workers: rig.workers) == []
  })
  assert coverage_runner.subscriber_count(runner: rig.runner) == 1
  assert dashboard_coverage_support.calls(stand_in:) == ["key"]
    as "the one call of the script that was there: no run"
}

// ---------------------------------------------------------------------------
// SH6

/// The size of the coverage tool's text that the measure of 2026-12-06 found
/// the largest, in bytes.
const measured_bytes = 184_191

pub fn a_run_text_of_the_measured_size_is_handed_to_a_page_whole_and_one_over_the_cap_is_handed_cut_with_the_cut_said_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use stand_in <- dashboard_coverage_support.with_stand_in
  let text = string.repeat("a", measured_bytes)
  dashboard_coverage_support.plant(
    stand_in:,
    call: RunCall,
    output: text,
    status: 0,
  )

  // A cap of the text's size: whole, and no cut.
  let whole_rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: measured_bytes,
    )
  let whole_page =
    dashboard_coverage_support.page_joined(runner: whole_rig.runner)
  let _held_at_the_join =
    dashboard_coverage_support.handed(
      seen: whole_page,
      what: "what is held at the join",
    )
  let _key_that_runs =
    dashboard_coverage_support.handed(
      seen: whole_page,
      what: "the key that runs",
    )
  let assert Held(
    running: None,
    kept: Some(Kept(
      key: _,
      outcome: Ran(text: whole, cut: whole_cut, status: 0, ended_ms: 0),
    )),
    note: None,
  ) = dashboard_coverage_support.handed(seen: whole_page, what: "the kept run")
  let whole_is_the_text = whole == text
  assert whole_is_the_text as "the text handed, whole"
  assert whole_cut == None

  // A cap one byte below: the text is cut at the cap, and the cut says both
  // sizes.
  let cut_rig =
    dashboard_coverage_support.started(
      script: stand_in.script,
      cap_bytes: measured_bytes - 1,
    )
  let cut_page = dashboard_coverage_support.page_joined(runner: cut_rig.runner)
  let _held_at_the_join =
    dashboard_coverage_support.handed(
      seen: cut_page,
      what: "what is held at the join",
    )
  let _key_that_runs =
    dashboard_coverage_support.handed(seen: cut_page, what: "the key that runs")
  let assert Held(
    running: None,
    kept: Some(Kept(
      key: _,
      outcome: Ran(text: cut_text, cut: the_cut, status: 0, ended_ms: 0),
    )),
    note: None,
  ) = dashboard_coverage_support.handed(seen: cut_page, what: "the kept run")
  let cut_is_the_start = cut_text == string.repeat("a", measured_bytes - 1)
  assert cut_is_the_start as "the text handed, cut at the cap"
  assert the_cut
    == Some(Cut(cap_bytes: measured_bytes - 1, size_bytes: measured_bytes))
}

// ---------------------------------------------------------------------------
// SH7

pub fn a_runner_restart_ends_the_run_in_flight_before_the_replacement_starts_and_the_replacement_runs_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- scene_support.with_scene
  let checkout =
    dashboard_coverage_support.real_checkout(scene:, tool: waiting_tool)
  let running =
    dashboard_coverage_support.dashboard_started(
      home: scene.home,
      script: checkout.script,
    )
  let key = Key(commit: checkout.commit, changes: None)

  // A page joins and the real script runs the tool, which waits.
  let seen =
    dashboard_coverage_support.page_joined(runner: running.coverage_runner)
  assert dashboard_coverage_support.handed(
      seen:,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(seen:, what: "the key that runs")
    == dashboard_coverage_support.running_for(key:)
  event_wait.until("the tool to begin", fn() {
    list.length(tool_pids(scene:)) == 1
  })
  let assert [tool] = tool_pids(scene:)
  let assert [old_worker] =
    dashboard_coverage_support.await_workers(
      workers: running.coverage_workers,
      count: 1,
    )

  // The runner is ended as a crash ends it. Its worker is gone by the time a
  // process holds its name again: the factory is rebuilt after the runner.
  let old_runner =
    dashboard_coverage_support.kill_holder(name: running.coverage_runner)
  let _new_runner =
    ask_support.await_new_pid(name: running.coverage_runner, not: old_runner)
  assert process.is_alive(old_worker) == False
    as "the old run's worker, ended before the replacement started"

  // The script saw its input end and ended the tool with its group.
  event_wait.until("the first run's tool to be gone", fn() {
    !scene_support.alive(pid: tool)
  })

  // The replacement keeps nothing: a page is handed nothing, then the same key
  // runs again.
  let again =
    dashboard_coverage_support.page_joined(runner: running.coverage_runner)
  assert dashboard_coverage_support.handed(
      seen: again,
      what: "what the replacement holds",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(
      seen: again,
      what: "the key that runs again",
    )
    == dashboard_coverage_support.running_for(key:)
  event_wait.until("the tool to begin again", fn() {
    list.length(tool_pids(scene:)) == 2
  })
}

// ---------------------------------------------------------------------------
// SH8

pub fn a_death_of_the_run_factory_leaves_the_runner_and_its_kept_run_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  use stand_in <- dashboard_coverage_support.with_stand_in
  let running =
    dashboard_coverage_support.dashboard_started(home:, script: stand_in.script)

  // A run is kept.
  let first_seen = process.new_subject()
  let first_page =
    dashboard_coverage_support.another_page_joined(
      runner: running.coverage_runner,
      seen: first_seen,
    )
  assert dashboard_coverage_support.handed(
      seen: first_seen,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.nothing_held()
  assert dashboard_coverage_support.handed(
      seen: first_seen,
      what: "the key that runs",
    )
    == dashboard_coverage_support.running_for(
      key: dashboard_coverage_support.key_a(),
    )
  let assert Held(
    running: None,
    kept: Some(
      Kept(
        key: _,
        outcome: Ran(text: "run text", cut: None, status: 0, ended_ms: _),
      ) as kept,
    ),
    note: None,
  ) = dashboard_coverage_support.handed(seen: first_seen, what: "the kept run")

  // The factory ends. The runner is the same process, and a page that joins is
  // handed the kept run.
  let runner = dashboard_coverage_support.holder(name: running.coverage_runner)
  let factory =
    dashboard_coverage_support.kill_holder(name: running.coverage_workers)
  let _new_factory =
    ask_support.await_new_pid(name: running.coverage_workers, not: factory)
  assert process.named(running.coverage_runner) == Ok(runner)
  let second_seen = process.new_subject()
  let second_page =
    dashboard_coverage_support.another_page_joined(
      runner: running.coverage_runner,
      seen: second_seen,
    )
  assert dashboard_coverage_support.handed(
      seen: second_seen,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.only_kept(kept)

  // Both pages end, and the next one to join reads the key again. The checkout
  // is key B now, and its run is held, so it is in flight when the factory ends.
  process.kill(first_page)
  process.kill(second_page)
  event_wait.until("the runner to drop both pages", fn() {
    coverage_runner.subscriber_count(runner: running.coverage_runner) == 0
  })
  dashboard_coverage_support.plant(
    stand_in:,
    call: KeyCall,
    output: dashboard_coverage_support.key_line(
      key: dashboard_coverage_support.key_b(),
    ),
    status: 0,
  )
  dashboard_coverage_support.hold(stand_in:, call: RunCall)
  let third_seen = process.new_subject()
  let _third_page =
    dashboard_coverage_support.another_page_joined(
      runner: running.coverage_runner,
      seen: third_seen,
    )
  assert dashboard_coverage_support.handed(
      seen: third_seen,
      what: "what is held at the join",
    )
    == dashboard_coverage_support.only_kept(kept)
  assert dashboard_coverage_support.handed(
      seen: third_seen,
      what: "the key that runs",
    )
    == Held(
      running: Some(dashboard_coverage_support.key_b()),
      kept: Some(kept),
      note: None,
    )
  dashboard_coverage_support.await_calls(stand_in:, expected: [
    "key",
    "run",
    "key",
    "run",
  ])
  let _worker =
    dashboard_coverage_support.await_workers(
      workers: running.coverage_workers,
      count: 1,
    )
  let _factory =
    dashboard_coverage_support.kill_holder(name: running.coverage_workers)

  // The runner is told the worker ended: a failure for key B, in words.
  let assert Held(
    running: None,
    kept: Some(Kept(key: failed_key, outcome: Failed(reason:))),
    note: None,
  ) =
    dashboard_coverage_support.handed(
      seen: third_seen,
      what: "the failure kept for key B",
    )
  assert failed_key == dashboard_coverage_support.key_b()
  assert string.starts_with(
    reason,
    "the coverage worker ended before it answered",
  )
    as reason
  assert process.named(running.coverage_runner) == Ok(runner)
}

// ---------------------------------------------------------------------------
// SH9

pub fn the_dashboard_starts_the_runner_and_its_factory_in_a_rest_for_one_subtree_of_their_own_with_the_other_subtrees_untouched_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  let running =
    dashboard_coverage_support.dashboard_started(
      home:,
      script: home <> "/no-coverage",
    )
  let commander = dashboard_coverage_support.holder(name: running.commander)
  let cache = dashboard_coverage_support.holder(name: running.ground_cache)
  let runner = dashboard_coverage_support.holder(name: running.coverage_runner)
  let factory =
    dashboard_coverage_support.holder(name: running.coverage_workers)

  // The commander ends: the runner and its factory are the same processes.
  process.kill(commander)
  let _replacement =
    ask_support.await_new_pid(name: running.commander, not: commander)
  assert process.named(running.coverage_runner) == Ok(runner)
  assert process.named(running.coverage_workers) == Ok(factory)

  // The ground cache ends: the same.
  process.kill(cache)
  let _replacement =
    ask_support.await_new_pid(name: running.ground_cache, not: cache)
  assert process.named(running.coverage_runner) == Ok(runner)
  assert process.named(running.coverage_workers) == Ok(factory)

  // The runner ends: the factory, which is after it, is replaced, and the other
  // subtrees' processes are the ones that were there.
  let commander_now = dashboard_coverage_support.holder(name: running.commander)
  let cache_now = dashboard_coverage_support.holder(name: running.ground_cache)
  process.kill(runner)
  let _replacement =
    ask_support.await_new_pid(name: running.coverage_runner, not: runner)
  let _replacement =
    ask_support.await_new_pid(name: running.coverage_workers, not: factory)
  assert process.named(running.commander) == Ok(commander_now)
  assert process.named(running.ground_cache) == Ok(cache_now)
}
