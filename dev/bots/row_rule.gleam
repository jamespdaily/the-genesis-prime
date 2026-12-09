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
//// - The worker is the only sender through the callback that tells the collector what the bot
////   hears, so its messages and its `WorkerDown` come from one process and reach the
////   collector in the order sent; the rule relies on that order.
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
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/string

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
pub fn start(limit_ms limit_ms: Int) -> State {
  Running(limit_ms:, batches: [], count: 0, aside: [])
}

/// The next state and the effects for one event. Every case is in the table of the module's
/// tests: a report while running (`StopWorker`; a frame count that differs is `NoFile`),
/// `TimeUp` (`StopWorker`, then the stop `row time limit <N> ms`), `WorkerDown` while
/// running (`Publish(NoFile)`, no `StopWorker`), `WorkerDown` while stopping (`Publish` of
/// the decided verdict), and anything after that (unchanged, no effect).
pub fn step(state: State, event: Event) -> #(State, List(Effect)) {
  case state {
    Running(limit_ms:, batches:, count:, aside:) ->
      case event {
        Told(Heard(frames:, aside: told)) -> #(
          Running(
            limit_ms:,
            batches: [frames, ..batches],
            count: count + list.length(frames),
            aside: told,
          ),
          [],
        )
        Reported(report) -> #(
          Stopping(verdict: reported(report:, batches:, count:, aside:)),
          [StopWorker],
        )
        TimeUp -> #(
          Stopping(verdict: Write(
            stopped: Some("row time limit " <> int.to_string(limit_ms) <> " ms"),
            frames: heard(batches:),
            aside:,
          )),
          [StopWorker],
        )
        WorkerDown(reason:) -> #(Done, [
          Publish(NoFile(
            words: "the row worker ended with "
            <> reason
            <> " and sent no report",
          )),
        ])
      }
    Stopping(verdict:) ->
      case event {
        WorkerDown(..) -> #(Done, [Publish(verdict)])
        Told(_) | Reported(_) | TimeUp -> #(state, [])
      }
    Done -> #(state, [])
  }
}

/// The frames heard, in the order heard, from the batches held newest first.
fn heard(batches batches: List(List(Frame))) -> List(Frame) {
  list.reverse(batches) |> list.flatten
}

/// The verdict of a report: the frames and the last aside list heard, the report's own words
/// and aside list where it has them. A bot that read another number of frames than the collector
/// heard is no file.
fn reported(
  report report: Report,
  batches batches: List(List(Frame)),
  count count: Int,
  aside aside: List(quest_plan.Aside),
) -> Verdict {
  let frames = heard(batches:)
  case report {
    Played(stopped:, aside: played_aside, frames_read:) ->
      counted(
        heard: count,
        read: frames_read,
        verdict: Write(stopped:, frames:, aside: played_aside),
      )
    Stuck(words:, frames_read:) ->
      counted(
        heard: count,
        read: frames_read,
        verdict: Write(stopped: Some(words), frames:, aside:),
      )
    Failed(failure:) ->
      Write(stopped: Some(describe_failure(failure)), frames:, aside:)
  }
}

/// The verdict when the bot read as many frames as were heard, else no file that names both
/// counts.
fn counted(
  heard heard: Int,
  read read: Int,
  verdict verdict: Verdict,
) -> Verdict {
  case read == heard {
    True -> verdict
    False ->
      NoFile(
        words: "frames read by the bot: "
        <> int.to_string(read)
        <> ", frames heard by the collector: "
        <> int.to_string(heard),
      )
  }
}

/// Why a verdict has no measure: it is `NoFile`, and these are its words.
pub type Withheld {
  Withheld(words: String)
}

/// The row's `Measured` for a verdict, or the words of `NoFile`. The words of the stop and of
/// each aside reason go through `cleaned`; a plan with no stop that ended short of the
/// route's last checkpoint (`bot_measure.NotLanded`) is the stop that names the checkpoint
/// count and the route's length. `stood_in` says which quests the server credited itself.
pub fn measured(
  row row: bot_measure.Row,
  stood_in stood_in: fn(Int) -> Bool,
  verdict verdict: Verdict,
) -> Result(Measured, Withheld) {
  case verdict {
    NoFile(words:) -> Error(Withheld(words:))
    Write(stopped:, frames:, aside:) -> {
      let reached = bot_measure.reached(faction_id: row.faction_id, frames:)
      let ended = case
        bot_measure.ended(
          faction_id: row.faction_id,
          reached:,
          stopped: option.map(stopped, cleaned),
        )
      {
        Ok(ended) -> ended
        Error(bot_measure.NotLanded(reached:, of:)) ->
          bot_measure.Stopped(
            reason: "the plan ended after "
            <> int.to_string(reached)
            <> " of "
            <> int.to_string(of)
            <> " checkpoints",
          )
      }
      let finishes = bot_measure.finished_after_landing(frames:, stood_in:)
      Ok(bot_measure.Measured(
        key: row.key,
        route: bot_measure.route_name(faction_id: row.faction_id),
        reached:,
        ended:,
        level: bot_measure.level_reached(frames:),
        last_quest: bot_measure.last_quest(frames:),
        after_landing: finishes.played,
        stood_in: finishes.stood_in,
        set_aside: list.map(aside, fn(aside) {
          quest_plan.Aside(..aside, reason: cleaned(aside.reason))
        }),
      ))
    }
  }
}

/// A socket failure as the row's ending, in words: each of the five variants names what the
/// socket was doing and why it failed.
pub fn describe_failure(failure: socket_failure.Failure) -> String {
  case failure {
    socket_failure.ConnectFailed(port:, reason:) ->
      "connect to port " <> int.to_string(port) <> " failed: " <> reason
    socket_failure.Closed(during:, reason:) ->
      "connection closed while waiting for " <> during <> ": " <> reason
    socket_failure.SendFailed(during:, reason:) ->
      "send failed during " <> during <> ": " <> reason
    socket_failure.Silent(waiting_for:, wait_ms:) ->
      "no word from the server in "
      <> int.to_string(wait_ms)
      <> " ms while waiting for "
      <> waiting_for
    socket_failure.Refused(during:, frames_seen:) ->
      "refused by the server during "
      <> during
      <> " after "
      <> int.to_string(frames_seen)
      <> " frames"
  }
}

/// The words as `bot_measure.baseline_line` accepts them, whatever the server wrote: each tab and
/// newline is a space, each ` | ` (the separator of the entries) is one space, repeated until
/// none is left, and a last ` |` is dropped. The result holds no tab, no newline and no ` | `
/// and does not end in ` |`; a bar alone is kept. The verdict keeps the words as they came.
pub fn cleaned(words: String) -> String {
  let one_line =
    words
    |> string.replace(each: "\t", with: " ")
    |> string.replace(each: "\n", with: " ")
  let spaced = without_separators(one_line)
  case string.ends_with(spaced, " |") {
    True -> string.drop_end(spaced, up_to: 2)
    False -> spaced
  }
}

/// The words with every ` | ` replaced by one space, again until none is left: a pass can leave
/// a new one (`a | | b`).
fn without_separators(words: String) -> String {
  case string.contains(words, " | ") {
    True -> without_separators(string.replace(words, each: " | ", with: " "))
    False -> words
  }
}
