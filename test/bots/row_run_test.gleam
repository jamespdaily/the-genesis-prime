//// The shell of one row of the bot (`bots/row_run`) with real worker processes: it starts the
//// worker, takes what reaches it as the collector's events, carries out the effects in
//// order, and returns only after the worker is dead and the file, if any, is written.
//// Expected values come from these places.
//// - The decisions are the collector rule's (`row_rule_test`); these tests judge what the
////   shell adds: which process runs, who is dead when `run` returns, what the receive is asked,
////   and what the mailbox holds after.
//// - `erlang:exit(Pid, kill)` cannot be trapped (the Erlang `exit/2` documentation), and
////   `process.kill` of `gleam_erlang` is that call.
//// - The line of a row is `bot_measure.baseline_line` of the measure the public functions of
////   `bots/bot_measure` give for the frames (`row_support.measured_whole`).
//// - The `exception` package has no re-raise, so test K is the measurement that the
////   worker's re-raise keeps a bug's reason.
//// A hook that ignores its bound waits for the worker's own messages, so no test here waits
//// for a time.

import bots/bot_measure
import bots/quest_plan.{type Aside}
import bots/route_bot/stops
import bots/row_rule.{Reported}
import bots/row_run.{
  type Hooks, type Work, Forever, Hooks, NotWritten, Within, Wrote,
}
import bots/socket_failure.{Closed, ConnectFailed, Refused, SendFailed, Silent}
import bots/tutorial_bot
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import support/already_there
import support/mailbox_support
import support/recording_support
import support/row_support
import tools/owned_test

/// Where the row of the Exile Warrior is written, under the run's folder.
const key_file = "/rows/Warrior Exile.tsv"

/// What a worker tells the collector: the new frames it read and the whole current list of
/// quests set aside.
type Tell =
  fn(List(Frame), List(Aside)) -> Nil

/// How a worker plays: it tells what it hears and ends with the play's end or a stuck run.
type Play =
  fn(Tell) -> Result(tutorial_bot.Played, tutorial_bot.Stuck)

@external(erlang, "erlang", "throw")
fn throw_term(value: String) -> a

@external(erlang, "erlang", "exit")
fn exit_with(reason: String) -> a

/// Hooks whose receive takes the worker's first `told` messages and then answers with the
/// deadline, the `Error(Nil)` of a receive that ran out; the wait for the worker's end is
/// the real one.
fn deadline_after(told told: Int) -> Hooks {
  let quota = process.new_subject()
  list.each(list.repeat(Nil, told), fn(_) { process.send(quota, Nil) })
  Hooks(now_ms: fn() { 0 }, receive: fn(selector, wait) {
    case wait {
      Forever -> Ok(process.selector_receive_forever(selector))
      Within(ms: _) ->
        case
          already_there.look(
            from: quota,
            because: "this process sent the quota to itself",
          )
        {
          Ok(Nil) -> Ok(process.selector_receive_forever(selector))
          Error(Nil) -> Error(Nil)
        }
    }
  })
}

/// A worker's work that sends its pid first and then plays.
fn sending_pid(to pids: Subject(Pid), then play: Play) -> Work {
  fn(tell) {
    process.send(pids, process.self())
    play(tell)
  }
}

/// A worker that never ends: it waits on a subject nothing sends to.
fn wait_for_ever() -> a {
  process.receive_forever(process.new_subject())
}

fn line_of(measured: bot_measure.Measured) -> String {
  let assert Ok(line) = bot_measure.baseline_line(measured:)
    as "the line of the measure is written"
  line <> "\n"
}

fn run_with(
  folder folder: String,
  work work: Work,
  hooks hooks: Hooks,
  limit_ms limit_ms: Int,
) -> row_run.Outcome {
  row_run.run(
    row: row_support.warrior_exile(),
    stood_in: fn(_) { False },
    limit_ms:,
    dir: folder,
    work:,
    hooks:,
  )
}

