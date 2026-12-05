//// The health report the play server writes every 5 seconds, as pure functions: the report
//// and its text, the record that frames the text with a checksum, `latest` that reads a
//// file's text back, the busy share of two scheduler readings, and what a run of failed
//// writes says. Nothing here reads the clock or the disk.

import genesis_prime/platform/health/tree.{type Counted, type Tree, Counted}
import gleam/bit_array
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

@external(erlang, "erlang", "crc32")
fn crc32(bytes: BitArray) -> Int

/// The report's version: a record of another version is no report.
pub const version = 1

/// The log lines the handler has counted since it was installed in this VM.
pub type Counts {
  Counts(warning: Int, error: Int, critical_or_worse: Int)
}

/// One report. `log` is `None` while the counts cannot be vouched for; `tree` is `None` while
/// no supervisor is watched.
pub type Report {
  Report(
    generation: Int,
    seq: Int,
    uptime_ms: Int,
    busy_share: Option(Float),
    memory_bytes: Int,
    processes: Int,
    log: Option(Counts),
    tree: Option(Tree),
  )
}

/// The report as compact JSON text. Every value is a number or null; no field holds text.
pub fn encode(report: Report) -> String {
  json.object([
    #("v", json.int(version)),
    #("generation", json.int(report.generation)),
    #("seq", json.int(report.seq)),
    #("uptime_ms", json.int(report.uptime_ms)),
    #("busy_share", json.nullable(report.busy_share, json.float)),
    #("memory_bytes", json.int(report.memory_bytes)),
    #("processes", json.int(report.processes)),
    #(
      "log",
      json.nullable(report.log, fn(counts) {
        json.object([
          #("warning", json.int(counts.warning)),
          #("error", json.int(counts.error)),
          #("critical_or_worse", json.int(counts.critical_or_worse)),
        ])
      }),
    ),
    #("tree", json.nullable(report.tree, tree_json)),
  ])
  |> json.to_string
}

/// The tree as an object of the watched supervisors, in the order of `tree.all`: each a null or
/// its two counts.
fn tree_json(entries: Tree) -> Json {
  json.object(
    list.filter_map(tree.all(), fn(key) {
      dict.get(entries, key)
      |> result.map(fn(entry) {
        #(tree.key(key), json.nullable(entry, counted_json))
      })
    }),
  )
}

fn counted_json(counted: Counted) -> Json {
  json.object([
    #("active", json.int(counted.active)),
    #("restarts", json.int(counted.restarts)),
  ])
}

fn counts_decoder() -> decode.Decoder(Counts) {
  use warning <- decode.field("warning", decode.int)
  use error <- decode.field("error", decode.int)
  use critical_or_worse <- decode.field("critical_or_worse", decode.int)
  decode.success(Counts(warning:, error:, critical_or_worse:))
}

fn counted_decoder() -> decode.Decoder(Counted) {
  use active <- decode.field("active", decode.int)
  use restarts <- decode.field("restarts", decode.int)
  decode.success(Counted(active:, restarts:))
}

