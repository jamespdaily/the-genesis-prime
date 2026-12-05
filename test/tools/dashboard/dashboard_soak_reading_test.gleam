//// How the soak run is judged for the Overview's Bots card: the facts
//// `scripts/workflow/play_service/state.sh` prints of the soak launcher's files, read by
//// one pure rule. Evidence: the contract of `scripts/workflow/soak/run.sh` (its lock,
//// its events, its one memory line a minute) and the tails of this host's real
//// runs, copied into the rows as `t=` lines; a row whose text only run.sh's own
//// call gives (no run of this host has written it yet) says so in its name.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/soak_reading.{
  type Bots, type Outcome, type SoakUnreadable, Ended, Ends, Failed, Outcome,
  Progress, RanItsHours, Running, Silent, Soak, SoakUnreadable, Starting,
  StoppedBySignal, StoppedForLiveSession, Unknown, WithoutRecord,
}
import tools/owned_test

/// The host's clock in every row, and the going run's id.
const now = 1_796_490_881

/// One run folder as the script prints it: its id, its complete event lines,
/// the first and the last of its memory lines and its alarm lines.
type Run {
  Run(
    id: String,
    events: List(String),
    first_rss: Option(String),
    last_rss: Option(String),
    alarms: List(String),
  )
}

fn run_lines(run: Run) -> List(#(String, String)) {
  let one = fn(key, line) {
    case line {
      Some(line) -> [#(key, line)]
      None -> []
    }
  }
  list.flatten([
    [#("soak_run", run.id)],
    list.map(run.events, fn(event) { #("soak_event", event) }),
    one("soak_rss_first", run.first_rss),
    one("soak_rss_last", run.last_rss),
    list.map(run.alarms, fn(alarm) { #("soak_alarm", alarm) }),
  ])
}

/// The soak facts of a report: the lock's word, then `extra` lines, then the
/// run folders newest first.
fn facts(
  lock lock: String,
  extra extra: List(#(String, String)),
  runs runs: List(Run),
) -> List(#(String, String)) {
  let pid = case lock {
    "held" -> [#("soak_lock_pid", "14282")]
    _ -> []
  }
  list.flatten([
    [#("soak", "read"), #("soak_now", int.to_string(now)), #("soak_lock", lock)],
    pid,
    [#("soak_last_line", support.soak_last_line)],
    extra,
    list.flat_map(runs, run_lines),
  ])
}

fn rss(t: Int, mib: Int) -> String {
  "rss t=" <> int.to_string(t) <> " mib=" <> int.to_string(mib)
}

/// A run going now: its first memory line, and its last `age` seconds before
/// `now`, 300 MiB.
fn going_run(last_age age: Option(Int)) -> Run {
  Run(
    id: support.soak_run,
    events: [
      "t=1796463236 server started",
      "t=1796463504 bot 1 started",
      "t=1796463504 bot 2 started",
    ],
    first_rss: option.map(age, fn(_) { rss(1_796_463_509, 1996) }),
    last_rss: option.map(age, fn(age) { rss(now - age, 300) }),
    alarms: [],
  )
}

/// The real run before the going one, as the support's report holds it: stopped
/// for a live session.
fn stopped_run() -> Run {
  Run(
    id: support.soak_run_before,
    events: [
      "t=1796450448 server started",
      "t=1796462888 stop asked: live lock",
      "t=1796462893 bot 1 ended",
    ],
    first_rss: Some("rss t=1796450728 mib=1668"),
    last_rss: Some("rss t=1796462834 mib=254"),
    alarms: [],
  )
}

/// The real run 2026-12-04-165439, cut to its tail: it ran its hours, one
/// memory-growth alarm fired.
fn finished_run() -> Run {
  Run(
    id: "2026-12-04-165439",
    events: [
      "t=1796421290 server started",
      "t=1796450094 stop asked: server hours",
      "t=1796450099 bot 1 ended",
      "t=1796450104 bot 2 ended",
    ],
    first_rss: Some("rss t=1796421542 mib=1779"),
    last_rss: Some("rss t=1796450071 mib=226"),
    alarms: [
      "t=1796436272 memory-growth: rss grew: 177 MiB at t=1796436270, over 15 percent above the first quiet sample, 103 MiB",
    ],
  )
}

/// The real run 2026-12-04-075102: one event, no memory line.
fn prepare_failed_run() -> Run {
  Run(
    id: "2026-12-04-075102",
    events: ["t=1796388670 prepare failed for bot 1"],
    first_rss: None,
    last_rss: None,
    alarms: [],
  )
}

/// A run whose events are `events`, with a first memory line of 900 MiB, a last
/// of 800 MiB and no alarm.
fn run_of(id: String, events: List(String)) -> Run {
  Run(
    id:,
    events:,
    first_rss: Some(rss(1_796_000_200, 900)),
    last_rss: Some(rss(1_796_000_900, 800)),
    alarms: [],
  )
}

/// What the stopped run before the going one came to: the support's value, the
/// same run.
fn stopped() -> Outcome {
  support.run_before()
}

fn standing(
  standing: soak_reading.Standing,
  last: Option(Outcome),
) -> Result(Bots, SoakUnreadable) {
  Ok(Soak(
    standing:,
    last:,
    cooldown_left_s: None,
    last_line: support.soak_last_line,
  ))
}

/// What a run that ended with `end` after `length_s` s, with no alarm, no
/// early bot end and no memory line, came to.
fn ended_with(id: String, end: soak_reading.End, length_s: Int) -> Outcome {
  Outcome(
    run: Some(id),
    end:,
    length_s: Some(length_s),
    alarms: [],
    early_ends: 0,
    first_mib: None,
    last_mib: None,
  )
}

type Row {
  Row(
    name: String,
    lines: List(#(String, String)),
    expected: Result(Bots, SoakUnreadable),
  )
}

fn check(rows: List(Row)) -> Nil {
  list.each(rows, fn(row) {
    assert soak_reading.read(lines: row.lines) == row.expected as row.name
  })
}

pub fn a_soak_run_is_judged_from_its_lock_its_events_and_the_age_of_its_last_memory_line_test() -> Nil {
  use <- owned_test.run(5000)
  let kept = Some(stopped())
  let running = fn(age) {
    standing(Running(run: support.soak_run, mib: 300, age_s: age), kept)
  }
  let from_stale = fn(lock, events) {
    facts(lock:, extra: [], runs: [run_of("2026-12-04-000000", events)])
  }
  let ended_at = fn(end, length_s) {
    standing(
      Ended(
        Outcome(
          ..ended_with("2026-12-04-000000", end, length_s),
          first_mib: Some(900),
          last_mib: Some(800),
        ),
      ),
      None,
    )
  }
  check([
    Row(
      "the lock is held and the run has written no memory line: starting",
      facts(lock: "held", extra: [], runs: [going_run(None), stopped_run()]),
      standing(Starting, kept),
    ),
    Row(
      "the lock is held and the last memory line is 65 s old, the longest gap measured being 73 s: running",
      facts(lock: "held", extra: [], runs: [
        going_run(Some(65)),
        stopped_run(),
      ]),
      running(65),
    ),
    Row(
      "the last memory line is 150 s old: still running",
      facts(lock: "held", extra: [], runs: [
        going_run(Some(150)),
        stopped_run(),
      ]),
      running(150),
    ),
    Row(
      "the last memory line is 151 s old: silent, with its age and its memory",
      facts(lock: "held", extra: [], runs: [
        going_run(Some(151)),
        stopped_run(),
      ]),
      standing(Silent(run: support.soak_run, mib: 300, age_s: 151), kept),
    ),
    Row(
      "the lock is held by the first run of the host: no earlier run to show",
      facts(lock: "held", extra: [], runs: [going_run(Some(65))]),
      standing(Running(run: support.soak_run, mib: 300, age_s: 65), None),
    ),
    Row(
      "the lock is held and no run folder exists yet: starting with no last result",
      facts(lock: "held", extra: [], runs: []),
      standing(Starting, None),
    ),
    Row(
      "the lock is held and the newest folder has ended, as while the launcher stops its bots and server after the end event: that run's end, not starting",
      facts(lock: "held", extra: [], runs: [stopped_run()]),
      standing(Ended(stopped()), None),
    ),
    Row(
      "the lock is being taken: starting, the newest folder being the run before",
      facts(lock: "taking", extra: [], runs: [stopped_run()]),
      standing(Starting, kept),
    ),
    Row(
      "the lock is being taken over a run that never wrote an end: starting, that run ended without a record",
      facts(lock: "taking", extra: [], runs: [going_run(Some(65))]),
      standing(
        Starting,
        Some(Outcome(
          run: Some(support.soak_run),
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: Some(1996),
          last_mib: Some(300),
        )),
      ),
    ),
    Row(
      "the lock is stale and the newest run wrote no end event: ended without a record",
      from_stale("stale", ["t=1796000000 server started"]),
      standing(
        Ended(Outcome(
          run: Some("2026-12-04-000000"),
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: Some(900),
          last_mib: Some(800),
        )),
        None,
      ),
    ),
    Row(
      "the lock is free and the newest run wrote no end event: ended without a record",
      from_stale("free", ["t=1796000000 server started"]),
      standing(
        Ended(Outcome(
          run: Some("2026-12-04-000000"),
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: Some(900),
          last_mib: Some(800),
        )),
        None,
      ),
    ),
    Row(
      "the lock is stale and no run folder exists: ended without a record, no run named",
      facts(lock: "stale", extra: [], runs: []),
      standing(
        Ended(Outcome(
          run: None,
          end: WithoutRecord,
          length_s: None,
          alarms: [],
          early_ends: 0,
          first_mib: None,
          last_mib: None,
        )),
        None,
      ),
    ),
    Row(
      "the lock is free and no run folder exists: no soak run on this host",
      facts(lock: "free", extra: [], runs: []),
      Ok(soak_reading.NoSoak),
    ),
    Row(
      "the real run that ran its hours (finished tail): ran its hours after 28,804 s",
      facts(lock: "free", extra: [], runs: [finished_run()]),
      standing(
        Ended(
          Outcome(
            ..ended_with("2026-12-04-165439", RanItsHours, 28_804),
            alarms: ["memory-growth"],
            first_mib: Some(1779),
            last_mib: Some(226),
          ),
        ),
        None,
      ),
    ),
    Row(
      "the real run stopped for a live session (stopped tail): stopped after 12,440 s",
      facts(lock: "free", extra: [], runs: [stopped_run()]),
      standing(Ended(stopped()), None),
    ),
    Row(
      "a run stopped by the launcher's signal (the text of run.sh's stop_all call): stopped by a signal",
      from_stale("free", [
        "t=1796000000 server started",
        "t=1796000500 stop asked: launcher signalled",
        "t=1796000505 bot 1 ended",
      ]),
      ended_at(StoppedBySignal, 500),
    ),
    Row(
      "the server ended (the text of run.sh's server_ended call): failed with that event",
      from_stale("free", [
        "t=1796000000 server started",
        "t=1796000300 server ended (status 1)",
      ]),
      ended_at(Failed("server ended (status 1)"), 300),
    ),
    Row(
      "the server was not ready (the text of run.sh's ready check): failed with that event",
      from_stale("free", [
        "t=1796000000 server started",
        "t=1796000120 server not ready",
      ]),
      ended_at(Failed("server not ready"), 120),
    ),
    Row(
      "the build failed (the text of run.sh's build check): failed with that event",
      from_stale("free", ["t=1796000000 build failed"]),
      ended_at(Failed("build failed"), 0),
    ),
    Row(
      "the real run whose preparation failed (prepare failed tail): failed after 0 s, no memory line",
      facts(lock: "free", extra: [], runs: [prepare_failed_run()]),
      standing(
        Ended(ended_with(
          "2026-12-04-075102",
          Failed("prepare failed for bot 1"),
          0,
        )),
        None,
      ),
    ),
    Row(
      "a cooldown 1,000 s ahead of the host's clock: 1,000 s left",
      facts(
        lock: "free",
        extra: [#("soak_cooldown", int.to_string(now + 1000))],
        runs: [stopped_run()],
      ),
      Ok(Soak(
        standing: Ended(stopped()),
        last: None,
        cooldown_left_s: Some(1000),
        last_line: support.soak_last_line,
      )),
    ),
    Row(
      "a cooldown that has passed: none left",
      facts(
        lock: "free",
        extra: [#("soak_cooldown", int.to_string(now - 5))],
        runs: [stopped_run()],
      ),
      standing(Ended(stopped()), None),
    ),
    Row(
      "a cooldown that is not a time: the facts are not readable",
      facts(lock: "free", extra: [#("soak_cooldown", "soon")], runs: [
        stopped_run(),
      ]),
      Error(SoakUnreadable("the soak cooldown is not a time: \"soon\"")),
    ),
    Row(
      "no clock reading: not readable, never an age from nothing",
      list.filter(
        facts(lock: "held", extra: [], runs: [going_run(Some(65))]),
        fn(line) { line.0 != "soak_now" },
      ),
      Error(SoakUnreadable("the report has no soak_now line")),
    ),
    Row(
      "a lock word the rule does not know: not readable",
      facts(lock: "mine", extra: [], runs: [stopped_run()]),
      Error(SoakUnreadable("the soak lock is \"mine\"")),
    ),
    Row(
      "no lock line: not readable",
      list.filter(
        facts(lock: "free", extra: [], runs: [stopped_run()]),
        fn(line) { line.0 != "soak_lock" },
      ),
      Error(SoakUnreadable("the report has no soak_lock line")),
    ),
    Row(
      "the script found no soak folder: no soak run on this host",
      [#("soak", "missing")],
      Ok(soak_reading.NoSoak),
    ),
    Row(
      "the script could not read the soak: its reason",
      [
        #("soak", "unreadable"),
        #("soak_reason", "the soak folder could not be listed"),
      ],
      Error(SoakUnreadable("the soak folder could not be listed")),
    ),
    Row(
      "the script could not read the soak and gave no reason",
      [#("soak", "unreadable")],
      Error(SoakUnreadable("the soak could not be read")),
    ),
    Row(
      "a soak word the rule does not know",
      [#("soak", "weird")],
      Error(SoakUnreadable("the soak is \"weird\"")),
    ),
    Row(
      "no soak line",
      [],
      Error(SoakUnreadable("the report has no soak line")),
    ),
  ])
}

pub fn a_run_ends_at_its_first_end_event_and_later_events_change_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let free_with = fn(events) {
    facts(lock: "free", extra: [], runs: [
      Run(
        id: "2026-12-04-000000",
        events:,
        first_rss: None,
        last_rss: None,
        alarms: [],
      ),
    ])
  }
  let ended = fn(end, length_s, early_ends) {
    standing(
      Ended(
        Outcome(
          ..ended_with("2026-12-04-000000", end, 0),
          length_s:,
          early_ends:,
        ),
      ),
      None,
    )
  }
  check([
    Row(
      "a stop and then the bots' ended lines, as in the finished runs' tails: the stop decides, the run ends at its time",
      free_with([
        "t=1796000000 server started",
        "t=1796000100 stop asked: server hours",
        "t=1796000105 bot 1 ended",
        "t=1796000110 bot 2 ended",
      ]),
      ended(RanItsHours, Some(100), 0),
    ),
    Row(
      "bots that ended before the stop are not the end",
      free_with([
        "t=1796000000 server started",
        "t=1796000040 bot 1 ended",
        "t=1796000100 stop asked: live lock",
        "t=1796000105 bot 2 ended",
      ]),
      ended(StoppedForLiveSession, Some(100), 0),
    ),
    Row(
      "a failed event and then a stop: the failure decides, and the stop after it changes nothing",
      free_with([
        "t=1796000000 server started",
        "t=1796000300 server ended (status 1)",
        "t=1796000301 stop asked: live lock",
        "t=1796000306 bot 1 ended",
      ]),
      ended(Failed("server ended (status 1)"), Some(300), 0),
    ),
    Row(
      "an early bot end after the first end event is not counted",
      free_with([
        "t=1796000000 server started",
        "t=1796000100 stop asked: live lock",
        "t=1796000105 bot 1 ended early",
      ]),
      ended(StoppedForLiveSession, Some(100), 0),
    ),
    Row(
      "a text the card does not class is not an end: the run has none, and the lock being free it ended without a record",
      free_with([
        "t=1796000000 server started",
        "t=1796000100 something new happened",
        "t=1796000105 bot 1 ended",
      ]),
      ended(WithoutRecord, None, 0),
    ),
    Row(
      "a stop for a reason the card does not know is not an end",
      free_with([
        "t=1796000000 server started",
        "t=1796000100 stop asked: a new reason",
      ]),
      ended(WithoutRecord, None, 0),
    ),
    Row(
      "an unknown text before a real end changes nothing",
      free_with([
        "t=1796000000 server started",
        "t=1796000010 something new happened",
        "t=1796000100 stop asked: live lock",
      ]),
      ended(StoppedForLiveSession, Some(100), 0),
    ),
    Row(
      "an events line that is not `t=<seconds> <text>` is no event",
      free_with([
        "server started",
        "t=soon bot 1 started",
        "t=1796000000 server started",
        "t=1796000100 stop asked: live lock",
      ]),
      ended(StoppedForLiveSession, Some(100), 0),
    ),
  ])
}

/// The texts between double quotes right after `opener`, in each code line that has it.
fn quoted_after(code: List(String), opener: String) -> List(String) {
  list.flat_map(code, fn(line) {
    case string.split(line, opener) {
      [_, ..openings] ->
        list.filter_map(openings, fn(after) {
          string.split_once(after, "\"") |> result.map(fn(split) { split.0 })
        })
      [] -> []
    }
  })
}

pub fn every_event_text_run_sh_writes_is_an_end_or_a_progress_note_the_card_classes_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(script) = simplifile.read("scripts/workflow/soak/run.sh")
  let code =
    string.split(script, "\n")
    |> list.filter(fn(line) { !string.starts_with(string.trim(line), "#") })
  let reasons = quoted_after(code, "stop_all \"")
  assert list.sort(reasons, string.compare)
    == ["launcher signalled", "live lock", "server hours"]
    as "run.sh stops for three reasons; a new one is a new text for the card to class"
  let texts =
    quoted_after(code, "event \"")
    |> list.flat_map(fn(text) {
      case text {
        "stop asked: $1" ->
          list.map(reasons, fn(reason) { "stop asked: " <> reason })
        _ -> [numbered(text)]
      }
    })
  assert list.length(texts) >= 14
    as "the event calls of run.sh were found: server started, the bots, the quiet rounds, the stops and the failures"
  list.each(texts, fn(text) {
    assert soak_reading.class(text:) != Unknown
      as {
        "run.sh writes the event \""
        <> text
        <> "\" and the card has no class for it"
      }
  })
  let classes = list.map(texts, fn(text) { soak_reading.class(text:) })
  list.each(
    [
      Ends(RanItsHours),
      Ends(StoppedForLiveSession),
      Ends(StoppedBySignal),
      Ends(Failed("server ended (status 1)")),
      Ends(Failed("server not ready")),
      Ends(Failed("build failed")),
      Ends(Failed("prepare failed for bot 1")),
      Progress,
    ],
    fn(class) {
      assert list.contains(classes, class)
        as "run.sh writes an event of each class the card has"
    },
  )
  assert soak_reading.class(text: "stop asked: a new reason") == Unknown
    as "a stop for a reason the card does not know is not an end"
  assert soak_reading.class(text: "bot x started") == Unknown
    as "a bot's number is digits"
}

/// An event text with each shell variable in it replaced by 1, as a number.
fn numbered(text: String) -> String {
  case string.split(text, "$") {
    [first, ..rest] ->
      first
      <> string.concat(
        list.map(rest, fn(piece) {
          "1"
          <> string.concat(
            string.to_graphemes(piece)
            |> list.drop_while(fn(character) {
              string.contains(
                "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_",
                character,
              )
            }),
          )
        }),
      )
    [] -> text
  }
}

pub fn the_result_of_a_run_holds_its_length_its_alarm_kinds_its_early_bot_ends_and_its_memory_test() -> Nil {
  use <- owned_test.run(5000)
  let free = fn(run) { facts(lock: "free", extra: [], runs: [run]) }
  let came_to = fn(outcome) { standing(Ended(outcome), None) }
  let stop_events = [
    "t=1796000000 server started",
    "t=1796000600 stop asked: live lock",
  ]
  let ended_after_stop =
    Outcome(
      run: Some("2026-12-04-000000"),
      end: StoppedForLiveSession,
      length_s: Some(600),
      alarms: [],
      early_ends: 0,
      first_mib: Some(900),
      last_mib: Some(800),
    )
  check([
    Row(
      "no alarm and every bot ran its minutes: no alarm kind, no early end, the first and last memory lines",
      free(run_of("2026-12-04-000000", stop_events)),
      came_to(ended_after_stop),
    ),
    Row(
      "the real memory-growth alarm of run 2026-12-04-165439: its kind alone, the run's length and its memory at the start and the end",
      free(finished_run()),
      came_to(Outcome(
        run: Some("2026-12-04-165439"),
        end: RanItsHours,
        length_s: Some(28_804),
        alarms: ["memory-growth"],
        early_ends: 0,
        first_mib: Some(1779),
        last_mib: Some(226),
      )),
    ),
    Row(
      "two bots that ended early, each with an alarm line: both counted, the alarm kind named once",
      free(
        Run(
          ..run_of("2026-12-04-000000", [
            "t=1796000000 server started",
            "t=1796000100 bot 1 ended early",
            "t=1796000200 bot 2 ended early",
            "t=1796000600 stop asked: live lock",
          ]),
          alarms: [
            "t=1796000101 bot-ended-early: bot 1 ended early",
            "t=1796000201 bot-ended-early: bot 2 ended early",
          ],
        ),
      ),
      came_to(
        Outcome(..ended_after_stop, alarms: ["bot-ended-early"], early_ends: 2),
      ),
    ),
    Row(
      "two kinds of alarm: both kinds, in the order they fired",
      free(
        Run(..run_of("2026-12-04-000000", stop_events), alarms: [
          "t=1796000100 memory-growth: rss grew",
          "t=1796000200 error-report: a line",
          "t=1796000300 memory-growth: rss grew again",
        ]),
      ),
      came_to(
        Outcome(..ended_after_stop, alarms: ["memory-growth", "error-report"]),
      ),
    ),
    Row(
      "an alarm line with no kind word is kept whole, never dropped",
      free(
        Run(..run_of("2026-12-04-000000", stop_events), alarms: [
          "t=1796000100 something odd",
        ]),
      ),
      came_to(Outcome(..ended_after_stop, alarms: ["something odd"])),
    ),
    Row(
      "no memory lines (the real run that failed at its preparation): no memory shown",
      free(prepare_failed_run()),
      came_to(ended_with(
        "2026-12-04-075102",
        Failed("prepare failed for bot 1"),
        0,
      )),
    ),
    Row(
      "only a first memory line: the last is the first",
      free(
        Run(
          ..run_of("2026-12-04-000000", stop_events),
          first_rss: Some(rss(1_796_000_200, 900)),
          last_rss: Some(rss(1_796_000_200, 900)),
        ),
      ),
      came_to(Outcome(..ended_after_stop, last_mib: Some(900))),
    ),
    Row(
      "a memory line that is not `rss t=<seconds> mib=<number>`: no memory shown",
      free(
        Run(
          ..run_of("2026-12-04-000000", stop_events),
          first_rss: Some("rss t=soon mib=900"),
          last_rss: Some("rss t=1796000900 mib=a lot"),
        ),
      ),
      came_to(Outcome(..ended_after_stop, first_mib: None, last_mib: None)),
    ),
  ])
}
