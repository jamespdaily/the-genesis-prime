//// The rule of the coverage runner (`coverage_reading`). Expected values are
//// the rule's own, as the header of the rule states them: one activity at a
//// time, ids from one counter and an answer of any other id changes nothing,
//// the kept outcome is the last run attempted by its key (a failure too) and
//// the same key starts no second run, a run starts only for a key read while a
//// page is there, a text is hidden of passwords once and then cut at the cap on
//// a character boundary, and a page is handed what is held. Every scene is built
//// by feeding the rule events from a runner that has done nothing, so a row
//// states only what differs. A time comes in with an event; no row reads a clock.
////
//// The key line is the form `coverage.sh key` prints
//// (`commit=COMMIT changes=none`, or `changes=HASH`): its commit is 40 hex
//// digits, git's own object name.

import code_rule/purity
import code_rule/source.{SourceFile}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import qcheck
import simplifile
import tools/dashboard/coverage_reading.{
  type Activity, type Effect, type Event, type Held, type Kept, type Key,
  type Outcome, type State, Failed, HandHeld, Held, Idle, Kept, Key, KeyRead,
  KeyRefused, PageJoined, PageLeft, Publish, Ran, ReadKey, ReadingKey, RunEnded,
  Running, StartRun, Ticked, WorkerDown, WorkerNotStarted,
}
import tools/dashboard/dashboard_coverage_support
import tools/dashboard/script
import tools/owned_test

// ---------------------------------------------------------------------------
// Scenes

/// The cap of a text in the rows that do not cut one.
const cap = 1000

fn key_c() -> Key {
  Key(commit: string.repeat("d", 40), changes: None)
}

fn finished(
  text text: String,
  status status: Int,
) -> Result(script.Finished, script.Failure) {
  Ok(script.Finished(output: <<text:utf8>>, status:))
}

/// The rule's state after these events, whatever they asked for.
fn feed(state state: State, events events: List(Event)) -> State {
  list.fold(events, state, fn(state, event) {
    coverage_reading.rule(state, event).0
  })
}

/// The state, once its activity is what the scene says it is.
fn scene(state state: State, is activity: Activity) -> State {
  assert coverage_reading.activity(state) == activity
    as "the scene is not the one the row names"
  state
}

/// A runner that has done nothing.
fn fresh() -> State {
  coverage_reading.new(cap_bytes: cap)
}

/// A page has joined: the key is being read, under id 0.
fn reading() -> State {
  scene(feed(fresh(), [PageJoined(first: True)]), is: ReadingKey(id: 0))
}

/// The key was A: its run goes, under id 1.
fn running_a() -> State {
  scene(
    feed(reading(), [
      KeyRead(id: 0, key: Ok(dashboard_coverage_support.key_a())),
    ]),
    is: Running(key: dashboard_coverage_support.key_a(), id: 1),
  )
}

/// The run of A ended: A's text is kept, and nothing is going on.
fn kept_a() -> State {
  scene(
    feed(running_a(), [
      RunEnded(id: 1, result: finished(text: "a's text", status: 0), at_ms: 500),
    ]),
    is: Idle,
  )
}

/// What `kept_a` holds.
fn a_kept() -> Kept {
  Kept(
    key: dashboard_coverage_support.key_a(),
    outcome: Ran(text: "a's text", cut: None, status: 0, ended_ms: 500),
  )
}

/// The run of A passed its deadline: a failure is kept for A.
fn failed_a() -> State {
  scene(
    feed(running_a(), [
      RunEnded(
        id: 1,
        result: Error(script.DeadlineReached(900_000)),
        at_ms: 500,
      ),
    ]),
    is: Idle,
  )
}

/// What `failed_a` holds.
fn a_failed() -> Kept {
  Kept(
    key: dashboard_coverage_support.key_a(),
    outcome: Failed(reason: "the coverage run did not finish in 900 s"),
  )
}

/// A tick came after A's run: the key is read again, under id 2.
fn reading_after_a() -> State {
  scene(feed(kept_a(), [Ticked]), is: ReadingKey(id: 2))
}

/// A run of B ended after A's, and a tick came: the key is read, under id 4.
fn reading_after_b_after_a() -> State {
  scene(
    feed(reading_after_a(), [
      KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_b())),
      RunEnded(id: 3, result: finished(text: "b's text", status: 0), at_ms: 700),
      Ticked,
    ]),
    is: ReadingKey(id: 4),
  )
}

/// What `reading_after_b_after_a` holds.
fn b_kept() -> Kept {
  Kept(
    key: dashboard_coverage_support.key_b(),
    outcome: Ran(text: "b's text", cut: None, status: 0, ended_ms: 700),
  )
}