pub fn a_row_that_reports_is_written_as_one_whole_line_after_its_worker_is_dead_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let row = row_support.warrior_exile()
    let frames = row_support.route_frames(faction_id: bot_measure.exile_faction)
    let asides = row_support.two_aside()
    let stop = stops.QuestGranted(quest_id: 3667)
    let stuck =
      tutorial_bot.Stuck(step: "the landing", reason: "no way on", frames:)
    let cases = [
      #(
        fn(tell: Tell) {
          tell(frames, asides)
          Ok(row_support.played(frames:, stopped: None, aside: asides))
        },
        None,
        "a finished play",
      ),
      #(
        fn(tell: Tell) {
          tell(frames, asides)
          Ok(row_support.played(frames:, stopped: Some(stop), aside: asides))
        },
        Some(stops.describe(stop:)),
        "a stop with words",
      ),
      #(
        fn(tell: Tell) {
          tell(frames, asides)
          Error(stuck)
        },
        Some("stuck at " <> tutorial_bot.describe_stuck(stuck:)),
        "a run that is stuck",
      ),
    ]
    list.each(cases, fn(row_case) {
      let #(play, stopped, why) = row_case
      let pids = process.new_subject()
      let before = mailbox_support.queued(process.self())
      let outcome =
        run_with(
          folder:,
          work: sending_pid(to: pids, then: play),
          hooks: row_support.waiting_hooks(first: fn() { Nil }),
          limit_ms: 600_000,
        )
      let expected =
        row_support.measured_whole(row:, frames:, stopped:, aside: asides)
      let path = folder <> key_file
      assert outcome
        == Wrote(path:, measured: expected, frames_heard: list.length(frames))
        as why
      assert simplifile.read(path) == Ok(line_of(expected))
        as "the file holds the line of the measure and a newline, whole"
      let pid =
        already_there.message(
          from: pids,
          because: "the worker sent its pid before its report, and run returned after its end",
        )
      assert !process.is_alive(pid) as "the worker is dead when run returns"
      assert mailbox_support.queued(process.self()) == before
        as "nothing of the row is left in this process's mailbox"
    })
  })
}

pub fn a_deadline_with_the_worker_busy_kills_it_even_when_it_traps_exits_and_writes_the_numbers_heard_so_far_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let row = row_support.warrior_exile()
    let #(first, rest) =
      list.split(
        row_support.route_frames(faction_id: bot_measure.exile_faction),
        3,
      )
    let second = list.take(rest, 3)
    let asides = row_support.two_aside()
    let expected =
      row_support.measured_whole(
        row:,
        frames: list.append(first, second),
        stopped: Some("row time limit 600000 ms"),
        aside: asides,
      )
    list.each([False, True], fn(trapping) {
      let pids = process.new_subject()
      let before = mailbox_support.queued(process.self())
      let outcome =
        run_with(
          folder:,
          work: sending_pid(to: pids, then: fn(tell: Tell) {
            case trapping {
              True -> process.trap_exits(True)
              False -> Nil
            }
            tell(first, list.take(asides, 1))
            tell(second, asides)
            wait_for_ever()
          }),
          hooks: deadline_after(told: 2),
          limit_ms: 600_000,
        )
      let path = folder <> key_file
      assert outcome
        == Wrote(
          path:,
          measured: expected,
          frames_heard: list.length(first) + list.length(second),
        )
        as "the deadline's line holds the numbers of the two batches heard"
      assert simplifile.read(path) == Ok(line_of(expected))
        as "the file holds the time limit and the numbers heard, whole"
      let pid =
        already_there.message(
          from: pids,
          because: "the worker sent its pid first, and run returned after its end",
        )
      assert !process.is_alive(pid)
        as "a busy worker, trapping exits or not, is dead when run returns"
      assert mailbox_support.queued(process.self()) == before
        as "no report and no stray message of the row is left"
    })
  })
}

