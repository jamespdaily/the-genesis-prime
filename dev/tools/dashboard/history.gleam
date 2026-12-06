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

import genesis_prime/platform/health/report.{type Counts, type Report, Counts}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order.{Eq, Gt, Lt}
import gleam/result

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

/// How far back the history reaches. A guess: an hour shows a restart, a slow
/// climb and a busy spell, and no view of the dashboard has asked for more.
pub const window_ms = 3_600_000

/// How many samples the history keeps. A guess: the server's sampler writes a
/// report every 5 s, so an hour is 720 and the charts need no thinning.
pub const max_samples = 720

/// No sample.
pub fn empty() -> History {
  History(segments: [])
}

/// What `record` does with a report next to the newest sample.
type Placing {
  Ignore
  Extend
  Cut
}

/// The ring after a report read from the sitting folder `folder`, first seen at
/// `at_ms`. A report that is not newer than the newest sample of its folder is
/// left out; one that starts a new folder or a new generation, or follows a gap
/// of `break_after_ms`, starts a new segment.
pub fn record(
  history history: History,
  folder folder: String,
  report report: Report,
  at_ms at_ms: Int,
  break_after_ms break_after_ms: Int,
) -> History {
  let sample =
    Sample(
      at_ms:,
      generation: report.generation,
      seq: report.seq,
      uptime_ms: report.uptime_ms,
      busy_share: report.busy_share,
      memory_bytes: report.memory_bytes,
      processes: report.processes,
      log: report.log,
    )
  let own = Segment(folder:, generation: sample.generation, samples: [sample])
  let segments = case list.reverse(history.segments) {
    [] -> [own]
    [newest, ..older] ->
      case placing(newest, sample, folder, break_after_ms) {
        Ignore -> history.segments
        Cut -> list.append(history.segments, [own])
        Extend ->
          list.reverse([
            Segment(..newest, samples: list.append(newest.samples, [sample])),
            ..older
          ])
      }
  }
  History(segments: kept(segments, now_ms: at_ms))
}

/// Where a sample read from `folder` goes next to the newest segment.
fn placing(
  newest: Segment,
  sample: Sample,
  folder: String,
  break_after_ms: Int,
) -> Placing {
  use <- bool.guard(when: folder != newest.folder, return: Cut)
  case int.compare(sample.generation, newest.generation) {
    Lt -> Ignore
    Gt -> Cut
    Eq ->
      case list.last(newest.samples) {
        Error(Nil) -> Extend
        Ok(last) ->
          case sample.seq <= last.seq {
            True -> Ignore
            False ->
              case sample.at_ms - last.at_ms >= break_after_ms {
                True -> Cut
                False -> Extend
              }
          }
      }
  }
}

/// The segments without the samples that are `window_ms` old or older at
/// `now_ms`, and without the oldest samples beyond `max_samples`.
fn kept(segments: List(Segment), now_ms now_ms: Int) -> List(Segment) {
  let young =
    list.filter_map(segments, fn(segment) {
      let samples =
        list.filter(segment.samples, fn(sample) {
          now_ms - sample.at_ms < window_ms
        })
      case samples {
        [] -> Error(Nil)
        [_, ..] -> Ok(Segment(..segment, samples:))
      }
    })
  let total =
    list.fold(young, 0, fn(sum, segment) { sum + list.length(segment.samples) })
  drop_oldest(young, count: total - max_samples)
}

/// The segments without their `count` oldest samples.
fn drop_oldest(segments: List(Segment), count count: Int) -> List(Segment) {
  use <- bool.guard(when: count <= 0, return: segments)
  case segments {
    [] -> []
    [first, ..rest] -> {
      let size = list.length(first.samples)
      case size <= count {
        True -> drop_oldest(rest, count: count - size)
        False -> [
          Segment(..first, samples: list.drop(first.samples, count)),
          ..rest
        ]
      }
    }
  }
}

/// The segments of the window ending at `now_ms`: the samples that are less than
/// `window_ms` old, and the segments that keep one.
pub fn window(history history: History, now_ms now_ms: Int) -> List(Segment) {
  kept(history.segments, now_ms:)
}

/// Every sample, oldest first.
pub fn samples(history history: History) -> List(Sample) {
  list.flat_map(history.segments, fn(segment) { segment.samples })
}

/// The newest `count` samples of the newest segment, newest first.
pub fn latest(history history: History, count count: Int) -> List(Sample) {
  case list.last(history.segments) {
    Error(Nil) -> []
    Ok(segment) -> list.take(list.reverse(segment.samples), count)
  }
}

/// How far the log counts rose in the window ending at `now_ms`, for the newest
/// folder: from 0 when the server started inside the window, else from the
/// oldest sample of that folder with counts inside it. None when the newest
/// sample has no counts or is a window old or older, or when no earlier sample
/// gives a baseline.
pub fn log_rise(history history: History, now_ms now_ms: Int) -> Option(Rise) {
  use segment <- option.then(option.from_result(list.last(history.segments)))
  use newest <- option.then(option.from_result(list.last(segment.samples)))
  use <- bool.guard(when: now_ms - newest.at_ms >= window_ms, return: None)
  use counts <- option.then(newest.log)
  let started_in_window = now_ms - newest.at_ms + newest.uptime_ms < window_ms
  let baseline = case started_in_window {
    True -> Ok(Baseline(counts: Counts(0, 0, 0), uptime_ms: 0))
    False -> oldest_baseline(history, segment.folder, now_ms)
  }
  case baseline {
    Error(Nil) -> None
    Ok(from) ->
      Some(Rise(
        warning: counts.warning - from.counts.warning,
        error: counts.error - from.counts.error,
        critical_or_worse: counts.critical_or_worse
          - from.counts.critical_or_worse,
        span_ms: newest.uptime_ms - from.uptime_ms,
      ))
  }
}

/// The counts a rise is measured from, and the server's uptime when they were
/// written.
type Baseline {
  Baseline(counts: Counts, uptime_ms: Int)
}

/// The oldest sample with counts, before the newest, that is inside the window
/// and of the folder `folder`.
fn oldest_baseline(
  history: History,
  folder: String,
  now_ms: Int,
) -> Result(Baseline, Nil) {
  let of_folder =
    history.segments
    |> list.filter(fn(segment) { segment.folder == folder })
    |> list.flat_map(fn(segment) { segment.samples })
  of_folder
  |> list.reverse
  |> list.drop(1)
  |> list.reverse
  |> list.find_map(fn(sample) {
    use <- bool.guard(
      when: now_ms - sample.at_ms >= window_ms,
      return: Error(Nil),
    )
    sample.log
    |> option.to_result(Nil)
    |> result.map(fn(counts) { Baseline(counts:, uptime_ms: sample.uptime_ms) })
  })
}