// ---------------------------------------------------------------------------
// R1: each event in each state

/// What a row expects of an event: the effects in order, what the runner is
/// doing after it and what a page is handed after it.
type Row {
  Row(
    what: String,
    from: State,
    event: Event,
    effects: List(Effect),
    activity: Activity,
    held: Held,
  )
}

fn check(row row: Row) -> State {
  let #(after, effects) = coverage_reading.rule(row.from, row.event)
  assert effects == row.effects as { row.what <> ": effects" }
  assert coverage_reading.activity(after) == row.activity
    as { row.what <> ": activity" }
  assert coverage_reading.held(after) == row.held as { row.what <> ": held" }
  after
}

/// The event changes nothing: the same state and no effect.
fn check_unchanged(
  what what: String,
  from from: State,
  event event: Event,
) -> Nil {
  let #(after, effects) = coverage_reading.rule(from, event)
  assert effects == [] as { what <> ": effects" }
  assert after == from as { what <> ": state" }
}

pub fn coverage_reading_gives_each_event_in_each_state_its_new_state_and_effects_test() -> Nil {
  use <- owned_test.run(5000)
  let a_reason = "the key script exited with status 1: not a checkout"
  let a_run_not_started =
    "the coverage worker was not started: supervisor not running"
  let a_down = "the coverage worker ended before it answered: killed"

  // Row 1: the first page starts the first read and is handed nothing yet.
  let _after =
    check(Row(
      what: "the first page joins an idle runner",
      from: fresh(),
      event: PageJoined(first: True),
      effects: [ReadKey(id: 0), HandHeld],
      activity: ReadingKey(id: 0),
      held: dashboard_coverage_support.nothing_held(),
    ))

  // Row 2: a second page during a read starts no second read.
  let _after =
    check(Row(
      what: "a second page joins during a key read",
      from: reading(),
      event: PageJoined(first: False),
      effects: [HandHeld],
      activity: ReadingKey(id: 0),
      held: dashboard_coverage_support.nothing_held(),
    ))

  // Row 3: a page that joins a run is handed what runs and what is kept.
  let running_a_after_b =
    scene(
      feed(fresh(), [
        PageJoined(first: True),
        KeyRead(id: 0, key: Ok(dashboard_coverage_support.key_b())),
        RunEnded(
          id: 1,
          result: finished(text: "b's text", status: 0),
          at_ms: 300,
        ),
        Ticked,
        KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_a())),
      ]),
      is: Running(key: dashboard_coverage_support.key_a(), id: 3),
    )
  let _after =
    check(Row(
      what: "a page joins a run of A that follows a kept run of B",
      from: running_a_after_b,
      event: PageJoined(first: False),
      effects: [HandHeld],
      activity: Running(key: dashboard_coverage_support.key_a(), id: 3),
      held: Held(
        running: Some(dashboard_coverage_support.key_a()),
        kept: Some(Kept(
          key: dashboard_coverage_support.key_b(),
          outcome: Ran(text: "b's text", cut: None, status: 0, ended_ms: 300),
        )),
        note: None,
      ),
    ))

  // Row 4: a tick while idle with a page reads the key, under a new id.
  let _after =
    check(Row(
      what: "a tick while idle with a page",
      from: kept_a(),
      event: Ticked,
      effects: [ReadKey(id: 2)],
      activity: ReadingKey(id: 2),
      held: dashboard_coverage_support.only_kept(a_kept()),
    ))

  // Rows 5 to 7: a tick while busy, or with no page, starts nothing.
  list.each([1, 2, 3], fn(_) {
    check_unchanged(
      "a tick queued behind a key read",
      from: reading(),
      event: Ticked,
    )
  })
  check_unchanged("a tick during a run", from: running_a(), event: Ticked)
  check_unchanged(
    "a tick queued before the last page left",
    from: feed(kept_a(), [PageLeft(last: True)]),
    event: Ticked,
  )

  // Row 8: the key of a read, with a page there and nothing kept, starts its run.
  let _after =
    check(Row(
      what: "the key is read, nothing is kept",
      from: reading(),
      event: KeyRead(id: 0, key: Ok(dashboard_coverage_support.key_a())),
      effects: [
        StartRun(key: dashboard_coverage_support.key_a(), id: 1),
        Publish,
      ],
      activity: Running(key: dashboard_coverage_support.key_a(), id: 1),
      held: Held(
        running: Some(dashboard_coverage_support.key_a()),
        kept: None,
        note: None,
      ),
    ))

  // Rows 9 and 10: the kept key, whether it ran or failed, starts no second run.
  let _after =
    check(Row(
      what: "the key is the kept run's",
      from: reading_after_a(),
      event: KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_a())),
      effects: [],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(a_kept()),
    ))
  let _after =
    check(Row(
      what: "the key is the failed run's",
      from: scene(feed(failed_a(), [Ticked]), is: ReadingKey(id: 2)),
      event: KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_a())),
      effects: [],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(a_failed()),
    ))

  // Row 11: another key runs, and the kept run stays A's until B's run ends.
  let _after =
    check(Row(
      what: "the key is another than the kept run's",
      from: reading_after_a(),
      event: KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_b())),
      effects: [
        StartRun(key: dashboard_coverage_support.key_b(), id: 3),
        Publish,
      ],
      activity: Running(key: dashboard_coverage_support.key_b(), id: 3),
      held: Held(
        running: Some(dashboard_coverage_support.key_b()),
        kept: Some(a_kept()),
        note: None,
      ),
    ))

  // Row 12: A, B, A runs A again.
  let _after =
    check(Row(
      what: "A comes back after B's run",
      from: reading_after_b_after_a(),
      event: KeyRead(id: 4, key: Ok(dashboard_coverage_support.key_a())),
      effects: [
        StartRun(key: dashboard_coverage_support.key_a(), id: 5),
        Publish,
      ],
      activity: Running(key: dashboard_coverage_support.key_a(), id: 5),
      held: Held(
        running: Some(dashboard_coverage_support.key_a()),
        kept: Some(b_kept()),
        note: None,
      ),
    ))

  // Row 13: a key reply of another id changes nothing.
  check_unchanged(
    "a key reply of a stale id",
    from: reading(),
    event: KeyRead(id: 7, key: Ok(dashboard_coverage_support.key_a())),
  )

  // Rows 14 and 15: a key that comes after the last page left starts no run, and
  // the next page reads again under a new id.
  let page_left_during_the_read =
    scene(feed(reading(), [PageLeft(last: True)]), is: ReadingKey(id: 0))
  let after_the_late_key =
    check(Row(
      what: "the key comes after the last page left",
      from: page_left_during_the_read,
      event: KeyRead(id: 0, key: Ok(dashboard_coverage_support.key_a())),
      effects: [],
      activity: Idle,
      held: dashboard_coverage_support.nothing_held(),
    ))
  let _after =
    check(Row(
      what: "a page joins after the late key",
      from: after_the_late_key,
      event: PageJoined(first: True),
      effects: [ReadKey(id: 1), HandHeld],
      activity: ReadingKey(id: 1),
      held: dashboard_coverage_support.nothing_held(),
    ))

  // Row 16: a key that could not be read is a note, published when it differs
  // from the note held, and a key read that works clears it.
  let noted =
    check(Row(
      what: "the key could not be read",
      from: reading(),
      event: KeyRead(id: 0, key: Error(KeyRefused(a_reason))),
      effects: [Publish],
      activity: Idle,
      held: Held(running: None, kept: None, note: Some(a_reason)),
    ))
  let _after =
    check(Row(
      what: "the key could not be read, with A kept",
      from: reading_after_a(),
      event: KeyRead(id: 2, key: Error(KeyRefused(a_reason))),
      effects: [Publish],
      activity: Idle,
      held: Held(running: None, kept: Some(a_kept()), note: Some(a_reason)),
    ))
  let read_again = scene(feed(noted, [Ticked]), is: ReadingKey(id: 1))
  let _after =
    check(Row(
      what: "the same reason again",
      from: read_again,
      event: KeyRead(id: 1, key: Error(KeyRefused(a_reason))),
      effects: [],
      activity: Idle,
      held: Held(running: None, kept: None, note: Some(a_reason)),
    ))
  let _after =
    check(Row(
      what: "another reason",
      from: read_again,
      event: KeyRead(
        id: 1,
        key: Error(KeyRefused("the key script did not finish in 10 s")),
      ),
      effects: [Publish],
      activity: Idle,
      held: Held(
        running: None,
        kept: None,
        note: Some("the key script did not finish in 10 s"),
      ),
    ))
  let _after =
    check(Row(
      what: "the key is read after a note",
      from: read_again,
      event: KeyRead(id: 1, key: Ok(dashboard_coverage_support.key_a())),
      effects: [
        StartRun(key: dashboard_coverage_support.key_a(), id: 2),
        Publish,
      ],
      activity: Running(key: dashboard_coverage_support.key_a(), id: 2),
      held: Held(
        running: Some(dashboard_coverage_support.key_a()),
        kept: None,
        note: None,
      ),
    ))

  // Rows 17 to 19: the end of a run keeps its text, its raw status and its time,
  // with a page there or none.
  let _after =
    check(Row(
      what: "a run ends with status 0",
      from: running_a(),
      event: RunEnded(
        id: 1,
        result: finished(text: "tool text", status: 0),
        at_ms: 500,
      ),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Ran(text: "tool text", cut: None, status: 0, ended_ms: 500),
      )),
    ))
  let _after =
    check(Row(
      what: "a run ends with status 1",
      from: running_a(),
      event: RunEnded(
        id: 1,
        result: finished(text: "tool text", status: 1),
        at_ms: 500,
      ),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Ran(text: "tool text", cut: None, status: 1, ended_ms: 500),
      )),
    ))
  let _after =
    check(Row(
      what: "a run ends after the last page left",
      from: scene(
        feed(running_a(), [PageLeft(last: True)]),
        is: Running(key: dashboard_coverage_support.key_a(), id: 1),
      ),
      event: RunEnded(
        id: 1,
        result: finished(text: "tool text", status: 0),
        at_ms: 500,
      ),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Ran(text: "tool text", cut: None, status: 0, ended_ms: 500),
      )),
    ))

  // Row 20: a run that passed its deadline is a failure with no text and no
  // status, and its key is not run again.
  let _after =
    check(Row(
      what: "a run passes its deadline",
      from: running_a(),
      event: RunEnded(
        id: 1,
        result: Error(script.DeadlineReached(900_000)),
        at_ms: 500,
      ),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(a_failed()),
    ))

  // Row 21: a script that is not there, not executable or not started is a
  // failure in words.
  list.each(
    [
      #(
        script.NotFound(path: "/x/coverage.sh"),
        "the coverage run is not found: /x/coverage.sh",
      ),
      #(
        script.NotExecutable(path: "/x/coverage.sh"),
        "the coverage run is not executable: /x/coverage.sh",
      ),
      #(
        script.NotStarted(path: "/x/coverage.sh", reason: "eacces"),
        "the coverage run did not start (/x/coverage.sh): eacces",
      ),
    ],
    fn(row) {
      let #(failure, reason) = row
      let _after =
        check(Row(
          what: "a run whose script " <> reason,
          from: running_a(),
          event: RunEnded(id: 1, result: Error(failure), at_ms: 500),
          effects: [Publish],
          activity: Idle,
          held: dashboard_coverage_support.only_kept(Kept(
            key: dashboard_coverage_support.key_a(),
            outcome: Failed(reason:),
          )),
        ))
      Nil
    },
  )

  // Row 22: a run end of another id changes nothing.
  check_unchanged(
    "a run end of a stale id",
    from: running_a(),
    event: RunEnded(
      id: 9,
      result: finished(text: "tool text", status: 0),
      at_ms: 500,
    ),
  )

  // Row 23: a worker that was not started is a failure for the key, which is
  // not run again.
  let not_started =
    check(Row(
      what: "the worker of a run was not started",
      from: running_a(),
      event: WorkerNotStarted(id: 1, reason: "supervisor not running"),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Failed(reason: a_run_not_started),
      )),
    ))
  let _after =
    check(Row(
      what: "the key whose worker was not started comes again",
      from: scene(feed(not_started, [Ticked]), is: ReadingKey(id: 2)),
      event: KeyRead(id: 2, key: Ok(dashboard_coverage_support.key_a())),
      effects: [],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Failed(reason: a_run_not_started),
      )),
    ))

  // Row 24: a worker of a key read that was not started is a note, and the next
  // tick reads again.
  let key_worker_not_started =
    check(Row(
      what: "the worker of a key read was not started",
      from: reading(),
      event: WorkerNotStarted(id: 0, reason: "supervisor not running"),
      effects: [Publish],
      activity: Idle,
      held: Held(running: None, kept: None, note: Some(a_run_not_started)),
    ))
  let _after =
    check(Row(
      what: "a tick after a key worker that was not started",
      from: key_worker_not_started,
      event: Ticked,
      effects: [ReadKey(id: 1)],
      activity: ReadingKey(id: 1),
      held: Held(running: None, kept: None, note: Some(a_run_not_started)),
    ))

  // Row 25: a worker that ended during a run is a failure for the key.
  let _after =
    check(Row(
      what: "the worker of a run ended",
      from: running_a(),
      event: WorkerDown(id: 1, reason: "killed"),
      effects: [Publish],
      activity: Idle,
      held: dashboard_coverage_support.only_kept(Kept(
        key: dashboard_coverage_support.key_a(),
        outcome: Failed(reason: a_down),
      )),
    ))

  // Row 26: a worker that ended during a key read is a note.
  let _after =
    check(Row(
      what: "the worker of a key read ended",
      from: reading(),
      event: WorkerDown(id: 0, reason: "killed"),
      effects: [Publish],
      activity: Idle,
      held: Held(running: None, kept: None, note: Some(a_down)),
    ))

  // Row 27: the exit of a worker that has answered changes nothing.
  check_unchanged(
    "a worker's exit after its answer",
    from: kept_a(),
    event: WorkerDown(id: 1, reason: "normal"),
  )
  check_unchanged(
    "a worker's exit after its answer, when another read has begun",
    from: reading_after_a(),
    event: WorkerDown(id: 1, reason: "normal"),
  )

  // Rows 28 and 29: the last page's departure is no effect, and ends no run and
  // no read (a key that comes after it is row 14's).
  let _after =
    check(Row(
      what: "the last page leaves during a run",
      from: running_a(),
      event: PageLeft(last: True),
      effects: [],
      activity: Running(key: dashboard_coverage_support.key_a(), id: 1),
      held: Held(
        running: Some(dashboard_coverage_support.key_a()),
        kept: None,
        note: None,
      ),
    ))
  let _after =
    check(Row(
      what: "the last page leaves during a key read",
      from: reading(),
      event: PageLeft(last: True),
      effects: [],
      activity: ReadingKey(id: 0),
      held: dashboard_coverage_support.nothing_held(),
    ))

  // Row 29a: a departure that leaves other pages changes nothing, even when the
  // runner counts no page (a monitor's end that matched none).
  check_unchanged(
    "a page leaves and others stay, with a page counted",
    from: reading(),
    event: PageLeft(last: False),
  )
  check_unchanged(
    "a page leaves and others stay, with no page counted",
    from: fresh(),
    event: PageLeft(last: False),
  )
  Nil
}