pub fn the_receive_is_asked_for_the_time_left_and_for_zero_at_and_after_the_deadline_and_a_queued_report_wins_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let limit = 1000
    let cases = [
      #(0, limit, "no time has passed: the whole limit"),
      #(400, 600, "400 of the 1000 ms have passed"),
      #(limit, 0, "at the deadline"),
      #(limit + 5, 0, "past the deadline the bound is 0, never negative"),
    ]
    list.each(cases, fn(row_case) {
      let #(at, bound, why) = row_case
      let waits = process.new_subject()
      let readings = process.new_subject()
      process.send(readings, 0)
      let hooks =
        Hooks(
          now_ms: fn() {
            case
              already_there.look(
                from: readings,
                because: "this process sent the first reading to itself",
              )
            {
              Ok(first) -> first
              Error(Nil) -> at
            }
          },
          receive: fn(selector, wait) {
            process.send(waits, wait)
            case wait {
              Within(ms: _) -> Error(Nil)
              Forever -> Ok(process.selector_receive_forever(selector))
            }
          },
        )
      let outcome =
        run_with(
          folder:,
          work: fn(_) { wait_for_ever() },
          hooks:,
          limit_ms: limit,
        )
      assert already_there.drained(
          from: waits,
          because: "the hook sent each wait to this process, which called it",
        )
        == [Within(ms: bound), Forever]
        as why
      assert case outcome {
        Wrote(..) -> True
        NotWritten(_) -> False
      }
        as "the deadline writes the row"
    })

    let real = row_run.real()
    let subject = process.new_subject()
    let selector = process.new_selector() |> process.select(subject)
    assert real.receive(selector, Within(ms: 0)) == Error(Nil)
      as "a bound of 0 with nothing queued looks once and finds nothing"
    let report =
      Reported(row_rule.Played(stopped: None, aside: [], frames_read: 0))
    process.send(subject, report)
    assert real.receive(selector, Within(ms: 0)) == Ok(report)
      as "a report already in the mailbox is returned at a bound of 0"
    process.send(subject, report)
    assert real.receive(selector, Forever) == Ok(report)
      as "a wait with no bound returns the message in the mailbox"
  })
}

/// Runs the Exile Warrior's row, with the time limit `limit_ms`, to an ending with no file,
/// with an older file of its key in place, and gives its words. `hooks` is called after the
/// mailbox is counted, since hooks that send a message to this process (`waiting_hooks`) send
/// one that the run takes.
fn no_file_words(
  folder folder: String,
  work work: Work,
  hooks hooks: fn() -> Hooks,
  limit_ms limit_ms: Int,
) -> String {
  let path = folder <> key_file
  let assert Ok(Nil) = simplifile.create_directory_all(folder <> "/rows")
  let assert Ok(Nil) = simplifile.write(path, "an older line of this key\n")
  let before = mailbox_support.queued(process.self())
  let outcome = run_with(folder:, work:, hooks: hooks(), limit_ms:)
  assert simplifile.is_file(path) == Ok(False)
    as "the older file of the key is gone"
  assert mailbox_support.queued(process.self()) == before
    as "nothing of the row is left in this process's mailbox"
  case outcome {
    NotWritten(words:) -> words
    Wrote(..) -> panic as "a row that ended with no report wrote a file"
  }
}

pub fn a_worker_that_crashes_exits_normal_without_a_report_or_is_killed_from_outside_ends_the_row_with_no_file_and_removes_an_older_file_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let ended_with = "the row worker ended with "
    let panicked =
      no_file_words(
        folder:,
        work: fn(_) { panic as "planted bug" },
        hooks: fn() { row_support.waiting_hooks(first: fn() { Nil }) },
        limit_ms: 600_000,
      )
    assert string.starts_with(panicked, ended_with)
      && string.contains(panicked, "planted bug")
      as panicked

    let normal =
      no_file_words(
        folder:,
        work: fn(_) {
          process.send_exit(process.self())
          wait_for_ever()
        },
        hooks: fn() { row_support.waiting_hooks(first: fn() { Nil }) },
        limit_ms: 600_000,
      )
    assert normal == ended_with <> "normal and sent no report"

    let pids = process.new_subject()
    let killed =
      no_file_words(
        folder:,
        work: fn(_) {
          process.send(pids, process.self())
          wait_for_ever()
        },
        hooks: fn() {
          row_support.waiting_hooks(first: fn() {
            process.kill(process.receive_forever(pids))
          })
        },
        limit_ms: 600_000,
      )
    assert killed == ended_with <> "killed and sent no report"

    // The process that ran those rows plays the next one.
    let frames = row_support.route_frames(faction_id: bot_measure.exile_faction)
    let outcome =
      run_with(
        folder:,
        work: fn(tell: Tell) {
          tell(frames, [])
          Ok(row_support.played(frames:, stopped: None, aside: []))
        },
        hooks: row_support.waiting_hooks(first: fn() { Nil }),
        limit_ms: 600_000,
      )
    let expected =
      row_support.measured_whole(
        row: row_support.warrior_exile(),
        frames:,
        stopped: None,
        aside: [],
      )
    assert outcome
      == Wrote(
        path: folder <> key_file,
        measured: expected,
        frames_heard: list.length(frames),
      )
      as "a row after the three that ended in no file writes its own line"
    assert simplifile.read(folder <> key_file) == Ok(line_of(expected))
  })
}

