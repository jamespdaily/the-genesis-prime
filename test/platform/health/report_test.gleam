//// The health report's pure functions (`genesis_prime/platform/health/report`): the busy share
//// of two scheduler readings, the report's text, the record's frame and `latest`, which reads a
//// whole file back as a report only when it is exactly one good record. The dashboard is a
//// development tool, so the client has no say: expected values come from OTP's documented
//// behaviour (`erlang:statistics(scheduler_wall_time)`, `erlang:crc32/1`) and from the design on
//// the step's design (comment "Design"), named in each test.

import genesis_prime/platform/health/report.{
  type Counts, type Reading, type Report, Counts, Failing, FirstFailure,
  NoNotice, Pair, Reading, Report, Writing, WritingAgain,
}
import genesis_prime/platform/health/tree.{type Tree, Counted}
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import qcheck
import simplifile
import support/health_support
import tools/owned_test

/// A reading of normal schedulers: each id with its active and total time.
fn reading(online: Int, times: List(#(Int, Int, Int))) -> Reading {
  Reading(online:, times: Some(times))
}

/// The ids 1 to `last`.
fn upto(last: Int) -> List(Int) {
  int.range(from: 1, to: last + 1, with: [], run: fn(all, id) { [id, ..all] })
  |> list.reverse
}

/// A report with every field filled.
fn a_report() -> Report {
  Report(
    generation: 2,
    seq: 12,
    uptime_ms: 61_000,
    busy_share: Some(0.25),
    memory_bytes: 93_211_234,
    processes: 412,
    log: Some(Counts(warning: 3, error: 1, critical_or_worse: 0)),
    tree: None,
  )
}

fn whole(report: Report) -> String {
  report.frame(report.encode(report))
}

// ── Busy share ──────────────────────────────────────────────────────────────

/// Source: OTP `erlang:statistics(scheduler_wall_time)`: active and total time of each
/// scheduler, whose ratio between two readings is the share of the time in use; the design's
/// "The report" says the pooled ratio (the sums over the ids in both readings), not a mean.
pub fn busy_share_is_the_active_time_passed_over_the_time_passed_between_two_readings_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    #(
      "one scheduler: 20 of 40 time units",
      reading(1, [#(1, 30, 100)]),
      reading(1, [#(1, 50, 140)]),
      0.5,
    ),
    // Scheduler 1 was busy all of its 10 units, scheduler 2 none of its 90: the mean of the
    // two ratios is 0.5, the pooled ratio 10 of 100.
    #(
      "two schedulers: the pooled ratio, not the mean of the two",
      reading(2, [#(1, 0, 0), #(2, 0, 0)]),
      reading(2, [#(1, 10, 10), #(2, 0, 90)]),
      0.1,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, earlier, later, expected) = row
    assert report.busy_share(Some(earlier), later) == Some(expected) as name
  })
}

/// Source: the design's "Null, only these", and OTP's documentation of the reading: `undefined`
/// while the flag is not active, and a unit that "can be subject to change".
pub fn busy_share_is_none_and_never_a_division_error_when_a_reading_cannot_give_one_test() -> Nil {
  use <- owned_test.run(30_000)
  let one = reading(1, [#(1, 100, 1000)])
  let none_yet = Reading(online: 1, times: None)
  let rows = [
    #("no earlier reading", None, one),
    #("the earlier reading is none", Some(none_yet), one),
    #("the later reading is none", Some(one), none_yet),
    #(
      "no scheduler in both",
      Some(reading(2, [#(1, 100, 1000)])),
      reading(2, [#(2, 200, 2000)]),
    ),
    #("elapsed time zero", Some(one), reading(1, [#(1, 150, 1000)])),
    #("elapsed time negative", Some(one), reading(1, [#(1, 150, 900)])),
    #("active time decreasing", Some(one), reading(1, [#(1, 50, 1100)])),
    #(
      "both decreasing: two negative deltas must not give a plausible share",
      Some(one),
      reading(1, [#(1, 50, 900)]),
    ),
    #("a result above 1.0", Some(one), reading(1, [#(1, 300, 1100)])),
  ]
  assert report.busy_share(Some(one), reading(1, [#(1, 150, 1100)]))
    == Some(0.5)
    as "control: a good pair gives its share, so each none below is the rule and not a function that gives none"
  list.each(rows, fn(row) {
    let #(name, earlier, later) = row
    assert report.busy_share(earlier, later) == None as name
  })
}

/// Source: measured 24 entries on 12 normal schedulers (the dirty schedulers' entries come
/// with them), and `dev/load/load_sample_ffi.erl` `scheduler_time`, which keeps the ids up to
/// `schedulers_online`.
pub fn only_normal_schedulers_online_in_both_readings_are_paired_and_counted_test() -> Nil {
  use <- owned_test.run(30_000)
  let entries = fn(active: Int) {
    list.map(upto(24), fn(id) { #(id, active, active * 10) })
  }
  let ids = fn(pairs: List(report.Pair)) {
    list.map(pairs, fn(pair) { pair.id }) |> list.sort(int.compare)
  }
  let twelve = upto(12)
  let four = upto(4)
  // 24 entries on 12 normal schedulers keep the 12.
  assert ids(report.paired(reading(12, entries(1)), reading(12, entries(2))))
    == twelve
    as "24 entries on 12 schedulers keep 12"
  // With 4 online, the same 24 entries keep 4.
  assert ids(report.paired(reading(4, entries(1)), reading(4, entries(2))))
    == four
    as "with schedulers_online 4 keep 4"
  // An id above the online count in either reading is dropped.
  assert ids(report.paired(reading(12, entries(1)), reading(4, entries(2))))
    == four
    as "an id above the later reading's online count is dropped"
  assert ids(report.paired(reading(4, entries(1)), reading(12, entries(2))))
    == four
    as "an id above the earlier reading's online count is dropped"
  // An id in one reading only is dropped.
  assert ids(report.paired(
      reading(3, [#(1, 1, 10), #(2, 1, 10)]),
      reading(3, [#(2, 2, 20), #(3, 2, 20)]),
    ))
    == [2]
    as "an id in one reading only is dropped"
  // Ids pair across readings: the earlier and the later time of one id sit together.
  assert report.paired(
      reading(3, [#(2, 1, 10), #(1, 5, 50)]),
      reading(3, [#(1, 6, 60), #(2, 2, 20)]),
    )
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
    == [
      Pair(id: 1, before: #(5, 50), after: #(6, 60)),
      Pair(id: 2, before: #(1, 10), after: #(2, 20)),
    ]
    as "the two times of one id are paired"
}

// ── The report's text ───────────────────────────────────────────────────────

fn counts_generator() -> qcheck.Generator(Option(Counts)) {
  qcheck.map(
    qcheck.option_from(qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 1_000_000),
      qcheck.bounded_int(from: 0, to: 1_000_000),
      qcheck.bounded_int(from: 0, to: 1_000_000),
    )),
    fn(drawn) {
      option.map(drawn, fn(counts) {
        Counts(warning: counts.0, error: counts.1, critical_or_worse: counts.2)
      })
    },
  )
}

/// A tree whose every entry is null or has counts, or no tree.
fn tree_generator() -> qcheck.Generator(Option(Tree)) {
  let entry =
    qcheck.option_from(
      qcheck.map(
        qcheck.tuple2(
          qcheck.bounded_int(from: 0, to: 1_000_000),
          qcheck.bounded_int(from: 0, to: 1_000_000),
        ),
        fn(drawn) { Counted(active: drawn.0, restarts: drawn.1) },
      ),
    )
  qcheck.map(
    qcheck.option_from(qcheck.tuple5(entry, entry, entry, entry, entry)),
    fn(drawn) {
      option.map(drawn, fn(entries) {
        dict.from_list([
          #(tree.Store, entries.0),
          #(tree.Writers, entries.1),
          #(tree.Creatures, entries.2),
          #(tree.Units, entries.3),
          #(tree.Maps, entries.4),
        ])
      })
    },
  )
}

fn report_generator() -> qcheck.Generator(Report) {
  qcheck.return({
    use generation <- qcheck.parameter
    use seq <- qcheck.parameter
    use uptime_ms <- qcheck.parameter
    use busy_share <- qcheck.parameter
    use memory_bytes <- qcheck.parameter
    use processes <- qcheck.parameter
    use log <- qcheck.parameter
    use tree <- qcheck.parameter
    Report(
      generation:,
      seq:,
      uptime_ms:,
      busy_share:,
      memory_bytes:,
      processes:,
      log:,
      tree:,
    )
  })
  |> qcheck.apply(qcheck.bounded_int(from: 0, to: 1_000_000))
  |> qcheck.apply(qcheck.bounded_int(from: 0, to: 1_000_000_000))
  |> qcheck.apply(qcheck.bounded_int(from: 0, to: 1_000_000_000_000))
  |> qcheck.apply(qcheck.option_from(qcheck.bounded_float(from: 0.0, to: 1.0)))
  |> qcheck.apply(qcheck.bounded_int(from: 0, to: 1_000_000_000_000))
  |> qcheck.apply(qcheck.bounded_int(from: 0, to: 10_000_000))
  |> qcheck.apply(counts_generator())
  |> qcheck.apply(tree_generator())
}

/// Source: the design's "The report": the eight fields, each with its consumer; the ninth,
/// `tree`, is the recursive part the generator below builds.
pub fn a_report_encodes_to_its_fields_and_decodes_back_to_the_same_report_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.given(report_generator(), fn(report) {
    let text = report.encode(report)
    assert health_support.keys_of(text)
      == [
        "busy_share", "generation", "log", "memory_bytes", "processes", "seq",
        "tree", "uptime_ms", "v",
      ]
      as "the nine fields and no others, whether busy_share, log and tree are null or not"
    assert report.decode(text) == Ok(report)
      as "the text decodes back to the same report"
  })
}

/// Source: the open issue on the server's log, "The server's log never holds the database password, even when a
/// database connection crashes": no text in a report.
pub fn a_report_holds_only_numbers_and_the_fixed_field_names_test() -> Nil {
  use <- owned_test.run(30_000)
  let names = [
    "v", "generation", "seq", "uptime_ms", "busy_share", "memory_bytes",
    "processes", "log", "warning", "error", "critical_or_worse", "tree", "store",
    "writers", "creatures", "units", "maps", "active", "restarts",
  ]
  let full =
    dict.from_list([
      #(tree.Store, Some(Counted(active: 3, restarts: 0))),
      #(tree.Writers, Some(Counted(active: 1, restarts: 2))),
      #(tree.Creatures, Some(Counted(active: 2400, restarts: 1))),
      #(tree.Units, Some(Counted(active: 0, restarts: 0))),
      #(tree.Maps, Some(Counted(active: 5, restarts: 0))),
    ])
  list.each(
    [
      a_report(),
      Report(..a_report(), busy_share: None, log: None),
      Report(..a_report(), tree: Some(full)),
      Report(..a_report(), tree: Some(dict.insert(full, tree.Creatures, None))),
    ],
    fn(report) {
      let text = report.encode(report)
      assert string.contains(text, "\"seq\":")
        as "control: the text holds the field names, so the check below reads a real text"
      case report.tree {
        Some(_) -> {
          assert string.contains(text, "\"creatures\":")
            as "control: the text holds the tree's names, so the check below reads a real tree"
          Nil
        }
        None -> Nil
      }
      let without_names =
        list.fold(names, text, fn(text, name) {
          string.replace(text, "\"" <> name <> "\":", "")
        })
      assert !string.contains(without_names, "\"")
        as "no quote is left once the field names are taken out, so no value is text"
    },
  )
}

/// A record's JSON as an earlier server wrote it: eight fields, no `tree`.
const written_before_the_tree =
  "{\"v\":1,\"generation\":2,\"seq\":12,\"uptime_ms\":61000,\"busy_share\":0.25,\"memory_bytes\":93211234,\"processes\":412,\"log\":{\"warning\":3,\"error\":1,\"critical_or_worse\":0}"

/// Source: the encoder (`tree` is an object keyed by the report keys, each null or `active` and
/// `restarts`); `a_report_holds_only_numbers...` for the no-text rule. A record written before the
/// field decodes with no tree, so the dashboard needs no version rule and `v` stays 1.
pub fn a_record_without_a_tree_decodes_with_none_and_a_tree_with_an_unknown_name_or_a_text_count_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  let with_tree = fn(text: String) {
    written_before_the_tree <> ",\"tree\":" <> text <> "}"
  }
  let two =
    dict.from_list([
      #(tree.Store, Some(Counted(active: 2, restarts: 0))),
      #(tree.Maps, None),
    ])
  let rows = [
    #(
      "a record written before the field",
      written_before_the_tree <> "}",
      Ok(a_report()),
    ),
    #("a tree that is null", with_tree("null"), Ok(a_report())),
    #(
      "control: a tree of two names, one answering and one null",
      with_tree("{\"store\":{\"active\":2,\"restarts\":0},\"maps\":null}"),
      Ok(Report(..a_report(), tree: Some(two))),
    ),
    #(
      "an unknown name",
      with_tree("{\"stores\":{\"active\":1,\"restarts\":0}}"),
      Error(Nil),
    ),
    #(
      "a count that is text",
      with_tree("{\"store\":{\"active\":\"2\",\"restarts\":0}}"),
      Error(Nil),
    ),
    #(
      "a restart count that is text",
      with_tree("{\"store\":{\"active\":2,\"restarts\":\"0\"}}"),
      Error(Nil),
    ),
    #("a name holding an array", with_tree("{\"store\":[2,0]}"), Error(Nil)),
    #("a tree that is an array", with_tree("[]"), Error(Nil)),
  ]
  list.each(rows, fn(row) {
    let #(name, text, expected) = row
    assert report.decode(text) == expected as name
  })
}

/// A report whose every number has 19 digits and whose tree lists all five supervisors.
fn the_largest_report() -> Report {
  let nineteen = 9_999_999_999_999_999_999
  let counted = Some(Counted(active: nineteen, restarts: nineteen))
  Report(
    generation: nineteen,
    seq: nineteen,
    uptime_ms: nineteen,
    busy_share: Some(0.123456789012345),
    memory_bytes: nineteen,
    processes: nineteen,
    log: Some(Counts(
      warning: nineteen,
      error: nineteen,
      critical_or_worse: nineteen,
    )),
    tree: Some(
      dict.from_list([
        #(tree.Store, counted),
        #(tree.Writers, counted),
        #(tree.Creatures, counted),
        #(tree.Units, counted),
        #(tree.Maps, counted),
      ]),
    ),
  )
}

/// The number of bytes `state.sh` reads of the health file: the number after its `head -c`.
fn bytes_state_sh_reads() -> Int {
  let assert Ok(script) =
    simplifile.read("scripts/workflow/play_service/state.sh")
    as "the state script is read"
  let assert Ok(#(_, after)) = string.split_once(script, "head -c ")
    as "the state script reads the health file with head -c"
  let assert Ok(#(digits, _)) = string.split_once(after, " ")
    as "the byte count ends at a space"
  let assert Ok(count) = int.parse(digits) as "the byte count is a number"
  count
}

/// Source: `scripts/workflow/play_service/state.sh:345` (`head -c 4096`: a longer file is cut and
/// reads as unreadable); 193 and 326 bytes in earlier measurements; the design review measured 678 bytes for
/// this report. It frames through the production encoder, so a change on either side fails it.
pub fn the_largest_report_with_every_supervisor_listed_frames_to_fewer_bytes_than_state_sh_reads_test() -> Nil {
  use <- owned_test.run(30_000)
  let record = whole(the_largest_report())
  assert list.all(["store", "writers", "creatures", "units", "maps"], fn(name) {
    string.contains(record, "\"" <> name <> "\":")
  })
    as "control: the record lists all five supervisors, so its size is the largest one"
  assert bit_array.byte_size(bit_array.from_string(record))
    < bytes_state_sh_reads()
    as "the largest record is shorter than what the state script reads"
}

// ── The frame ───────────────────────────────────────────────────────────────

/// Source: `erlang:crc32(<<"123456789">>)` is 0xCBF43926, the check value of CRC-32/ISO-HDLC
/// (measured, and `erlang:crc32/1`'s documentation).
pub fn a_record_is_framed_with_the_crc_32_of_its_json_and_unframed_back_test() -> Nil {
  use <- owned_test.run(60_000)
  assert report.frame("123456789") == "cbf43926 123456789\n"
    as "8 lowercase hex digits of the CRC-32, a space, the JSON and a newline"
  assert report.unframe("cbf43926 123456789\n") == Ok("123456789")
    as "a whole frame gives its JSON"
  let rows = [
    #("a changed hex digit", "cbf43927 123456789\n"),
    #("a changed JSON byte", "cbf43926 123456788\n"),
    #("a missing newline", "cbf43926 123456789"),
    #("a second newline", "cbf43926 123456789\n\n"),
    #("7 digits", "bf43926 123456789\n"),
    #("9 digits", "0cbf43926 123456789\n"),
    #("an empty text", ""),
  ]
  list.each(rows, fn(row) {
    let #(name, text) = row
    assert report.unframe(text) == Error(Nil) as name
  })
  qcheck.given(
    qcheck.string_from(qcheck.alphanumeric_ascii_codepoint()),
    fn(json_text) {
      let framed = report.frame(json_text)
      assert report.unframe(framed) == Ok(json_text)
        as "any JSON text comes back from its frame"
      assert string.length(framed) == string.length(json_text) + 10
        as "the frame adds the 8 digits, the space and the newline, and nothing else"
    },
  )
}

// ── latest ──────────────────────────────────────────────────────────────────

/// The text of `report` with its JSON cut at the first `marker`: the part before it with the
/// marker, and the part after.
fn json_cut(report: Report, marker: String) -> #(String, String) {
  let assert Ok(#(before, after)) =
    string.split_once(report.encode(report), marker)
    as "the report's JSON holds the marker"
  #(before <> marker, after)
}

fn crc_of(report: Report) -> String {
  string.slice(whole(report), 0, 8)
}

/// Source: the design's "Publication": the report only when the whole text is one record with a
/// good checksum and JSON. Every field is a number, so a new prefix with an old tail can decode
/// as spliced JSON (each mixed row shows it decodes).
pub fn latest_returns_the_report_only_when_the_whole_text_is_one_record_with_a_good_checksum_and_json_test() -> Nil {
  use <- owned_test.run(60_000)
  let older =
    Report(
      generation: 1,
      seq: 7,
      uptime_ms: 40_000,
      busy_share: Some(0.5),
      memory_bytes: 80_000_000,
      processes: 300,
      log: Some(Counts(warning: 9, error: 8, critical_or_worse: 7)),
      tree: None,
    )
  let newer = Report(..a_report(), seq: 8)
  let record = whole(newer)

  assert report.latest(record) == Some(newer)
    as "a whole record gives its report"
  assert report.latest("") == None as "an empty text gives none"

  // Every strict prefix, including the record that lacks only its final newline.
  qcheck.given(
    qcheck.bounded_int(from: 0, to: string.length(record) - 1),
    fn(cut) {
      assert report.latest(string.slice(record, 0, cut)) == None
        as "a strict prefix of a record gives none"
    },
  )

  // Valid but mixed: the first part of a newer record, the tail of an older one.
  let #(newer_head, _) = json_cut(newer, "\"processes\":")
  let #(_, older_tail) = json_cut(older, "\"processes\":")
  let mixed_json = newer_head <> older_tail
  assert result.is_ok(report.decode(mixed_json))
    as "the mixed JSON alone decodes, so a row cannot pass by a decode failure"
  assert report.latest(crc_of(newer) <> " " <> mixed_json <> "\n") == None
    as "the newer record's checksum over the mixed JSON gives none"
  assert report.latest(crc_of(older) <> " " <> mixed_json <> "\n") == None
    as "the older record's checksum over the mixed JSON gives none"

  // The shape of a late shorter write: a whole older record, then the tail of a longer newer one.
  assert report.latest(whole(older) <> string.slice(record, 100, 200)) == None
    as "a whole older record followed by a newer record's tail has trailing bytes"

  // One hex digit of the checksum changed.
  assert report.latest("0" <> string.drop_start(record, 1)) == None
    as "a changed checksum digit gives none"

  // A good checksum over JSON that is not a report, and over a report of another version.
  assert report.latest(report.frame("{\"a\":1}")) == None
    as "a good checksum over JSON that is not a report gives none"
  assert report.latest(
      report.frame(string.replace(report.encode(newer), "\"v\":1", "\"v\":2")),
    )
    == None
    as "a report with v other than 1 gives none"

  // A whole older record: what a late longer write leaves; `latest` cannot tell it is older. The
  // reader rule in the doc of `latest` (step 2) is what handles it.
  assert report.latest(whole(older)) == Some(older)
    as "a whole older record gives that older report"
}

// ── The write-failure streak ────────────────────────────────────────────────

/// Source: the design's failure table, "Open fails" and "Write fails or is cut after the open":
/// one warning at the first failure of a streak, one info line when a write succeeds again.
pub fn a_write_failure_streak_warns_once_and_says_when_the_file_writes_again_test() -> Nil {
  use <- owned_test.run(30_000)
  let attempts = [
    #(True, NoNotice),
    #(False, FirstFailure),
    #(False, NoNotice),
    #(False, NoNotice),
    #(True, WritingAgain),
    #(True, NoNotice),
    #(False, FirstFailure),
  ]
  let _streak =
    list.index_fold(attempts, Writing, fn(streak, attempt, index) {
      let #(written, expected) = attempt
      let #(next, notice) = report.after_attempt(streak, written)
      assert notice == expected
        as { "the notice after attempt " <> int.to_string(index + 1) }
      assert next
        == case written {
          True -> Writing
          False -> Failing
        }
        as { "the streak after attempt " <> int.to_string(index + 1) }
      next
    })
  Nil
}
