//// The rule of the coverage runner: what it reads and runs, and what its pages
//// are handed. A pure function: a state and an event in, a new state and the
//// effects to carry out in order out; the runner's process carries them out
//// and decides nothing.
////
//// ```text
//// Idle ──page joins / tick──► ReadingKey(id) ──key, not yet run──► Running(key, id) ──ends──► Idle
////   ▲                              │ key kept, no page, or a read that failed                     │
////   └──────────────────────────────┴───────────────────────────────────────────────────────────────┘
//// ```
////
//// - One activity at a time. A tick, or a page that joins, while a key is read
////   or a run is in flight starts nothing. Each read and each run has an id
////   from one counter, and an answer of any other id changes nothing.
//// - The kept outcome is the last run attempted, by its key: its text, its raw
////   status and the time it ended, or why it failed. The same key starts no
////   second run (a failure is kept too); a key that follows another key's run
////   runs again, and so does the first read after a restart, which keeps nothing.
//// - A run starts only for a key read while a page is there: a key that comes
////   after the last page left starts none, and the next page reads again. A run
////   that is going on when the last page leaves goes on and is kept for the next.
//// - The text is hidden of passwords once, when the run ends, then cut at the cap
////   on a character boundary with the cut said. Output that is not text, a run
////   that did not finish and a worker that did not start or ended are failures
////   kept for the key.
//// - A page is handed what is held (what runs, the kept outcome, the last note)
////   when it joins, and every page is handed it when it changes.
////
//// Gaps: a run starts only while a page is open, so the first open after a new
//// commit waits for a run of unmeasured length; a restart of the runner or the
//// dashboard keeps nothing, and the tool runs again, which costs minutes on the
//// developer's Mac and changes no page text; the text is cut at the cap, and a
//// password in a form `redaction` does not hide would be kept; the status is raw
//// (0, 1, 2 and 137 are numbers here), its words and the age are the Coverage
//// page's.

import gleam/erlang/process
import gleam/option.{type Option, None, Some}
import tools/dashboard/script

/// What a checkout is: its commit and the hash of its tracked changes, `None`
/// when no tracked file differs from the commit (`coverage.sh key`).
pub type Key {
  Key(commit: String, changes: Option(String))
}

/// Where a text was cut: the cap, and the size the text had after its passwords
/// were hidden, both in bytes.
pub type Cut {
  Cut(cap_bytes: Int, size_bytes: Int)
}

/// How a run of a key ended: its text (hidden of passwords, and cut when it
/// passed the cap), the status the script exited with and when it ended, or why
/// it gave none.
pub type Outcome {
  Ran(text: String, cut: Option(Cut), status: Int, ended_ms: Int)
  Failed(reason: String)
}

/// The last run attempted, and the key it was for.
pub type Kept {
  Kept(key: Key, outcome: Outcome)
}

/// What a page is handed: the key that runs now, the kept outcome, and the last
/// reason a key could not be read or a worker could not be started.
pub type Held {
  Held(running: Option(Key), kept: Option(Kept), note: Option(String))
}

/// What the runner is doing: nothing, reading the checkout's key, or running
/// the tool for a key.
pub type Activity {
  Idle
  ReadingKey(id: Int)
  Running(key: Key, id: Int)
}

/// Why the checkout's key could not be read, in words.
pub type KeyRefused {
  KeyRefused(reason: String)
}

/// What the runner is told.
pub type Event {
  PageJoined(first: Bool)
  PageLeft(last: Bool)
  Ticked
  KeyRead(id: Int, key: Result(Key, KeyRefused))
  RunEnded(id: Int, result: Result(script.Finished, script.Failure), at_ms: Int)
  WorkerNotStarted(id: Int, reason: String)
  WorkerDown(id: Int, reason: String)
}

/// What the runner carries out, in order: read the key under this id, start the
/// run of this key under this id, tell every page what is held, tell the page
/// that joined what is held.
pub type Effect {
  ReadKey(id: Int)
  StartRun(key: Key, id: Int)
  Publish
  HandHeld
}

pub opaque type State {
  State(
    cap_bytes: Int,
    activity: Activity,
    kept: Option(Kept),
    note: Option(String),
    page: Bool,
    next_id: Int,
  )
}

/// A runner that has read and run nothing, with no page; the text of a run is
/// cut at `cap_bytes`.
pub fn new(cap_bytes cap_bytes: Int) -> State {
  State(
    cap_bytes:,
    activity: Idle,
    kept: None,
    note: None,
    page: False,
    next_id: 0,
  )
}

/// What the runner is doing.
pub fn activity(state state: State) -> Activity {
  state.activity
}

/// What a page is handed now.
pub fn held(state state: State) -> Held {
  Held(
    running: case state.activity {
      Running(key:, id: _) -> Some(key)
      Idle | ReadingKey(id: _) -> None
    },
    kept: state.kept,
    note: state.note,
  )
}

/// What the event does to the state, and what is carried out.
pub fn rule(
  state _state: State,
  event _event: Event,
) -> #(State, List(Effect)) {
  let _stub_breach = process.self()
  panic as "the coverage rule is not built"
}

/// The key a run of `coverage.sh key` printed, or why it gave none.
pub fn key_from(
  result _result: Result(script.Finished, script.Failure),
) -> Result(Key, KeyRefused) {
  panic as "the key line is not read"
}
