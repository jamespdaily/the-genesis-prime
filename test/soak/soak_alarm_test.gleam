//// The alarm rule of a soak run (`soak/soak_alarm`): which lines of a run's logs raise an
//// alarm, that ordinary lines raise none, and that memory is judged only on the quiet samples.
//// Layer: the pure rule, no process. Expected values come from these places.
//// - The marks of an error and a crash report are the headers of OTP 29's default logger
////   output, read from a run of this Mac's node: `=ERROR REPORT====`, `=CRASH REPORT====`
////   and `=SUPERVISOR REPORT====` (a child that ended), the message on the line below.
////   `=INFO REPORT====` and `=WARNING REPORT====` headers are no alarm.
//// - An unhandled frame is the line `unhandled <server> message 0x<ID>`
////   (`platform/client_connection.unhandled_line`).
//// - The server's own ready line, the `mem` lines of the sampler and the `rss` lines of the
////   launcher are ordinary lines (a recorded trial of 80 minutes with one bot).
//// - A creature stops 60 to 70 s after the last player left its map (the Maps' `idle_stop_ms`
////   60000 and `sweep_ms` 10000), so a sample is quiet at 70 s after the last bot left.
//// - Memory limits are the soak design's marked guesses: a quiet sample over 15 percent above
////   the first quiet sample, or three rises in a row among quiet samples.

import gleam/int
import gleam/list
import gleam/string
import qcheck
import soak/soak_alarm.{Alarm, Logs}
import tools/owned_test

const error_header = "=ERROR REPORT==== 3-Dec-2026::22:25:13.674391 ==="

const info_header = "=INFO REPORT==== 3-Dec-2026::22:25:13.674391 ==="

const warning_header = "=WARNING REPORT==== 3-Dec-2026::22:25:13.674391 ==="

const ready_line =
  "the server loaded 84 game tables and serves the STS login on port 16600, the auth login on port 33115 and the game server on port 34000"

/// Logs of a bot in from t=0 to t=100 and the server lines given.
fn with_server(lines: List(String)) -> soak_alarm.Logs {
  Logs(
    server: lines,
    events: ["t=0 bot 1 started", "t=100 bot 1 ended"],
    rss: [],
  )
}

pub fn a_soak_log_line_that_is_an_error_report_a_crash_report_an_unhandled_frame_or_an_unplanned_server_end_raises_one_alarm_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #(
      with_server([ready_line, error_header, "the save of a character failed"]),
      soak_alarm.ErrorReport,
      "failed",
      "an error report header, with the message below it in the alarm",
    ),
    #(
      with_server([
        "=CRASH REPORT==== 3-Dec-2026::22:25:13.674391 ===",
        "  crasher:",
        "    initial call: genesis_prime_map:init/1",
      ]),
      soak_alarm.CrashReport,
      "CRASH REPORT",
      "a crash report header",
    ),
    #(
      with_server([
        "=SUPERVISOR REPORT==== 3-Dec-2026::22:25:13.674391 ===",
        "    supervisor: {local,map_supervisor}",
        "    errorContext: child_terminated",
      ]),
      soak_alarm.ErrorReport,
      "SUPERVISOR REPORT",
      "a supervisor's report of a child that ended is an error report",
    ),
    #(
      with_server([warning_header, "unhandled game message 0x07F5"]),
      soak_alarm.UnhandledFrame,
      "0x07F5",
      "an unhandled frame, which is logged at warning level, names its message",
    ),
    #(
      with_server(["unhandled auth message 0x0123"]),
      soak_alarm.UnhandledFrame,
      "0x0123",
      "an unhandled frame is found on a line of its own too",
    ),
    #(
      Logs(
        server: [ready_line],
        events: ["t=0 bot 1 started", "t=500 server ended (status 1)"],
        rss: [],
      ),
      soak_alarm.ServerEnded,
      "status 1",
      "a server that ended with no stop asked",
    ),
    #(
      Logs(
        server: [ready_line],
        events: ["t=0 bot 1 started", "t=30 bot 1 ended early"],
        rss: [],
      ),
      soak_alarm.BotEndedEarly,
      "bot 1",
      "a bot that ended before its minutes were up",
    ),
    #(
      with_server(["Crash dump is being written to: erl_crash.dump..."]),
      soak_alarm.VmCrashDump,
      "erl_crash.dump",
      "the virtual machine's own crash dump line",
    ),
  ]
  list.each(rows, fn(row) {
    let #(logs, kind, fragment, reason) = row
    let found = soak_alarm.alarms(logs)
    assert list.map(found, fn(alarm) { alarm.kind }) == [kind] as reason
    let assert [Alarm(text:, ..)] = found
    assert string.contains(text, fragment)
      as { reason <> ": the alarm's text names " <> fragment }
  })
  // A run the launcher itself stopped is no alarm, though its server ended.
  assert soak_alarm.alarms(
      Logs(
        server: [ready_line],
        events: [
          "t=0 bot 1 started",
          "t=500 stop asked: live lock",
          "t=530 server ended (status 143)",
        ],
        rss: [],
      ),
    )
    == []
    as "a server that ended after the launcher asked it to stop is no alarm"
}

/// A line of text that holds no mark of an alarm.
fn ordinary_text() -> qcheck.Generator(String) {
  qcheck.map(
    qcheck.string_from(qcheck.alphanumeric_ascii_codepoint()),
    fn(word) { "sitting " <> word },
  )
}

