//// The ring of health reports the dashboard has seen: pure rules over values,
//// no clock and no process. Expected values are the ring's rules: a report is
//// kept once, by (folder, generation, seq); at most 720 samples and none an
//// hour old; a new folder, a new generation or a gap of 15 s cuts the line; and
//// the log rise is a difference of the counts of one server start (one folder),
//// from the server's start when the window holds it.

import genesis_prime/platform/health/report.{
  type Counts, type Report, Counts, Report,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import tools/dashboard/history.{type History, type Rise, Rise}
import tools/owned_test

/// The gap that cuts a line, as the poller gives it: `host_reading`'s 15 s.
const break_ms = 15_000

/// A report with the sequence number `seq` and the values that follow from it.
fn report_of(generation: Int, seq: Int) -> Report {
  Report(
    generation:,
    seq:,
    uptime_ms: seq * 5000,
    busy_share: Some(0.1),
    memory_bytes: 1000 + seq,
    processes: 100 + seq,
    log: Some(Counts(warning: 0, error: 0, critical_or_worse: 0)),
    tree: None,
  )
}

fn recorded(
  into ring: History,
  folder folder: String,
  report report: Report,
  at at: Int,
) -> History {
  history.record(
    history: ring,
    folder:,
    report:,
    at_ms: at,
    break_after_ms: break_ms,
  )
}

/// One record: the folder, the generation, the sequence number and the time.
type Seen {
  Seen(folder: String, generation: Int, seq: Int, at: Int)
}

fn ring_of(seen: List(Seen)) -> History {
  list.fold(seen, history.empty(), fn(ring, one) {
    recorded(ring, one.folder, report_of(one.generation, one.seq), one.at)
  })
}

/// Each segment as its folder, its generation and the sequence numbers of its
/// samples, oldest first.
fn shape(ring: History) -> List(#(String, Int, List(Int))) {
  list.map(ring.segments, fn(segment) {
    #(
      segment.folder,
      segment.generation,
      list.map(segment.samples, fn(sample) { sample.seq }),
    )
  })
}

fn seqs(ring: History) -> List(Int) {
  list.map(history.samples(ring), fn(sample) { sample.seq })
}