// ---------------------------------------------------------------------------
// R2: the key line

fn a_key_line(commit commit: String, changes changes: String) -> String {
  "commit=" <> commit <> " changes=" <> changes <> "\n"
}

pub fn a_key_line_is_read_into_a_key_and_output_that_holds_none_is_refused_with_its_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let commit = string.repeat("a", 40)
  let hash = string.repeat("c", 40)
  let line_without_changes = a_key_line(commit:, changes: "none")
  let line_with_changes = a_key_line(commit:, changes: hash)

  let rows = [
    #(
      "no change",
      finished(text: line_without_changes, status: 0),
      Ok(Key(commit:, changes: None)),
    ),
    #(
      "a hash of the changes",
      finished(text: line_with_changes, status: 0),
      Ok(Key(commit:, changes: Some(hash))),
    ),
    #(
      "a line the reader does not know before the key line",
      finished(text: "a warning of git's\n" <> line_without_changes, status: 0),
      Ok(Key(commit:, changes: None)),
    ),
    #(
      "a line the reader does not know after the key line",
      finished(text: line_with_changes <> "a later line\n", status: 0),
      Ok(Key(commit:, changes: Some(hash))),
    ),
    #(
      "no key line",
      finished(text: "a warning of git's\n", status: 0),
      Error("the key script printed no key line"),
    ),
    #(
      "an empty output",
      finished(text: "", status: 0),
      Error("the key script printed no key line"),
    ),
    #(
      "a commit that is not 40 hex digits",
      finished(text: a_key_line(commit: "abc123", changes: "none"), status: 0),
      Error("the key line's commit is not 40 hex digits: abc123"),
    ),
    #(
      "a commit in upper case, which git does not print",
      finished(
        text: a_key_line(commit: string.repeat("A", 40), changes: "none"),
        status: 0,
      ),
      Error(
        "the key line's commit is not 40 hex digits: " <> string.repeat("A", 40),
      ),
    ),
    #(
      "a commit of 40 characters that are not all hex digits",
      finished(
        text: a_key_line(commit: string.repeat("g", 40), changes: "none"),
        status: 0,
      ),
      Error(
        "the key line's commit is not 40 hex digits: " <> string.repeat("g", 40),
      ),
    ),
    #(
      "changes with no value",
      finished(text: "commit=" <> commit <> " changes=\n", status: 0),
      Error("the key line has no value after changes="),
    ),
    #(
      "a status other than 0, with its first line",
      finished(text: "fatal: not a git repository\nmore\n", status: 1),
      Error("the key script exited with status 1: fatal: not a git repository"),
    ),
    #(
      "a status other than 0 and a key line",
      finished(text: line_without_changes, status: 3),
      Error(
        "the key script exited with status 3: "
        <> string.trim(line_without_changes),
      ),
    ),
    #(
      "a status other than 0 and no output",
      finished(text: "", status: 2),
      Error("the key script exited with status 2"),
    ),
    #(
      "output that is not text",
      Ok(script.Finished(output: <<0xff, 0xfe, 0x41>>, status: 0)),
      Error("the key script's output is not text"),
    ),
    #(
      "a script that is not found",
      Error(script.NotFound(path: "/x/coverage.sh")),
      Error("the key script is not found: /x/coverage.sh"),
    ),
    #(
      "a script that passed its deadline",
      Error(script.DeadlineReached(deadline_ms: 10_000)),
      Error("the key script did not finish in 10 s"),
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, ran, expected) = row
    assert result.map_error(coverage_reading.key_from(ran), fn(refused) {
        refused.reason
      })
      == expected
      as what
  })
}

