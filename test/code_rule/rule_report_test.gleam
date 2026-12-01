//// The report every code rule goes through. Expected values are the rules of
//// the cleanup: a breach of `raw_type`, `server_table` or `order_coverage`
//// prints a warning and passes, a breach of any other rule fails, and a fire
//// is one line (rule name, kind, commit) in the fire log.

import code_rule/order_coverage
import code_rule/planted
import code_rule/raw_type
import code_rule/rule_report.{Failed, Passed, Warned}
import code_rule/server_table
import code_rule/source.{type SourceFile}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import shellout
import simplifile
import support/recording_support
import tools/owned_test
import unitest

fn raw_type_breach() -> List(String) {
  let file =
    planted.file(path: "src/genesis_prime/unit/planted.gleam", lines: [
      "pub fn is_group(row: Row) -> Bool {",
      "  row.type_ == 8",
      "}",
    ])
  rule_report.breach_lines(raw_type.breaches(files: [file], gaps: []))
}

fn server_table_breach() -> List(String) {
  let registry =
    planted.file(path: server_table.registry_path, lines: [
      "import genesis_prime/data/table/creature2",
    ])
  let listing =
    planted.file(path: server_table.list_path, lines: [
      "pub fn entries() {",
      "  []",
      "}",
    ])
  let reader =
    planted.file(path: "src/genesis_prime/unit/creature/creature.gleam", lines: [
      "import genesis_prime/data/table/creature2",
    ])
  rule_report.breach_lines(server_table.breaches([registry, listing, reader]))
}

fn order_coverage_breach() -> List(String) {
  let kind: SourceFile =
    planted.file(path: "src/genesis_prime/thing.gleam", lines: [
      "pub type Kind {",
      "  Alpha",
      "}",
    ])
  order_coverage.breaches(
    rows: [],
    told: [#("genesis_prime/thing", "Kind")],
    sources: [kind],
  )
}

pub fn a_warn_only_rule_prints_its_breach_and_passes_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("raw_type", raw_type_breach()),
    #("server_table", server_table_breach()),
    #("order_coverage", order_coverage_breach()),
  ]
  list.each(rows, fn(row) {
    let #(rule, breaches) = row
    assert breaches != [] as { rule <> ": the planted case breaks the rule" }
    let path = fire_log_path()
    assert rule_report.report(rule:, breaches:, fire_log: Some(path))
      == Warned(
        list.map(breaches, fn(breach) {
          "check WARNING: rule " <> rule <> ": " <> breach
        }),
      )
      as { rule <> " warns with its name on each line" }
    let _deleted = simplifile.delete(path)
  })
  let path = fire_log_path()
  assert rule_report.report(
      rule: "atom",
      breaches: ["a breach"],
      fire_log: Some(path),
    )
    == Failed(["a breach"])
    as "a rule outside the warn-only table fails"
  let _deleted = simplifile.delete(path)
  Nil
}

@external(erlang, "os", "system_time")
fn system_time_in_nanoseconds(unit: NanosecondUnit) -> Int

type NanosecondUnit {
  Nanosecond
}

/// A file of its own under `build/`, unique across the VMs of a run.
fn fire_log_path() -> String {
  "build/rule_fire_"
  <> int.to_string(system_time_in_nanoseconds(Nanosecond))
  <> "_"
  <> int.to_string(recording_support.unique_number())
  <> ".log"
}

fn head_commit() -> String {
  let assert Ok(commit) =
    shellout.command(run: "git", with: ["rev-parse", "HEAD"], in: ".", opt: [])
    as "git rev-parse HEAD"
  string.trim(commit)
}

fn fire_lines(path: String) -> List(String) {
  simplifile.read(path)
  |> result.unwrap("")
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
}

pub fn a_rule_breach_appends_one_fire_line_and_a_pass_appends_none_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let path = fire_log_path()
  assert rule_report.report(rule: "atom", breaches: [], fire_log: Some(path))
    == Passed
  assert fire_lines(path) == [] as "a pass appends none"
  assert rule_report.report(
      rule: "atom",
      breaches: ["one", "two"],
      fire_log: Some(path),
    )
    == Failed(["one", "two"])
  let assert [line] = fire_lines(path) as "a breach appends exactly one line"
  let assert [_time, "atom", "fail", commit] = string.split(line, " ")
    as "the line is time, rule, kind, commit"
  assert commit == head_commit()
  let _outcome =
    rule_report.report(
      rule: "raw_type",
      breaches: ["a warning"],
      fire_log: Some(path),
    )
  let lines = fire_lines(path)
  assert list.length(lines) == 2
  let assert Ok(last) = list.last(lines)
  let assert [_time, "raw_type", "warn", _commit] = string.split(last, " ")
    as "a warn-only breach is logged as a warning"
  let _deleted = simplifile.delete(path)
  Nil
}

pub fn a_rule_of_rows_logs_the_row_that_fired_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let path = fire_log_path()
  assert rule_report.report_rows(
      rule: "send_rule",
      rows: [
        #("audience", []),
        #("move told", ["a breach"]),
        #("creature sends", ["another"]),
      ],
      fire_log: Some(path),
    )
    == Failed(["a breach", "another"])
  let fired =
    list.map(fire_lines(path), fn(line) {
      let assert [_time, name, kind, _commit] = string.split(line, " ")
        as "the line is time, rule, kind, commit"
      #(name, kind)
    })
  assert fired
    == [#("send_rule/move_told", "fail"), #("send_rule/creature_sends", "fail")]
    as "each row with a breach logs its own line, a row without none"
  let _deleted = simplifile.delete(path)
  Nil
}