/// The tree an object holds: a name that is no watched supervisor, a count that is not a number
/// and an entry that is neither null nor an object refuse the whole report.
fn tree_decoder() -> decode.Decoder(Tree) {
  decode.dict(decode.string, decode.optional(counted_decoder()))
  |> decode.then(fn(named) {
    let keyed =
      list.try_map(dict.to_list(named), fn(entry) {
        tree.from_key(entry.0)
        |> result.map(fn(key) { #(key, entry.1) })
      })
    case keyed {
      Ok(entries) -> decode.success(dict.from_list(entries))
      Error(Nil) -> decode.failure(dict.new(), "a supervisor the report lists")
    }
  })
}

/// The report and its version, as the JSON holds them. The share is a float, as the server writes it: gleam_json
/// encodes 0.0 and 1.0 with their point, and the Erlang reader gives them back as floats (measured).
fn versioned_decoder() -> decode.Decoder(#(Int, Report)) {
  let share = decode.float
  use v <- decode.field("v", decode.int)
  use generation <- decode.field("generation", decode.int)
  use seq <- decode.field("seq", decode.int)
  use uptime_ms <- decode.field("uptime_ms", decode.int)
  use busy_share <- decode.field("busy_share", decode.optional(share))
  use memory_bytes <- decode.field("memory_bytes", decode.int)
  use processes <- decode.field("processes", decode.int)
  use log <- decode.field("log", decode.optional(counts_decoder()))
  // A record written before the tree was added has no `tree`: it reads as no tree.
  use tree <- decode.optional_field(
    "tree",
    None,
    decode.optional(tree_decoder()),
  )
  decode.success(#(
    v,
    Report(
      generation:,
      seq:,
      uptime_ms:,
      busy_share:,
      memory_bytes:,
      processes:,
      log:,
      tree:,
    ),
  ))
}

/// The report a JSON text holds, or an error when it is not a report of this version.
pub fn decode(text: String) -> Result(Report, Nil) {
  case json.parse(text, versioned_decoder()) {
    Ok(#(v, report)) if v == version -> Ok(report)
    _ -> Error(Nil)
  }
}

/// The 8 lowercase hex digits of the CRC-32 (ISO-HDLC) of a text's bytes. Measured:
/// `erlang:crc32(<<"123456789">>)` is 0xCBF43926.
fn checksum(text: String) -> String {
  crc32(bit_array.from_string(text))
  |> int.to_base16
  |> string.lowercase
  |> string.pad_start(to: 8, with: "0")
}

/// The record that holds this JSON text: its checksum, a space, the text and a newline.
pub fn frame(json: String) -> String {
  checksum(json) <> " " <> json <> "\n"
}

/// The JSON text of a record, or an error when the text is not exactly one whole record: the
/// checksum of the text between the first space and the one final newline must be the 8 digits
/// before the space.
pub fn unframe(text: String) -> Result(String, Nil) {
  use line <- result.try(case string.ends_with(text, "\n") {
    True -> Ok(string.drop_end(text, 1))
    False -> Error(Nil)
  })
  use #(crc, json) <- result.try(string.split_once(line, " "))
  case crc == checksum(json) {
    True -> Ok(json)
    False -> Error(Nil)
  }
}

/// The report the whole text of the file holds, or none: the text must be exactly one record
/// whose checksum matches its JSON and whose JSON is a report of this version. A cut, empty,
/// mixed or trailing-bytes text is none.
///
/// What a reader does with the result is not decided here: a none never replaces a report the
/// reader already shows; a report is fresh only when it differs from the reader's previous one
/// (`seq` or `uptime_ms`), never when a counter rose, since a restarted VM starts `seq` at 1; a
/// report that has not changed for the reader's deadline, on the reader's own monotonic clock,
/// is stale; a none or an unreadable file does not reset that deadline. A whole older record,
/// which a late write from a killed sampler can leave, passes here and reads as changed.
pub fn latest(text: String) -> Option(Report) {
  unframe(text)
  |> result.try(decode)
  |> option.from_result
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

/// The normal schedulers of a reading that are online: the call also returns the dirty
/// schedulers' entries (measured: 24 entries on 12 normal schedulers) and offline normal
/// schedulers keep counting, so the ids above `online` are left out.
fn online_times(reading: Reading) -> dict.Dict(Int, #(Int, Int)) {
  option.unwrap(reading.times, [])
  |> list.filter(fn(entry) { entry.0 >= 1 && entry.0 <= reading.online })
  |> list.map(fn(entry) { #(entry.0, #(entry.1, entry.2)) })
  |> dict.from_list
}

/// The schedulers of both readings that count: online in both, with their times in each.
pub fn paired(earlier: Reading, later: Reading) -> List(Pair) {
  let after = online_times(later)
  online_times(earlier)
  |> dict.to_list
  |> list.filter_map(fn(entry) {
    let #(id, before) = entry
    dict.get(after, id)
    |> result.map(fn(after) { Pair(id:, before:, after:) })
  })
}

/// The share of the schedulers' time that was in use between two readings, or none: the sum of
/// the active time passed over the sum of the time passed, over the schedulers in both
/// readings (a pooled ratio, not the mean of each scheduler's). None when there is no earlier
/// reading, either reading is none, no scheduler is in both, no time passed, the active time
/// went down or the result is above 1.0. The unit of the times is OTP's, undefined and valid
/// for one VM only, so only this ratio leaves the sampler.
pub fn busy_share(earlier: Option(Reading), later: Reading) -> Option(Float) {
  case earlier {
    None -> None
    Some(earlier) -> {
      let pairs = paired(earlier, later)
      let sum = fn(of: fn(Pair) -> Int) { int.sum(list.map(pairs, of)) }
      let active = sum(fn(pair) { { pair.after.0 } - { pair.before.0 } })
      let total = sum(fn(pair) { { pair.after.1 } - { pair.before.1 } })
      let share = int.to_float(active) /. int.to_float(total)
      case pairs, total > 0 && active >= 0 && share <=. 1.0 {
        [], _ | _, False -> None
        _, True -> Some(share)
      }
    }
  }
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
pub fn after_attempt(streak: Streak, written: Bool) -> #(Streak, Notice) {
  case streak, written {
    Writing, True -> #(Writing, NoNotice)
    Writing, False -> #(Failing, FirstFailure)
    Failing, False -> #(Failing, NoNotice)
    Failing, True -> #(Writing, WritingAgain)
  }
}