pub fn a_soak_log_of_only_ordinary_lines_raises_no_alarm_test() -> Nil {
  use <- owned_test.run(10_000)
  let fixed = [
    ready_line,
    info_header,
    "the login is accepted and the client is handed to the game server",
    warning_header,
    "a map was asked for a world it does not hold",
    "mem t=100 total=1172 processes=106 ets=145 binary=176 atom=0 code=11 procs=138 ports=15 ets_tables=48 atoms=25477",
    "mem t=200 total=1172 processes=106 ets=145 binary=176 atom=0 code=11 procs=138 ports=15 ets_tables=48 atoms=25477",
  ]
  use #(extra, bots) <- qcheck.given(qcheck.tuple2(
    qcheck.generic_list(ordinary_text(), qcheck.bounded_int(from: 0, to: 20)),
    qcheck.bounded_int(from: 0, to: 4),
  ))
  let events =
    list.flat_map(
      list.index_map(list.repeat(Nil, bots), fn(_, index) { index + 1 }),
      fn(number) {
        let at = number * 1000
        let name = int.to_string(number)
        [
          "t=" <> int.to_string(at) <> " bot " <> name <> " started",
          "t=" <> int.to_string(at + 900) <> " bot " <> name <> " ended",
        ]
      },
    )
  assert soak_alarm.alarms(
      Logs(server: list.append(fixed, extra), events:, rss: [
        "rss t=1100 mib=1500",
        "rss t=1200 mib=1500",
      ]),
    )
    == []
    as "info and warning reports, the ready line, flat memory and bots that ended at their minutes raise no alarm"
}

/// The lines that put one bot in from t=0 to t=100.
const one_bot = ["t=0 bot 1 started", "t=100 bot 1 ended"]

/// A memory sample of the given kind: the sampler's `mem` line in the server's output, or the
/// launcher's `rss` line.
type Measure {
  ErlangMemory
  ResidentSet
}

fn logs_of(
  measure measure: Measure,
  events events: List(String),
  samples samples: List(#(Int, Int)),
) -> soak_alarm.Logs {
  case measure {
    ErlangMemory ->
      Logs(
        server: list.map(samples, fn(sample) {
          "mem t="
          <> int.to_string(sample.0)
          <> " total="
          <> int.to_string(sample.1)
          <> " processes=106 ets=145 procs=138"
        }),
        events:,
        rss: [],
      )
    ResidentSet ->
      Logs(
        server: [],
        events:,
        rss: list.map(samples, fn(sample) {
          "rss t="
          <> int.to_string(sample.0)
          <> " mib="
          <> int.to_string(sample.1)
        }),
      )
  }
}

fn name_of(measure: Measure) -> String {
  case measure {
    ErlangMemory -> "erlang:memory"
    ResidentSet -> "rss"
  }
}

pub fn memory_growth_is_judged_only_on_the_quiet_samples_after_the_maps_stop_test() -> Nil {
  use <- owned_test.run(10_000)
  // Samples are #(t, MiB). The bot is in until t=100, so t=170 is the first quiet sample.
  let rows = [
    #(
      one_bot,
      [#(50, 9000), #(130, 9000), #(169, 9000)],
      [],
      "bot in, then 30 s and 69 s after it left: the maps still hold creatures, so no sample is judged",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1151)],
      [soak_alarm.MemoryGrowth],
      "a quiet sample 15.1 percent over the first quiet one",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1150)],
      [],
      "a quiet sample exactly 15 percent over is not over",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1010), #(290, 1020), #(350, 1030)],
      [soak_alarm.MemoryGrowth],
      "three rises in a row among quiet samples",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1010), #(290, 1020)],
      [],
      "two rises are not three",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1010), #(290, 1010), #(350, 1020), #(410, 1030)],
      [],
      "a sample that does not rise breaks the run of rises",
    ),
    #(
      one_bot,
      [#(170, 1000), #(230, 1200), #(290, 1400), #(350, 1600)],
      [soak_alarm.MemoryGrowth],
      "one alarm for the measure, at its first sample over the limit",
    ),
    #(
      list.append(one_bot, ["t=300 bot 1 started", "t=400 bot 1 ended"]),
      [#(170, 1000), #(330, 5000), #(400, 5000), #(460, 5000)],
      [],
      "the second bot is in at t=330 and left at t=400: samples at t=330 to t=460 are not quiet",
    ),
    #(
      list.append(one_bot, ["t=300 bot 1 started", "t=400 bot 1 ended"]),
      [#(170, 1000), #(470, 1151)],
      [soak_alarm.MemoryGrowth],
      "the baseline is the first quiet sample, kept across a second sitting",
    ),
    #(
      ["t=0 bot 1 started"],
      [#(1000, 1000), #(2000, 9000)],
      [],
      "no bot has left, so no sample is quiet",
    ),
    #([], [#(1000, 1000), #(2000, 9000)], [], "no bot has been in"),
  ]
  list.each([ErlangMemory, ResidentSet], fn(measure) {
    list.each(rows, fn(row) {
      let #(events, samples, kinds, reason) = row
      let found = soak_alarm.alarms(logs_of(measure:, events:, samples:))
      let why = name_of(measure) <> ": " <> reason
      assert list.map(found, fn(alarm: soak_alarm.Alarm) { alarm.kind })
        == kinds
        as why
      list.each(found, fn(alarm) {
        assert string.contains(alarm.text, name_of(measure))
          as { why <> ": the alarm names the measure" }
      })
    })
  })
}
