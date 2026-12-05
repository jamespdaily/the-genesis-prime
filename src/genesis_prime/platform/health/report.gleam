//// The health report the play server writes every 5 seconds, as pure functions: the report
//// and its text, the record that frames the text with a checksum, `latest` that reads a
//// file's text back, the busy share of two scheduler readings, and what a run of failed
//// writes says. Nothing here reads the clock or the disk.

import gleam/option.{type Option, None}

/// The report's version: a record of another version is no report.
pub const version = 1

/// The log lines the handler has counted since it was installed in this VM.
pub type Counts {
  Counts(warning: Int, error: Int, critical_or_worse: Int)
}

/// One report. `log` is `None` while the counts cannot be vouched for.
pub type Report {
  Report(
    generation: Int,
    seq: Int,
    uptime_ms: Int,
    busy_share: Option(Float),
    memory_bytes: Int,
    processes: Int,
    log: Option(Counts),
  )
}

/// The report as compact JSON text.
pub fn encode(_report: Report) -> String {
  ""
}

/// The report a JSON text holds, or an error when it is not a report of this version.
pub fn decode(_text: String) -> Result(Report, Nil) {
  Error(Nil)
}

/// The record that holds this JSON text.
pub fn frame(_json: String) -> String {
  ""
}

/// The JSON text of a record, or an error when the text is not exactly one whole record.
pub fn unframe(_text: String) -> Result(String, Nil) {
  Error(Nil)
}

/// The report the whole text of the file holds, or none.
pub fn latest(_text: String) -> Option(Report) {
  None
}

/// One reading of the schedulers: how many normal schedulers are online, and each scheduler's
/// id, active time and total time, or none while the runtime has no valid sample.
pub type Reading {
  Reading(online: Int, times: Option(List(#(Int, Int, Int))))
}

/// One scheduler that is in both readings: its id and its (active, total) times in each.
pub type Pair {
  Pair(id: Int, before: #(Int, Int), after: #(Int, Int))
}

/// The schedulers of both readings that count.
pub fn paired(_earlier: Reading, _later: Reading) -> List(Pair) {
  []
}

/// The share of the schedulers' time that was in use between two readings, or none.
pub fn busy_share(
  _earlier: Option(Reading),
  _later: Reading,
) -> Option(Float) {
  None
}

/// Whether the last write of the file succeeded.
pub type Streak {
  Writing
  Failing
}

/// What a write's end says to the log.
pub type Notice {
  NoNotice
  FirstFailure
  WritingAgain
}

/// The streak after a write that did or did not succeed, and what to say.
pub fn after_attempt(
  _streak: Streak,
  _written: Bool,
) -> #(Streak, Notice) {
  #(Writing, NoNotice)
}