// ---------------------------------------------------------------------------
// R3: the text of a run

/// What a run that printed `output` and ended with `status` is kept as, under
/// a cap of `cap_bytes`.
fn kept_outcome(
  output output: BitArray,
  status status: Int,
  cap_bytes cap_bytes: Int,
) -> Outcome {
  let running =
    feed(coverage_reading.new(cap_bytes:), [
      PageJoined(first: True),
      KeyRead(id: 0, key: Ok(dashboard_coverage_support.key_a())),
    ])
  let ended =
    feed(running, [
      RunEnded(id: 1, result: Ok(script.Finished(output:, status:)), at_ms: 900),
    ])
  let assert Some(Kept(key: _, outcome:)) = coverage_reading.held(ended).kept
    as "the run's outcome is kept"
  outcome
}

fn text_of(text text: String, cap_bytes cap_bytes: Int) -> Outcome {
  kept_outcome(output: <<text:utf8>>, status: 0, cap_bytes:)
}

pub fn a_runs_text_is_hidden_of_passwords_once_cut_at_the_cap_on_a_character_boundary_and_a_cut_is_said_test() -> Nil {
  use <- owned_test.run(5000)

  // A password in the form `redaction` knows is hidden and the rest stays.
  assert text_of(text: "db password => \"hunter2\" ended\n", cap_bytes: 100)
    == Ran(
      text: "db password => \"[hidden]\" ended\n",
      cut: None,
      status: 0,
      ended_ms: 900,
    )
    as "a password is hidden"
  assert text_of(text: "plain text\n", cap_bytes: 100)
    == Ran(text: "plain text\n", cut: None, status: 0, ended_ms: 900)
    as "a text with no password is unchanged"

  // A text at the cap is whole; one byte over is cut and says so with the cap
  // and the size the text had.
  assert text_of(text: "12345678", cap_bytes: 8)
    == Ran(text: "12345678", cut: None, status: 0, ended_ms: 900)
    as "a text at the cap is not cut"
  assert text_of(text: "123456789", cap_bytes: 8)
    == Ran(
      text: "12345678",
      cut: Some(coverage_reading.Cut(cap_bytes: 8, size_bytes: 9)),
      status: 0,
      ended_ms: 900,
    )
    as "a text one byte over the cap is cut and says so"

  // A character of three bytes across the cap is dropped whole, so that the kept
  // text is valid; one that ends at the cap stays.
  assert text_of(text: "abc€def", cap_bytes: 5)
    == Ran(
      text: "abc",
      cut: Some(coverage_reading.Cut(cap_bytes: 5, size_bytes: 9)),
      status: 0,
      ended_ms: 900,
    )
    as "a character across the cap is dropped whole"
  assert text_of(text: "abc€def", cap_bytes: 6)
    == Ran(
      text: "abc€",
      cut: Some(coverage_reading.Cut(cap_bytes: 6, size_bytes: 9)),
      status: 0,
      ended_ms: 900,
    )
    as "a character that ends at the cap stays"

  // A password across the cap is hidden before the cut: the cut text holds none
  // of it, and the size the cut says is the size after the hiding.
  let across =
    text_of(text: "password => \"topsecretvalue1234\"", cap_bytes: 20)
  assert across
    == Ran(
      text: "password => \"[hidden",
      cut: Some(coverage_reading.Cut(cap_bytes: 20, size_bytes: 22)),
      status: 0,
      ended_ms: 900,
    )
    as "a password across the cap is hidden before the cut"

  // The status stays a number, whatever it is.
  list.each([0, 1, 2, 137], fn(status) {
    assert kept_outcome(output: <<"ok":utf8>>, status:, cap_bytes: 100)
      == Ran(text: "ok", cut: None, status:, ended_ms: 900)
      as "the status is kept as it came"
  })

  // Output that is not text is a failure.
  assert kept_outcome(output: <<0xff, 0xfe, 0x41>>, status: 0, cap_bytes: 100)
    == Failed(reason: "the output is not text")
    as "output that is not UTF-8 is a failure"
}