type ShapeRow {
  ShapeRow(
    name: String,
    seen: List(Seen),
    shape: List(#(String, Int, List(Int))),
  )
}

pub fn the_history_keeps_each_report_once_and_ignores_an_older_one_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    ShapeRow(
      "the next report is added",
      [Seen("a", 1, 1, 0), Seen("a", 1, 2, 5000)],
      [
        #("a", 1, [1, 2]),
      ],
    ),
    ShapeRow(
      "the same (folder, generation, seq) twice is one sample",
      [
        Seen("a", 1, 1, 0),
        Seen("a", 1, 1, 5000),
      ],
      [#("a", 1, [1])],
    ),
    ShapeRow(
      "the same generation and seq under a new folder is a new segment",
      [
        Seen("a", 1, 1, 0),
        Seen("b", 1, 1, 5000),
      ],
      [#("a", 1, [1]), #("b", 1, [1])],
    ),
    ShapeRow(
      "an older seq under the same folder is ignored",
      [
        Seen("a", 1, 3, 0),
        Seen("a", 1, 2, 5000),
      ],
      [#("a", 1, [3])],
    ),
    ShapeRow(
      "a lower generation under the same folder is ignored",
      [
        Seen("a", 2, 1, 0),
        Seen("a", 1, 9, 5000),
      ],
      [#("a", 2, [1])],
    ),
    ShapeRow(
      "an ignored report leaves the next one in the same line",
      [
        Seen("a", 1, 2, 0),
        Seen("a", 1, 1, 5000),
        Seen("a", 1, 3, 10_000),
      ],
      [#("a", 1, [2, 3])],
    ),
  ]
  list.each(rows, fn(row) {
    assert shape(ring_of(row.seen)) == row.shape as row.name
  })
}

pub fn the_history_holds_at_most_720_samples_and_none_an_hour_old_test() -> Nil {
  use <- owned_test.run(5000)
  // The count: 1 s apart, so 721 samples span 12 min and only the count cuts.
  let every_second = fn(count) {
    int.range(from: 1, to: count + 1, with: history.empty(), run: fn(ring, seq) {
      recorded(ring, "a", report_of(1, seq), { seq - 1 } * 1000)
    })
  }
  let full = every_second(720)
  assert list.length(history.samples(full)) == 720 as "720 samples are kept"
  assert list.first(seqs(full)) == Ok(1) as "the oldest of 720 is the first"
  let over = every_second(721)
  assert list.length(history.samples(over)) == 720
    as "the 721st sample drops one"
  assert list.first(seqs(over)) == Ok(2) as "the one dropped is the oldest"
  assert list.last(seqs(over)) == Ok(721) as "the newest is kept"

  // The age: a sample is dropped when the report that follows it is an hour
  // later or more.
  let ages = [
    #("an age of 3,599,999 ms is kept", 3_599_999, [1, 2]),
    #("an age of 3,600,000 ms is dropped", 3_600_000, [2]),
  ]
  list.each(ages, fn(row) {
    let ring =
      history.empty()
      |> recorded("a", report_of(1, 1), 0)
      |> recorded("a", report_of(1, 2), row.1)
    assert seqs(ring) == row.2 as row.0
  })
}

pub fn a_new_folder_a_new_generation_or_a_gap_of_15_seconds_cuts_the_line_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    ShapeRow(
      "a gap of 14,999 ms does not cut",
      [
        Seen("a", 1, 1, 0),
        Seen("a", 1, 2, 14_999),
      ],
      [#("a", 1, [1, 2])],
    ),
    ShapeRow(
      "a gap of 15,000 ms cuts",
      [
        Seen("a", 1, 1, 0),
        Seen("a", 1, 2, 15_000),
      ],
      [#("a", 1, [1]), #("a", 1, [2])],
    ),
    ShapeRow(
      "a new generation in the same folder cuts",
      [
        Seen("a", 1, 1, 0),
        Seen("a", 2, 1, 5000),
      ],
      [#("a", 1, [1]), #("a", 2, [1])],
    ),
    ShapeRow("a new folder cuts", [Seen("a", 1, 1, 0), Seen("b", 1, 1, 5000)], [
      #("a", 1, [1]),
      #("b", 1, [1]),
    ]),
  ]
  list.each(rows, fn(row) {
    assert shape(ring_of(row.seen)) == row.shape as row.name
  })
}

/// A report with the uptime and counts given.
fn counted(
  generation generation: Int,
  seq seq: Int,
  uptime uptime_ms: Int,
  log log: Option(Counts),
) -> Report {
  Report(..report_of(generation, seq), uptime_ms:, log:)
}

fn counts(warning: Int, error: Int, critical_or_worse: Int) -> Option(Counts) {
  Some(Counts(warning:, error:, critical_or_worse:))
}

type RiseRow {
  RiseRow(name: String, ring: History, now: Int, rise: Option(Rise))
}

pub fn a_log_rise_counts_from_the_server_start_when_the_window_holds_it_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    // The server's uptime is inside the window: the counts began at 0 at its
    // start, so the rise is the newest counts, over the uptime.
    RiseRow(
      "uptime inside the window counts from 0",
      history.empty()
        |> recorded("a", counted(1, 1, 90_000, counts(2, 1, 0)), 100_000)
        |> recorded("a", counted(1, 2, 95_000, counts(3, 1, 0)), 105_000),
      105_000,
      Some(Rise(warning: 3, error: 1, critical_or_worse: 0, span_ms: 95_000)),
    ),
    // The uptime is beyond the window and the ring reaches back to its start:
    // the baseline is the oldest sample.
    RiseRow(
      "uptime beyond the window, the ring reaching the window start",
      history.empty()
        |> recorded("a", counted(1, 1, 10_000_000, counts(5, 0, 0)), 0)
        |> recorded("a", counted(1, 2, 13_599_000, counts(9, 2, 1)), 3_599_000),
      3_599_000,
      Some(Rise(warning: 4, error: 2, critical_or_worse: 1, span_ms: 3_599_000)),
    ),
    // The ring starts later than the window: the shorter span is the one named.
    RiseRow(
      "the ring starting later than the window names the shorter span",
      history.empty()
        |> recorded("a", counted(1, 1, 50_000_000, counts(5, 1, 0)), 1_000_000)
        |> recorded("a", counted(1, 2, 50_300_000, counts(6, 1, 0)), 1_300_000),
      1_300_000,
      Some(Rise(warning: 1, error: 0, critical_or_worse: 0, span_ms: 300_000)),
    ),
    // A new generation in the same folder: the same VM, so the count goes on.
    RiseRow(
      "a new generation in the same folder continues the count",
      history.empty()
        |> recorded("a", counted(1, 1, 9_000_000, counts(4, 1, 0)), 0)
        |> recorded("a", counted(2, 1, 9_010_000, counts(6, 1, 0)), 10_000),
      10_000,
      Some(Rise(warning: 2, error: 0, critical_or_worse: 0, span_ms: 10_000)),
    ),
    // A new folder is a new VM: its counts began at 0, the old folder's count
    // is no baseline.
    RiseRow(
      "a new folder counts from 0",
      history.empty()
        |> recorded("a", counted(1, 1, 8_000_000, counts(9, 9, 9)), 0)
        |> recorded("b", counted(1, 1, 5000, counts(1, 0, 0)), 10_000),
      10_000,
      Some(Rise(warning: 1, error: 0, critical_or_worse: 0, span_ms: 5000)),
    ),
    // Counts that cannot be vouched for are no rise and no claim.
    RiseRow(
      "a newest sample with no counts gives no rise",
      history.empty()
        |> recorded("a", counted(1, 1, 90_000, counts(2, 0, 0)), 100_000)
        |> recorded("a", counted(1, 2, 95_000, None), 105_000),
      105_000,
      None,
    ),
    // A baseline sample with no counts is passed over for the next one.
    RiseRow(
      "an oldest sample with no counts is not the baseline",
      history.empty()
        |> recorded("a", counted(1, 1, 10_000_000, None), 0)
        |> recorded("a", counted(1, 2, 10_005_000, counts(5, 0, 0)), 5000)
        |> recorded("a", counted(1, 3, 10_010_000, counts(7, 0, 0)), 10_000),
      10_000,
      Some(Rise(warning: 2, error: 0, critical_or_worse: 0, span_ms: 5000)),
    ),
    // The newest sample is an hour old at the time asked: no claim about the
    // last hour.
    RiseRow(
      "a newest sample an hour old gives no rise",
      history.empty()
        |> recorded("a", counted(1, 1, 90_000, counts(2, 0, 0)), 0),
      3_600_000,
      None,
    ),
    RiseRow("no sample gives no rise", history.empty(), 0, None),
  ]
  list.each(rows, fn(row) {
    assert history.log_rise(history: row.ring, now_ms: row.now) == row.rise
      as row.name
  })
}
