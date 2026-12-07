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
//// developer's Mac and changes no page text; a run is kept under the key read
//// before it, so a checkout that changes while the tool compiles is measured
//// under the older key until the next tick reads the new key and runs again,
//// and one that changes and changes back stays kept so until a restart; the
//// whole output is collected before the text is cut at the cap, so the cap
//// limits what is kept, not what is read; a password in a form `redaction` does
//// not hide would be kept; the status is raw (0, 1, 2 and 137 are numbers
//// here), its words and the age are the Coverage page's.

import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/dashboard/redaction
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

/// What the event does to the state, and what is carried out. An answer of an
/// id other than the one the runner waits for changes nothing.
pub fn rule(state state: State, event event: Event) -> #(State, List(Effect)) {
  case event {
    PageJoined(first:) -> page_joined(state:, first:)
    PageLeft(last: True) -> #(State(..state, page: False), [])
    PageLeft(last: False) -> #(state, [])
    Ticked ->
      case state.activity, state.page {
        Idle, True -> start_read(state:)
        _, _ -> #(state, [])
      }
    KeyRead(id:, key:) ->
      case state.activity {
        ReadingKey(id: waited) if waited == id -> key_read(state:, key:)
        _ -> #(state, [])
      }
    RunEnded(id:, result:, at_ms:) ->
      case state.activity {
        Running(key:, id: waited) if waited == id ->
          keep(state:, key:, outcome: outcome_of(state:, result:, at_ms:))
        _ -> #(state, [])
      }
    WorkerNotStarted(id:, reason:) ->
      worker_ended(
        state:,
        id:,
        reason: "the coverage worker was not started: " <> reason,
      )
    WorkerDown(id:, reason:) ->
      worker_ended(
        state:,
        id:,
        reason: "the coverage worker ended before it answered: " <> reason,
      )
  }
}

/// The state and effects after a change: every page is told what is held when
/// the change made it differ from `before`.
fn settle(
  before before: State,
  after after: State,
  effects effects: List(Effect),
) -> #(State, List(Effect)) {
  case held(state: before) == held(state: after) {
    True -> #(after, effects)
    False -> #(after, list.append(effects, [Publish]))
  }
}

/// A read of the key, under the next id.
fn start_read(state state: State) -> #(State, List(Effect)) {
  let id = state.next_id
  #(State(..state, activity: ReadingKey(id:), next_id: id + 1), [ReadKey(id:)])
}

/// A page joins: it is handed what is held, and the first page, when nothing is
/// going on, starts a read.
fn page_joined(
  state state: State,
  first first: Bool,
) -> #(State, List(Effect)) {
  let there = State(..state, page: True)
  case first, there.activity {
    True, Idle -> {
      let #(reading, effects) = start_read(state: there)
      #(reading, list.append(effects, [HandHeld]))
    }
    _, _ -> #(there, [HandHeld])
  }
}

/// The key the read waited for came: a read that worked clears the note, and a
/// run starts when a page is there and the key is not the kept run's.
fn key_read(
  state state: State,
  key key: Result(Key, KeyRefused),
) -> #(State, List(Effect)) {
  let idle = State(..state, activity: Idle)
  case key {
    Error(KeyRefused(reason:)) ->
      settle(
        before: state,
        after: State(..idle, note: Some(reason)),
        effects: [],
      )
    Ok(key) -> {
      let kept_key = option.map(state.kept, fn(kept) { kept.key })
      let cleared = State(..idle, note: None)
      case state.page && kept_key != Some(key) {
        True -> {
          let id = state.next_id
          settle(
            before: state,
            after: State(
              ..cleared,
              activity: Running(key:, id:),
              next_id: id + 1,
            ),
            effects: [StartRun(key:, id:)],
          )
        }
        False -> settle(before: state, after: cleared, effects: [])
      }
    }
  }
}

/// The run of `key` ended: what it came to is kept, and nothing is going on.
fn keep(
  state state: State,
  key key: Key,
  outcome outcome: Outcome,
) -> #(State, List(Effect)) {
  settle(
    before: state,
    after: State(..state, activity: Idle, kept: Some(Kept(key:, outcome:))),
    effects: [],
  )
}

/// A worker did not start or ended before it answered: a read is a note, a run
/// is a failure kept for its key.
fn worker_ended(
  state state: State,
  id id: Int,
  reason reason: String,
) -> #(State, List(Effect)) {
  case state.activity {
    ReadingKey(id: waited) if waited == id ->
      settle(
        before: state,
        after: State(..state, activity: Idle, note: Some(reason)),
        effects: [],
      )
    Running(key:, id: waited) if waited == id ->
      keep(state:, key:, outcome: Failed(reason:))
    _ -> #(state, [])
  }
}