// ---------------------------------------------------------------------------
// R4: a property over event sequences

/// What a sequence draws: an intent that is made into an event when its turn
/// comes, from how many pages are there and what the runner is doing, so that
/// most answers carry the id the runner waits for and some carry another.
type Draw {
  Join
  Leave
  Tick
  KeyReply(key: Result(Key, coverage_reading.KeyRefused), stale: Bool)
  RunReply(
    result: Result(script.Finished, script.Failure),
    at_ms: Int,
    stale: Bool,
  )
  NotStarted(stale: Bool)
  Down(stale: Bool)
}

fn draw_generator() -> qcheck.Generator(Draw) {
  let key =
    qcheck.from_generators(
      qcheck.constant(Ok(dashboard_coverage_support.key_a())),
      [
        qcheck.constant(Ok(dashboard_coverage_support.key_b())),
        qcheck.constant(Ok(key_c())),
        qcheck.constant(Error(KeyRefused("no key"))),
      ],
    )
  let run =
    qcheck.from_generators(qcheck.constant(finished(text: "text", status: 0)), [
      qcheck.constant(finished(text: "text", status: 1)),
      qcheck.constant(Error(script.DeadlineReached(900_000))),
      qcheck.constant(Error(script.NotFound(path: "/x"))),
    ])
  qcheck.from_generators(qcheck.constant(Join), [
    qcheck.constant(Leave),
    qcheck.constant(Tick),
    qcheck.constant(Tick),
    qcheck.map2(key, qcheck.bool(), fn(key, stale) { KeyReply(key:, stale:) }),
    qcheck.map3(
      run,
      qcheck.bounded_int(from: 0, to: 10_000),
      qcheck.bool(),
      fn(result, at_ms, stale) { RunReply(result:, at_ms:, stale:) },
    ),
    qcheck.map(qcheck.bool(), fn(stale) { NotStarted(stale:) }),
    qcheck.map(qcheck.bool(), fn(stale) { Down(stale:) }),
  ])
}

