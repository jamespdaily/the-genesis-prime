//// Runs one row of the bot: one worker plays it and one collector, the calling process,
//// decides its ending and writes `DIR/rows/<key>.tsv` whole or not at all. The decisions are
//// `bots/row_rule`'s; this shell starts the worker, takes what reaches it as that rule's
//// events, carries out its effects in order and decides nothing.
////
//// ```
////                       Subject(Event), one per row
//// worker ── Told(Heard) ... Told(Heard) ── Reported(Report) ─▶ exits        collector (caller)
//// (spawn_unlinked,                                                           ├ row_rule.step(state, event)
////  monitored by                                      ProcessDown ──────────▶ │   -> #(state, effects)
////  the caller, one                                                           └ carries the effects out in order
////  per row)                                          kill ◀── StopWorker
//// ```
////
//// - `run` first deletes an older `rows/<key>.tsv`, so a row that ends in no file leaves none
////   for a reader to take as this run's.
//// - The worker runs `work` and sends what the bot hears (`Told`), then one report: the
////   play's end, a run that is stuck, or a typed socket failure (`socket_failure.caught`).
////   Any other exception, a bug in the bot, is raised again as it came, so the worker
////   exits abnormally, sends no report and keeps its reason.
//// - The deadline is the collector's own receive bound, the time left of the limit and never
////   below 0; there is no timer process. At or past the deadline the bound is 0, so a message
////   already in the mailbox is taken before the timeout.
//// - A passed deadline: `StopWorker` (`process.kill`, which the worker cannot trap), wait for
////   its `ProcessDown`, then write the stop `row time limit <N> ms` with the numbers of the
////   frames heard before the decision. A report that comes after the decision is dropped.
//// - A dead worker with no report: no file, the reason in `NotWritten`; the tool that runs
////   the rows ends non-zero after its last one.
//// - Every ending is written after the worker's `ProcessDown`, so one worker of the row lives
////   at a time and nothing of the row is left in the caller's mailbox.
//// - The file is written to `<key>.tsv.tmp` and renamed onto `<key>.tsv`, so a reader sees
////   nothing or one whole line.
////
//// The one real-clock call is the library's own receive (`real`); tests give a `Hooks` of
//// their own.

import bots/bot_measure.{type Measured}
import bots/quest_plan
import bots/row_rule.{type Event}
import bots/tutorial_bot
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process.{type Selector}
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
  panic as "not written: the shape is under review"
}

/// What a row's worker runs: it is given the function that tells the collector what the bot
/// heard (new frames, the whole current aside list), and returns the play's end or the run
/// that is stuck. A typed socket failure it raises is the row's ending, and any other
/// exception ends the worker with no report.
pub type Work =
  fn(fn(List(Frame), List(quest_plan.Aside)) -> Nil) ->
    Result(tutorial_bot.Played, tutorial_bot.Stuck)

/// How a row ended: the path of the whole file written and the numbers in it, or why there
/// is no file.
pub type Outcome {
  Wrote(path: String, measured: Measured)
  NotWritten(words: String)
}

/// Plays one row. `limit_ms` is the row's time limit on the clock of `hooks`; `stood_in` says
/// which quests the server credits itself; `dir` holds the `rows` folder. Returns only after
/// the worker is dead and the file, if any, is written.
pub fn run(
  row _row: bot_measure.Row,
  stood_in _stood_in: fn(Int) -> Bool,
  limit_ms _limit_ms: Int,
  dir _dir: String,
  work _work: Work,
  hooks _hooks: Hooks,
) -> Outcome {
  panic as "not written: the shape is under review"
}

/// Writes `line` and a newline to `dir/rows/<key>.tsv` by a temporary sibling and a rename
/// onto the final name, making the `rows` folder first, and returns the path. A failure
/// leaves no file at the final name that holds part of a line.
pub fn write_row(
  dir _dir: String,
  key _key: String,
  line _line: String,
) -> Result(String, simplifile.FileError) {
  panic as "not written: the shape is under review"
}
