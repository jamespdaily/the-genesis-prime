//// What the dashboard has seen of the play server's health reports: a bounded
//// ring of samples, each report once, kept in the poller's latest reading.
////
//// ```text
//// report (folder, generation, seq) ──record(at_ms)──► ring of segments of samples
////                                                      │ a segment ends at a new folder,
////                                                      │ a new generation or a gap
////                                                      ▼
////                                  charts draw one line per segment; log_rise counts a
////                                  folder's rise in the window
//// ```

import genesis_prime/platform/health/report.{type Counts, type Report}
import gleam/option.{type Option}

/// One health report as the dashboard saw it first: `at_ms` is the dashboard's
/// own monotonic clock.
pub type Sample {
  Sample(
    at_ms: Int,
    generation: Int,
    seq: Int,
    uptime_ms: Int,
    busy_share: Option(Float),
    memory_bytes: Int,
    processes: Int,
    log: Option(Counts),
  )
}

/// A run of samples drawn as one line: one folder, one generation, no gap
/// between two samples. Samples are oldest first.
pub type Segment {
  Segment(folder: String, generation: Int, samples: List(Sample))
}

/// The ring: segments, oldest first.
pub type History {
  History(segments: List(Segment))
}

/// What the log counts rose by since the window began or the server started.
pub type Rise {
  Rise(warning: Int, error: Int, critical_or_worse: Int, span_ms: Int)
}

/// No sample.
pub fn empty() -> History {
  History(segments: [])
}

/// The ring after a report read from the sitting folder `folder`, first seen at
/// `at_ms`.
pub fn record(
  history history: History,
  folder folder: String,
  report report: Report,
  at_ms at_ms: Int,
  break_after_ms break_after_ms: Int,
) -> History {
  let _ = #(history, folder, report, at_ms, break_after_ms)
  panic as "history.record is not built yet"
}

/// Every sample, oldest first.
pub fn samples(history history: History) -> List(Sample) {
  let _ = history
  panic as "history.samples is not built yet"
}

/// The newest `count` samples of the newest segment, newest first.
pub fn latest(history history: History, count count: Int) -> List(Sample) {
  let _ = #(history, count)
  panic as "history.latest is not built yet"
}

/// How far the log counts rose in the window ending at `now_ms`, for the newest
/// folder; none when the newest sample has no counts.
pub fn log_rise(history history: History, now_ms now_ms: Int) -> Option(Rise) {
  let _ = #(history, now_ms)
  panic as "history.log_rise is not built yet"
}
