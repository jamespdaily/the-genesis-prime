//// The report a failed real-start test prints of a node that ended before the line it
//// waited for (`root/unreached_report`). Expected values are the report's own words,
//// which no client fact fixes: it is a diagnostic for a reader, so each test pins what
//// a reader needs to find the cause: the status, the quoted text, the last quest step,
//// the last waits, the seeds, how to repeat the run and the node's last lines.

import envoy
import gleam/int
import gleam/list
import gleam/string
import root/unreached_report
import support/fixed_seed
import tools/owned_test

/// The text of the report between two of its labels (the label before it, with
/// its newline, and the label after it), which holds the lines each label heads.
fn between(
  report: String,
  after after: String,
  before before: String,
) -> String {
  let assert Ok(#(_, rest)) = string.split_once(report, after)
    as { "the report holds " <> after <> ": " <> report }
  let assert Ok(#(section, _)) = string.split_once(rest, before)
    as { "the report holds " <> before <> ": " <> report }
  section
}

const quest_steps_label = "the last quest step the bot started:\n"

const waits_label = "\nthe last waits the bot named:\n"

const seeds_label = "\nthe seeds the node's listeners issued under "

const last_lines_label = "\nits last lines:\n"

/// The last quest step of the report: the lines between its label and the next.
fn quest_step_section(report: String) -> String {
  between(report, after: quest_steps_label, before: waits_label)
}

/// The waits of the report.
fn waits_section(report: String) -> String {
  between(report, after: waits_label, before: seeds_label)
}

/// The report's last lines.
fn last_lines_section(report: String) -> String {
  let assert Ok(#(_, lines)) = string.split_once(report, last_lines_label)
    as { "the report holds its last lines: " <> report }
  lines
}

/// `count` output lines, `line 1` to `line count`.
fn numbered_lines(count: Int) -> List(String) {
  int.range(from: 1, to: count + 1, with: [], run: list.prepend)
  |> list.reverse
  |> list.map(fn(number) { "line " <> int.to_string(number) })
}

pub fn the_report_names_the_exit_status_and_quotes_the_text_the_node_never_printed_test() -> Nil {
  use <- owned_test.run(10_000)
  let report =
    unreached_report.of(status: 1, output: "x", wanted: "scenario passed")
  assert string.starts_with(
    report,
    "the node ended with status 1 before it printed \"scenario passed\"; ",
  )
    as report
  assert string.contains(
    unreached_report.of(status: 137, output: "x", wanted: "w"),
    "the node ended with status 137 before it printed \"w\"",
  )
    as "the status is the node's own, not always 1"
}

pub fn the_report_gives_the_last_quest_step_only_and_an_empty_list_when_there_is_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #(
      "several quest steps, a frame read between",
      "step: 10513: visit a place, slot 0\nstep: 0x262 of a unit of Creature2 1\nstep: 10527: press 73419, slot 2\nstep: 0x262 of a unit of Creature2 73419",
      "step: 10527: press 73419, slot 2",
    ),
    #(
      "no quest step, only frame reads",
      "step: 0x262 of a unit of Creature2 1\nsomething else",
      "",
    ),
    #("no step line at all", "", ""),
  ]
  list.each(rows, fn(row) {
    let #(name, output, shown) = row
    let report = unreached_report.of(status: 1, output:, wanted: "w")
    assert quest_step_section(report) == shown as { name <> ": " <> report }
  })
}

pub fn the_report_gives_the_last_three_waits_and_fewer_when_the_bot_named_fewer_test() -> Nil {
  use <- owned_test.run(10_000)
  let waits = fn(count) {
    int.range(from: 1, to: count + 1, with: [], run: list.prepend)
    |> list.reverse
    |> list.map(fn(number) { "step: wait " <> int.to_string(number) })
  }
  let rows = [
    #(2, ["step: wait 1", "step: wait 2"]),
    #(3, ["step: wait 1", "step: wait 2", "step: wait 3"]),
    #(5, ["step: wait 3", "step: wait 4", "step: wait 5"]),
  ]
  list.each(rows, fn(row) {
    let #(count, shown) = row
    let report =
      unreached_report.of(
        status: 1,
        output: string.join(waits(count), "\n"),
        wanted: "w",
      )
    assert waits_section(report) == string.join(shown, "\n")
      as { int.to_string(count) <> " waits: " <> report }
  })
}

pub fn the_report_ends_with_the_last_25_lines_of_the_output_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #(10, 1),
    #(25, 1),
    #(40, 16),
  ]
  list.each(rows, fn(row) {
    let #(count, first_shown) = row
    let report =
      unreached_report.of(
        status: 1,
        output: string.join(numbered_lines(count), "\n"),
        wanted: "w",
      )
    let shown =
      numbered_lines(count) |> list.drop(first_shown - 1) |> string.join("\n")
    assert last_lines_section(report) == shown
      as { int.to_string(count) <> " lines: " <> report }
  })
}

pub fn the_report_gives_the_seed_lines_the_salt_and_the_command_that_repeats_the_run_test() -> Nil {
  use <- owned_test.run(10_000)
  let seed =
    "seed connection 1 of the game listener: " <> string.repeat("AB", 32)
  let report =
    unreached_report.of(
      status: 1,
      output: "booting\n" <> seed <> "\nthe end",
      wanted: "w",
    )
  let shown_salt = case envoy.get(fixed_seed.salt_variable) {
    Ok(value) if value != "" -> value
    Ok(_) | Error(Nil) -> "unset"
  }
  assert string.contains(
    report,
    seeds_label
      <> fixed_seed.salt_variable
      <> ": "
      <> shown_salt
      <> " (repeat it: ",
  )
    as report
  assert string.contains(
    report,
    "gleam test -- test/root/unreached_report_test.gleam):\n",
  )
    as report
  assert between(report, after: "):\n", before: last_lines_label) == seed
    as "the seed lines of the output, and only them"
  // Without a seed line the section is empty.
  let bare = unreached_report.of(status: 1, output: "booting", wanted: "w")
  assert between(bare, after: "):\n", before: last_lines_label) == "" as bare
}