fn refused() -> Result(a, Nil) {
  Error(Nil)
}

pub fn a_typed_socket_failure_is_the_rows_ending_and_a_bug_in_the_bot_keeps_its_reason_and_sends_no_report_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let row = row_support.warrior_exile()
    let frames =
      list.take(
        row_support.route_frames(faction_id: bot_measure.exile_faction),
        3,
      )
    let failures = [
      ConnectFailed(port: 6600, reason: "the connection was refused"),
      Closed(
        during: "a message from the game server",
        reason: "the connection was closed",
      ),
      SendFailed(
        during: "a ping to the game server",
        reason: "the connection was closed",
      ),
      Silent(waiting_for: "a pong", wait_ms: 20),
      Refused(during: "the login", frames_seen: 4),
    ]
    list.each(failures, fn(failure) {
      let outcome =
        run_with(
          folder:,
          work: fn(tell: Tell) {
            tell(frames, [])
            socket_failure.fail(failure)
          },
          hooks: row_support.waiting_hooks(first: fn() { Nil }),
          limit_ms: 600_000,
        )
      let expected =
        row_support.measured_whole(
          row:,
          frames:,
          stopped: Some(row_rule.describe_failure(failure)),
          aside: [],
        )
      assert outcome
        == Wrote(
          path: folder <> key_file,
          measured: expected,
          frames_heard: list.length(frames),
        )
        as string.inspect(failure)
      assert simplifile.read(folder <> key_file) == Ok(line_of(expected))
        as "the failure's words are the row's ending in the file"
    })

    let bugs = [
      #("planted bug", fn(_: Tell) { panic as "planted bug" }),
      #("planted let assert", fn(_: Tell) {
        let assert Ok(played) = refused() as "planted let assert"
        Ok(played)
      }),
      #("planted throw", fn(_: Tell) { throw_term("planted throw") }),
      #("planted exit", fn(_: Tell) { exit_with("planted exit") }),
    ]
    list.each(bugs, fn(bug) {
      let #(reason, play) = bug
      let words =
        no_file_words(
          folder:,
          work: play,
          hooks: fn() { row_support.waiting_hooks(first: fn() { Nil }) },
          limit_ms: 600_000,
        )
      assert string.starts_with(words, "the row worker ended with ")
        && string.contains(words, reason)
        as words
    })
  })
}

pub fn a_row_limit_of_zero_or_less_is_refused_before_a_worker_starts_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let frames = row_support.route_frames(faction_id: bot_measure.exile_faction)
    list.each([0, -1], fn(limit_ms) {
      let calls = process.new_subject()
      let words =
        no_file_words(
          folder:,
          work: fn(_) {
            process.send(calls, Nil)
            Ok(row_support.played(frames:, stopped: None, aside: []))
          },
          hooks: fn() { deadline_after(told: 0) },
          limit_ms:,
        )
      assert string.contains(words, "limit")
        && string.contains(words, int.to_string(limit_ms) <> " ms")
        && string.contains(words, "above 0")
        as words
      assert already_there.drained(
          from: calls,
          because: "the work sent each call to this process, and no worker is alive",
        )
        == []
        as "no worker ran the work"
    })
  })
}
