//// The collector's rule for one row of the bot: what the row's worker has told it and the
//// one ending it decides. Events come in, the next state and the effects to carry out come
//// out; the shell (`bots/row_run`) holds the processes, the clock and the file, and this
//// module imports none of them.
////
//// ```
//// Told(Heard) ──▶ Running ─ Reported / TimeUp ──▶ Stopping(verdict) ─ WorkerDown ──▶ Done
////                    │        effect: StopWorker                       effect: Publish(verdict)
////                    └─ WorkerDown (no report) ───────────────────────▶ Done
////                                                effect: Publish(NoFile(reason))
//// ```
////
//// - The first of a report and the deadline decides; every later event is dropped.
//// - The verdict is published only after the worker's `WorkerDown`, so no worker of the row
////   is alive when a file is written and nothing of it reaches the next row.
//// - A report counts the frames its bot read. A count that differs from the frames heard
////   (`Told`) is a row with no file, since the numbers of the frames heard would be wrong.
//// - A deadline publishes the numbers of the frames heard before it, with the stop
////   `row time limit <N> ms`; a report is not waited for.
//// - A worker that goes down with no report publishes no file and says why.
//// - A plan that ends short of the route's last checkpoint is written as a stop with the
////   checkpoint count (`bot_measure.ended` gives `NotLanded` there). The words of an ending
////   that are no client text, and the guard on the frame count, are this module's own
////   choices, not the client's.

import bots/bot_measure.{type Measured}
import bots/quest_plan
import bots/socket_failure
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/option.{type Option}

/// What the worker has heard since its last `Told`: the frames the server wrote and the
/// bot's whole current list of quests set aside.
pub type Heard {
  Heard(frames: List(Frame), aside: List(quest_plan.Aside))
}

/// How the worker's bot ended, sent once and last. `frames_read` is the count of frames the
/// bot read over the whole row, which the collector holds against the frames it was told.
pub type Report {
  /// The plan played to its end: the stop that ended it, in words (none for a plan that
  /// finished), and the quests it set aside.
  Played(
    stopped: Option(String),
    aside: List(quest_plan.Aside),
    frames_read: Int,
  )
  /// A run that could not go on and is no stop: `words` is `stuck at ` and the step's
  /// words (`tutorial_bot.describe_stuck`).
  Stuck(words: String, frames_read: Int)
  /// The bot's socket failed in one of the typed ways, which end the row.
  Failed(failure: socket_failure.Failure)
}

/// What the collector hears: the worker's batches and its report, the worker's end (the
/// reason in `runtime.describe_exit`'s words) and the deadline.
pub type Event {
  Told(Heard)
  Reported(Report)
  WorkerDown(reason: String)
  TimeUp
}

/// What the collector will publish for the row.
pub type Verdict {
  /// A whole line: the stop in words (none for a finished plan), every frame heard in the
  /// order heard, and the quests set aside.
  Write(
    stopped: Option(String),
    frames: List(Frame),
    aside: List(quest_plan.Aside),
  )
  /// No file; `words` say why.
  NoFile(words: String)
}

/// What the shell carries out, in order.
pub type Effect {
  /// End the worker, whatever it is doing; its `WorkerDown` follows.
  StopWorker
  /// Write the verdict.
  Publish(Verdict)
}

/// Where a row is: running (with the limit it was given and what it has heard), stopping
/// (the verdict decided, the worker's end awaited) or done. The frames held are the batches
/// heard, newest first, so a batch costs no copy of the earlier ones.
pub opaque type State {
  Running(
    limit_ms: Int,
    batches: List(List(Frame)),
    count: Int,
    aside: List(quest_plan.Aside),
  )
  Stopping(verdict: Verdict)
  Done
}

/// A row that has heard nothing, with its time limit in milliseconds.
pub fn start(limit_ms _limit_ms: Int) -> State {
  panic as "not written: the shape is under review"
}

/// The next state and the effects for one event. Every case is in the table of the module's
/// tests: a report while running (`StopWorker`; a frame count that differs is `NoFile`),
/// `TimeUp` (`StopWorker`, then the stop `row time limit <N> ms`), `WorkerDown` while
/// running (`Publish(NoFile)`, no `StopWorker`), `WorkerDown` while stopping (`Publish` of
/// the decided verdict), and anything after that (unchanged, no effect).
pub fn step(state: State, _event: Event) -> #(State, List(Effect)) {
  case state {
    Running(..) | Stopping(..) | Done ->
      panic as "not written: the shape is under review"
  }
}

/// The row's `Measured` for a verdict, or an error for `NoFile`. The words of the stop and of
/// each aside reason go through `cleaned`; a plan with no stop that ended short of the
/// route's last checkpoint (`bot_measure.NotLanded`) is the stop that names the checkpoint
/// count and the route's length. `stood_in` says which quests the server credited itself.
pub fn measured(
  row _row: bot_measure.Row,
  stood_in _stood_in: fn(Int) -> Bool,
  verdict _verdict: Verdict,
) -> Result(Measured, Nil) {
  panic as "not written: the shape is under review"
}

/// A socket failure as the row's ending, in words: each of the five variants names what the
/// socket was doing and why it failed.
pub fn describe_failure(_failure: socket_failure.Failure) -> String {
  panic as "not written: the shape is under review"
}

/// The words with each tab, newline and ` | ` (the separators of a baseline line) replaced
/// by one space, so `bot_measure.baseline_line` accepts them.
pub fn cleaned(_words: String) -> String {
  panic as "not written: the shape is under review"
}