/// Where a walk stands: the rule's state, the pages the model counts, and the
/// highest id the rule has handed out.
type Walk {
  Walk(state: State, pages: Int, last_id: Int)
}

/// The id of the activity, if it has one.
fn id_of(activity activity: Activity) -> Option(Int) {
  case activity {
    Idle -> None
    ReadingKey(id:) | Running(key: _, id:) -> Some(id)
  }
}

/// The event a draw is at this point, or none (a page leaves only where one is).
fn event_of(draw draw: Draw, walk walk: Walk) -> Result(Event, Nil) {
  let current = id_of(coverage_reading.activity(walk.state))
  let id = fn(stale) {
    case stale, current {
      True, Some(id) -> id + 100
      True, None -> 100
      False, Some(id) -> id
      False, None -> 0
    }
  }
  case draw {
    Join -> Ok(PageJoined(first: walk.pages == 0))
    Leave if walk.pages > 0 -> Ok(PageLeft(last: walk.pages == 1))
    Leave -> Error(Nil)
    Tick -> Ok(Ticked)
    KeyReply(key:, stale:) -> Ok(KeyRead(id: id(stale), key:))
    RunReply(result:, at_ms:, stale:) ->
      Ok(RunEnded(id: id(stale), result:, at_ms:))
    NotStarted(stale:) ->
      Ok(WorkerNotStarted(id: id(stale), reason: "supervisor not running"))
    Down(stale:) -> Ok(WorkerDown(id: id(stale), reason: "killed"))
  }
}