/// How a run came to an end: its text with passwords hidden and cut at the cap,
/// its raw status and `at_ms`, or why it gave none.
fn outcome_of(
  state state: State,
  result result: Result(script.Finished, script.Failure),
  at_ms at_ms: Int,
) -> Outcome {
  case result {
    Error(failure) ->
      Failed(reason: script.describe_failure(
        failure:,
        script: "the coverage run",
      ))
    Ok(script.Finished(output:, status:)) ->
      case bit_array.to_string(output) {
        Error(Nil) -> Failed(reason: "the output is not text")
        Ok(text) -> {
          let #(text, cut) =
            cut_at(
              text: redaction.hide_passwords(text),
              cap_bytes: state.cap_bytes,
            )
          Ran(text:, cut:, status:, ended_ms: at_ms)
        }
      }
  }
}

/// The text up to `cap_bytes` bytes, less the bytes of a character the cap falls
/// across, and the cut when the text was longer.
fn cut_at(
  text text: String,
  cap_bytes cap_bytes: Int,
) -> #(String, Option(Cut)) {
  let bytes = <<text:utf8>>
  let size_bytes = bit_array.byte_size(bytes)
  case size_bytes <= cap_bytes {
    True -> #(text, None)
    False -> #(
      prefix_of(bytes:, length: cap_bytes),
      Some(Cut(cap_bytes:, size_bytes:)),
    )
  }
}

/// The longest start of `bytes`, no longer than `length`, that is whole
/// characters.
fn prefix_of(bytes bytes: BitArray, length length: Int) -> String {
  case length <= 0 {
    True -> ""
    False ->
      case
        bit_array.slice(bytes, 0, length) |> result.try(bit_array.to_string)
      {
        Ok(text) -> text
        Error(Nil) -> prefix_of(bytes:, length: length - 1)
      }
  }
}

/// The key a run of `coverage.sh key` printed, or why it gave none.
pub fn key_from(
  result result: Result(script.Finished, script.Failure),
) -> Result(Key, KeyRefused) {
  case result {
    Error(failure) ->
      Error(
        KeyRefused(reason: script.describe_failure(
          failure:,
          script: "the key script",
        )),
      )
    Ok(script.Finished(output:, status:)) ->
      case bit_array.to_string(output) {
        Error(Nil) ->
          Error(KeyRefused(reason: "the key script's output is not text"))
        Ok(text) ->
          case status {
            0 -> read_key_line(text:)
            _ -> Error(KeyRefused(reason: exit_reason(text:, status:)))
          }
      }
  }
}

/// The key script ended with a status other than 0: the status, and the first
/// line of what it printed, when it printed one.
fn exit_reason(text text: String, status status: Int) -> String {
  let stated = "the key script exited with status " <> int.to_string(status)
  case string.split(string.trim(text), "\n") {
    [first, ..] if first != "" ->
      stated <> ": " <> redaction.hide_passwords(string.trim(first))
    _ -> stated
  }
}

/// The key of the first line that reads `commit=COMMIT changes=none` or
/// `changes=HASH`.
fn read_key_line(text text: String) -> Result(Key, KeyRefused) {
  case list.find(string.split(text, "\n"), string.starts_with(_, "commit=")) {
    Error(Nil) ->
      Error(KeyRefused(reason: "the key script printed no key line"))
    Ok(line) -> {
      let commit = field_of(line:, name: "commit")
      case is_a_commit(commit) {
        False ->
          Error(KeyRefused(
            reason: "the key line's commit is not 40 hex digits: " <> commit,
          ))
        True ->
          case field_of(line:, name: "changes") {
            "" ->
              Error(KeyRefused(
                reason: "the key line has no value after changes=",
              ))
            "none" -> Ok(Key(commit:, changes: None))
            hash -> Ok(Key(commit:, changes: Some(hash)))
          }
      }
    }
  }
}

/// The value after `name=` in a line of words, empty when there is none.
fn field_of(line line: String, name name: String) -> String {
  string.split(line, " ")
  |> list.find_map(fn(word) {
    case string.split_once(word, "=") {
      Ok(#(found, value)) if found == name -> Ok(string.trim(value))
      _ -> Error(Nil)
    }
  })
  |> result.unwrap("")
}

/// Whether the text is git's name of a commit: 40 lower-case hex digits.
fn is_a_commit(text text: String) -> Bool {
  string.length(text) == 40
  && list.all(string.to_graphemes(text), fn(digit) {
    string.contains("0123456789abcdef", digit)
  })
}
