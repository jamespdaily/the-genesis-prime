//// Runs one row of the bot: one worker plays it and one collector, the calling process,
//// decides its ending and writes `DIR/rows/<key>.tsv` whole or not at all. The decisions are
//// `bots/row_rule`'s; this shell starts the worker, takes what reaches it as that rule's
//// events, carries out its effects in order and decides nothing. The worker and the
//// collector's wait are `bots/bot_worker`'s.
////
//// ```
////                       Subject(Event), one per row
//// worker ── Told(Heard) ... Told(Heard) ── Reported(Report) ─▶ exits        collector (caller)
//// (unlinked, monitored                                                       ├ row_rule.step(state, event)
////  by the caller in the                              ProcessDown ──────────▶ │   -> #(state, effects)
////  call that starts it,                                                      └ carries the effects out in order
////  one per row)                                      kill ◀── StopWorker
//// ```
////
//// - `run` first deletes an older `rows/<key>.tsv`, so a row that ends in no file leaves none
////   for a reader to take as this run's.
//// - The worker runs `work` and sends what the bot hears (`Told`), then one report: the
////   play's end, a run that is stuck, or a typed socket failure. A bug in the bot ends the
////   worker with no report and its reason kept (`bot_worker.guarded`).
//// - A passed deadline: `StopWorker`, wait for the worker's `ProcessDown`, then write the stop
////   `row time limit <N> ms` with the numbers of the frames heard before the decision. A
////   report that comes after the decision is dropped.
//// - A dead worker with no report: no file, the reason in `NotWritten`; the tool that runs
////   the rows ends non-zero after its last one.
//// - Every ending is written after the worker's `ProcessDown`, so one worker of the row lives
////   at a time and nothing of the row is left in the caller's mailbox.
//// - The file is written to `<key>.tsv.tmp` and renamed onto `<key>.tsv` (`look_file.write`),
////   so a reader sees nothing or one whole line.
////
//// The one real-clock call is the library's own receive (`real`); tests give a `Hooks` of
//// their own.