/// Whether the event answers what the runner is doing now: a key reply a read,
/// a run's end a run, a worker's start failure or end either.
fn answers(event event: Event, activity activity: Activity) -> Bool {
  case event, activity {
    KeyRead(id:, key: _), ReadingKey(id: waited) -> id == waited
    RunEnded(id:, result: _, at_ms: _), Running(key: _, id: waited) ->
      id == waited
    WorkerNotStarted(id:, reason: _), ReadingKey(id: waited)
    | WorkerNotStarted(id:, reason: _), Running(key: _, id: waited)
    | WorkerDown(id:, reason: _), ReadingKey(id: waited)
    | WorkerDown(id:, reason: _), Running(key: _, id: waited)
    -> id == waited
    _, _ -> False
  }
}

/// Whether the event is one that carries an id.
fn carries_an_id(event event: Event) -> Bool {
  case event {
    KeyRead(..) | RunEnded(..) | WorkerNotStarted(..) | WorkerDown(..) -> True
    PageJoined(..) | PageLeft(..) | Ticked -> False
  }
}

fn kept_key(held held: Held) -> Option(Key) {
  option.map(held.kept, fn(kept) { kept.key })
}

fn step(walk walk: Walk, draw draw: Draw) -> Walk {
  case event_of(draw:, walk:) {
    Error(Nil) -> walk
    Ok(event) -> {
      let before = walk.state
      let activity_before = coverage_reading.activity(before)
      let held_before = coverage_reading.held(before)
      let #(after, effects) = coverage_reading.rule(before, event)
      let pages = case event {
        PageJoined(..) -> walk.pages + 1
        PageLeft(..) -> walk.pages - 1
        _ -> walk.pages
      }

      // An answer of an id that is not the one waited for changes nothing.
      case carries_an_id(event) && !answers(event:, activity: activity_before) {
        True -> {
          assert effects == [] as "a stale answer has an effect"
          assert after == before as "a stale answer changed the state"
        }
        False -> Nil
      }

      // A run or a read starts from an idle runner, or from a key reply of the
      // read that waits, and the activity after is the one that was asked for.
      let started_reads =
        list.filter_map(effects, fn(effect) {
          case effect {
            ReadKey(id:) -> Ok(id)
            _ -> Error(Nil)
          }
        })
      let started_runs =
        list.filter_map(effects, fn(effect) {
          case effect {
            StartRun(key:, id:) -> Ok(#(key, id))
            _ -> Error(Nil)
          }
        })
      assert list.length(started_reads) + list.length(started_runs) <= 1
        as "one input started a read and a run, or two"
      case started_reads {
        [id] -> {
          assert activity_before == Idle as "a read started while busy"
          assert pages > 0 as "a read started with no page"
          assert coverage_reading.activity(after) == ReadingKey(id:)
          assert id > walk.last_id as "an id was handed out twice"
        }
        _ -> Nil
      }
      case started_runs {
        [#(key, id)] -> {
          let assert KeyRead(id: replied, key: Ok(read)) = event
            as "a run started from something other than a key reply"
          assert activity_before == ReadingKey(id: replied)
            as "a run started from a reply that was not waited for"
          assert read == key
            as "a run started for another key than the one read"
          assert pages > 0 as "a run started with no page there"
          assert kept_key(held_before) != Some(key)
            as "a run started for the kept key"
          assert coverage_reading.activity(after) == Running(key:, id:)
          assert id > walk.last_id as "an id was handed out twice"
        }
        _ -> Nil
      }

      // The kept outcome changes only when a run that is going on ends or fails.
      let may_keep = case event, activity_before {
        RunEnded(..), Running(..)
        | WorkerNotStarted(..), Running(..)
        | WorkerDown(..), Running(..)
        -> answers(event:, activity: activity_before)
        _, _ -> False
      }
      case may_keep {
        True -> Nil
        False -> {
          assert coverage_reading.held(after).kept == held_before.kept
            as "the kept outcome changed without the end of a run"
        }
      }

      let last_id =
        list.fold(
          list.append(started_reads, list.map(started_runs, fn(run) { run.1 })),
          walk.last_id,
          fn(highest, id) {
            case id > highest {
              True -> id
              False -> highest
            }
          },
        )
      Walk(state: after, pages:, last_id:)
    }
  }
}

pub fn for_any_event_sequence_the_rule_starts_a_read_or_a_run_only_when_idle_and_a_run_only_from_a_current_key_reply_of_a_page_that_is_there_and_never_for_the_kept_key_test() -> Nil {
  use <- owned_test.run(60_000)
  use draws <- qcheck.given(qcheck.list_from(draw_generator()))
  let _walked =
    list.fold(
      draws,
      Walk(state: fresh(), pages: 0, last_id: -1),
      fn(walk, draw) { step(walk:, draw:) },
    )
  Nil
}

// ---------------------------------------------------------------------------
// R5: the rule is pure

const rule_path = "dev/tools/dashboard/coverage_reading.gleam"

pub fn the_coverage_reading_rule_imports_no_process_otp_clock_or_logging_module_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(project_file) = simplifile.read("gleam.toml")
    as "gleam.toml could not be read"
  let allowed = purity.allowed(project_file)
  let file = SourceFile(path: rule_path, text: source.read(rule_path))

  // The rule breaks no line of the purity rule, which reads `src/` only.
  assert purity.breaches(file, allowed) == []
    as "the coverage rule imports a process, OTP, database or logging module"

  // Its text names no clock, no external and no process handle (CLAUDE.md: no
  // type a rule takes or returns holds one).
  list.each(["import gleam/time", "import birl", "@external"], fn(word) {
    assert !string.contains(file.text, word)
      as { "the coverage rule holds " <> word }
  })
  list.each(["Pid", "Monitor", "Subject"], fn(name) {
    assert !string.contains(file.text, name)
      as { "the coverage rule names " <> name <> ", a process's handle" }
  })

  // The harness can fail: the same text with a process import is a breach.
  let with_effect =
    SourceFile(..file, text: file.text <> "\nimport gleam/erlang/process\n")
  assert list.length(purity.breaches(with_effect, allowed)) == 1
    as "the check does not see a process import in the coverage rule"
}
