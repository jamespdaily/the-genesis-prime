//// Runs one row of the bot: one worker plays it and one collector, the calling process,
//// decides its ending and writes `DIR/rows/<key>.tsv` whole or not at all. The decisions are
//// `bots/row_rule`'s; this shell starts the worker, takes what reaches it as that rule's
//// events, carries out its effects in order and decides nothing.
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
//// - The file is written to `<key>.tsv.tmp` and renamed onto `<key>.tsv` (`look_file.write`),
////   so a reader sees nothing or one whole line.
////
//// The one real-clock call is the library's own receive (`real`); tests give a `Hooks` of
//// their own.

import bots/bot_measure.{type Measured}
import bots/quest_plan
import bots/row_rule.{type Event, type State, type Verdict}
import bots/socket_failure
import bots/tutorial_bot
import exception.{type Exception}
import filepath
import genesis_prime/platform/health/look_file
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Pid, type Selector, type Subject}
import gleam/int
import gleam/list
import gleam/option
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
    case wait {
      Within(ms:) -> process.selector_receive(from: selector, within: ms)
      Forever -> Ok(process.selector_receive_forever(from: selector))
    }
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
      let #(worker, monitor) = spawn_monitored(fn() { play(events:, work:) })
      let selector =
        process.new_selector()
        |> process.select(events)
        |> process.select_specific_monitor(monitor, fn(down) {
          row_rule.WorkerDown(
            reason: runtime.describe_exit(runtime.down_reason(down)),
          )
        })
      let collector =
        Collector(worker:, selector:, hooks:, deadline: started + limit_ms)
      let verdict =
        collect(
          collector:,
          state: row_rule.start(limit_ms:),
          worker_stopped: False,
        )
      publish(row:, stood_in:, dir:, verdict:)
    }
  }
}

/// The caller's side of one row: the worker, the selector over its messages and its end, the
/// hooks, and the time on the hooks' clock at which the row's limit ends.
type Collector {
  Collector(worker: Pid, selector: Selector(Event), hooks: Hooks, deadline: Int)
}

/// Takes the next event, hands it to the rule and carries out the effects it returns, until
/// one of them is the verdict. Before the worker is stopped the receive is bounded by the
/// time left of the limit, never below 0; once it is stopped the receive waits for its end,
/// which the kill brings.
fn collect(
  collector collector: Collector,
  state state: State,
  worker_stopped worker_stopped: Bool,
) -> Verdict {
  let wait = case worker_stopped {
    True -> Forever
    False ->
      Within(ms: int.max(0, collector.deadline - collector.hooks.now_ms()))
  }
  let event = case collector.hooks.receive(collector.selector, wait) {
    Ok(event) -> event
    Error(Nil) -> row_rule.TimeUp
  }
  let #(state, effects) = row_rule.step(state, event)
  carry(effects:, collector:, state:, worker_stopped:)
}

/// Carries out the effects in order. The rule gives its verdict as the last effect of its last
/// step, so the effects after it, of which there are none, would have no worker to act on.
fn carry(
  effects effects: List(row_rule.Effect),
  collector collector: Collector,
  state state: State,
  worker_stopped worker_stopped: Bool,
) -> Verdict {
  case effects {
    [] -> collect(collector:, state:, worker_stopped:)
    [row_rule.StopWorker, ..rest] -> {
      process.kill(collector.worker)
      carry(effects: rest, collector:, state:, worker_stopped: True)
    }
    [row_rule.Publish(verdict), ..] -> verdict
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
/// A typed socket failure is the report `Failed`; any other exception is raised again as it
/// came, so the worker ends with the bug's own reason and sends no report.
fn play(events events: Subject(Event), work work: Work) -> Nil {
  let tell = fn(frames, aside) {
    process.send(events, row_rule.Told(row_rule.Heard(frames:, aside:)))
  }
  case exception.rescue(fn() { work(tell) }) {
    Ok(Ok(played)) ->
      process.send(
        events,
        row_rule.Reported(row_rule.Played(
          stopped: option.map(played.stopped, fn(stop) {
            tutorial_bot.describe(stop:)
          }),
          aside: played.aside,
          frames_read: list.length(played.frames),
        )),
      )
    Ok(Error(stuck)) ->
      process.send(
        events,
        row_rule.Reported(row_rule.Stuck(
          words: "stuck at " <> tutorial_bot.describe_stuck(stuck:),
          frames_read: list.length(stuck.frames),
        )),
      )
    Error(raised) ->
      case socket_failure.caught(raised) {
        Ok(failure) ->
          process.send(events, row_rule.Reported(row_rule.Failed(failure:)))
        Error(Nil) -> raise_again(raised)
      }
  }
}

/// Raises the exception as it was caught: the `exception` package can catch but not throw
/// again, and the reason of a bug in the bot must reach the caller's monitor.
fn raise_again(raised: Exception) -> Nil {
  case raised {
    exception.Errored(term) -> raise_error(term)
    exception.Thrown(term) -> raise_throw(term)
    exception.Exited(term) -> raise_exit(term)
  }
}

@external(erlang, "erlang", "error")
fn raise_error(term: Dynamic) -> a

@external(erlang, "erlang", "throw")
fn raise_throw(term: Dynamic) -> a

@external(erlang, "erlang", "exit")
fn raise_exit(term: Dynamic) -> a

/// Starts `run` in a process of its own that no process is linked to and monitors it in the
/// same call, so a worker that ends at once still gives the monitor its reason and not
/// `noproc`.
fn spawn_monitored(run: fn() -> Nil) -> #(Pid, process.Monitor) {
  spawn_opt(run, [atom.create("monitor")])
}

/// `proc_lib:spawn_opt/2`, which with the `monitor` option returns the pid and the monitor.
@external(erlang, "proc_lib", "spawn_opt")
fn spawn_opt(run: fn() -> Nil, options: List(Atom)) -> #(Pid, process.Monitor)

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