import bots/bot_measure.{type Measured}
import bots/bot_worker
import bots/quest_plan
import bots/route_bot/stops
import bots/row_rule.{type Event, type State, type Verdict}
import bots/tutorial_bot
import filepath
import genesis_prime/platform/health/look_file
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/erlang/process.{type Selector, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import simplifile

/// How long a receive may wait.
pub type Wait {
  /// At most this many milliseconds; 0 looks once.
  Within(ms: Int)
  Forever
}

/// The two things the collector reads from outside: the monotonic clock in milliseconds and
/// a receive on the row's selector.
pub type Hooks {
  Hooks(
    now_ms: fn() -> Int,
    receive: fn(Selector(Event), Wait) -> Result(Event, Nil),
  )
}

/// The hooks of a real row: `runtime.monotonic_ms` and the library's `selector_receive`
/// and `selector_receive_forever`.
pub fn real() -> Hooks {
  Hooks(now_ms: runtime.monotonic_ms, receive: fn(selector, wait) {
    let wait = case wait {
      Within(ms:) -> Some(ms)
      Forever -> None
    }
    bot_worker.received(selector, wait)
  })
}

/// What a row's worker runs: it is given the function that tells the collector what the bot
/// heard (new frames, the whole current aside list), and returns the play's end or the run
/// that is stuck. A typed socket failure it raises is the row's ending, and any other
/// exception ends the worker with no report. The worker must be the only process that calls
/// the function, so that what it tells and its end reach the collector in the order sent.
pub type Work =
  fn(fn(List(Frame), List(quest_plan.Aside)) -> Nil) ->
    Result(tutorial_bot.Played, tutorial_bot.Stuck)

/// How a row ended: the path of the whole file written and the numbers in it, or why there
/// is no file.
pub type Outcome {
  Wrote(path: String, measured: Measured, frames_heard: Int)
  NotWritten(words: String)
}

/// Plays one row. `limit_ms` is the row's time limit on the clock of `hooks`; `stood_in` says
/// which quests the server credits itself; `dir` holds the `rows` folder. A limit of 0 or less
/// starts no worker and writes no file: its deadline is already past, so the rule would stop
/// the row at once as `row time limit <N> ms`, as if the row had run out of its time. Returns
/// only after the worker is dead and the file, if any, is written.
pub fn run(
  row row: bot_measure.Row,
  stood_in stood_in: fn(Int) -> Bool,
  limit_ms limit_ms: Int,
  dir dir: String,
  work work: Work,
  hooks hooks: Hooks,
) -> Outcome {
  case clear_older(dir:, key: row.key) {
    Error(error) ->
      NotWritten(
        words: "the older file of the row cannot be removed: "
        <> simplifile.describe_error(error),
      )
    Ok(Nil) if limit_ms <= 0 ->
      NotWritten(
        words: "the row time limit must be above 0 ms and is "
        <> int.to_string(limit_ms)
        <> " ms: no worker started",
      )
    Ok(Nil) -> {
      let started = hooks.now_ms()
      let events = process.new_subject()
      let #(worker, monitor) =
        bot_worker.spawn_monitored(fn() { play(events:, work:) })
      let selector =
        process.new_selector()
        |> process.select(events)
        |> process.select_specific_monitor(monitor, fn(down) {
          row_rule.WorkerDown(
            reason: runtime.describe_exit(runtime.down_reason(down)),
          )
        })
      let verdict =
        bot_worker.collect(
          collector: bot_worker.Collector(
            worker:,
            deadline: started + limit_ms,
            now_ms: hooks.now_ms,
            receive: received(selector:, hooks:),
          ),
          state: row_rule.start(limit_ms:),
          step: stepped,
        )
      publish(row:, stood_in:, dir:, verdict:)
    }
  }
}

/// The row's receive as the collector asks for it.
fn received(
  selector selector: Selector(Event),
  hooks hooks: Hooks,
) -> fn(option.Option(Int)) -> Result(Event, Nil) {
  fn(wait) {
    let wait = case wait {
      Some(ms) -> Within(ms:)
      None -> Forever
    }
    hooks.receive(selector, wait)
  }
}

/// One event through the rule, its effects as the collector carries them out. The rule gives
/// its verdict as the last effect of its last step.
fn stepped(
  state: State,
  received: Result(Event, Nil),
) -> bot_worker.Step(State, Verdict) {
  let event = case received {
    Ok(event) -> event
    Error(Nil) -> row_rule.TimeUp
  }
  let #(state, effects) = row_rule.step(state, event)
  use step, effect <- list.fold(
    effects,
    bot_worker.Step(state:, stop_worker: False, verdict: None),
  )
  case effect {
    row_rule.StopWorker -> bot_worker.Step(..step, stop_worker: True)
    row_rule.Publish(verdict) -> bot_worker.Step(..step, verdict: Some(verdict))
  }
}

/// The outcome of a verdict: the file written for a verdict that writes, the words for one that
/// does not or whose file cannot be written.
fn publish(
  row row: bot_measure.Row,
  stood_in stood_in: fn(Int) -> Bool,
  dir dir: String,
  verdict verdict: Verdict,
) -> Outcome {
  case row_rule.measured(row:, stood_in:, verdict:) {
    Error(row_rule.Withheld(words:)) -> NotWritten(words:)
    Ok(measured) ->
      case bot_measure.baseline_line(measured:) {
        Error(error) ->
          NotWritten(
            words: "the line of the row cannot be written: "
            <> bot_measure.describe_write_error(error:),
          )
        Ok(line) ->
          case write_row(dir:, key: row.key, line:) {
            Ok(path) ->
              Wrote(path:, measured:, frames_heard: frames_heard(verdict:))
            Error(error) ->
              NotWritten(
                words: "the file of the row cannot be written: "
                <> simplifile.describe_error(error),
              )
          }
      }
  }
}

/// How many frames the verdict holds: every frame the bot heard, from entry on.
fn frames_heard(verdict verdict: Verdict) -> Int {
  case verdict {
    row_rule.Write(frames:, ..) -> list.length(frames)
    row_rule.NoFile(..) -> 0
  }
}

/// The worker: runs `work`, which tells `events` what the bot hears, and sends the one report.
/// A typed socket failure is the report `Failed`.
fn play(events events: Subject(Event), work work: Work) -> Nil {
  let tell = fn(frames, aside) {
    process.send(events, row_rule.Told(row_rule.Heard(frames:, aside:)))
  }
  let report = case bot_worker.guarded(fn() { work(tell) }) {
    Ok(Ok(played)) ->
      row_rule.Played(
        stopped: option.map(played.stopped, fn(stop) { stops.describe(stop:) }),
        aside: played.aside,
        frames_read: list.length(played.frames),
      )
    Ok(Error(stuck)) ->
      row_rule.Stuck(
        words: "stuck at " <> tutorial_bot.describe_stuck(stuck:),
        frames_read: list.length(stuck.frames),
      )
    Error(failure) -> row_rule.Failed(failure:)
  }
  process.send(events, row_rule.Reported(report))
}

/// The path of a row's file under `dir`.
fn row_path(dir dir: String, key key: String) -> String {
  filepath.join(filepath.join(dir, "rows"), key <> ".tsv")
}

/// Removes an older file of the row; none standing is no error.
fn clear_older(
  dir dir: String,
  key key: String,
) -> Result(Nil, simplifile.FileError) {
  case simplifile.delete_file(at: row_path(dir:, key:)) {
    Error(simplifile.Enoent) -> Ok(Nil)
    deleted -> deleted
  }
}

/// Writes `line` and a newline to `dir/rows/<key>.tsv` through `look_file.write`, which
/// writes a temporary sibling and renames it onto the final name without the node's file
/// server, making the `rows` folder first, and returns the path. A failure leaves no file at
/// the final name that holds part of a line; a failed rename leaves `<key>.tsv.tmp` in
/// `rows`, which the next write of the key replaces.
pub fn write_row(
  dir dir: String,
  key key: String,
  line line: String,
) -> Result(String, simplifile.FileError) {
  let path = row_path(dir:, key:)
  use Nil <- result.try(
    simplifile.create_directory_all(filepath.join(dir, "rows")),
  )
  use Nil <- result.map(look_file.write(file: path, text: line <> "\n"))
  path
}
