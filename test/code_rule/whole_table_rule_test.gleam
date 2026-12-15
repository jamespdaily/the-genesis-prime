//// The whole-table rule over planted files, and over the repository's own tests.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/whole_table_rule.{NamedCheck}
import gleam/list
import tools/owned_test
import unitest

fn planted_file(body: List(String)) -> List(String) {
  list.flatten([
    [
      "import support/client_tables",
      "import support/fixture_tables",
      "import support/whole_data",
      "import unitest",
      "",
    ],
    body,
  ])
}

fn lines_of(
  body: List(String),
  named: List(whole_table_rule.NamedCheck),
) -> List(Int) {
  whole_table_rule.breaches(
    files: [
      planted.file(path: "test/planted_test.gleam", lines: planted_file(body)),
    ],
    named:,
  )
  |> planted.lines
}

pub fn the_rule_refuses_a_whole_table_load_in_a_tagged_test_unless_listed_or_swept_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let direct = [
    "pub fn a_test() {",
    "  use <- unitest.tag(\"real_tables\")",
    "  let tables = client_tables.shared()",
    "  tables",
    "}",
  ]
  assert lines_of(direct, []) == [8] as "a direct load is reported at its line"
  let through = [
    "fn tables() {",
    "  client_tables.every_table()",
    "}",
    "pub fn a_test() {",
    "  use <- unitest.tag(\"real_tables\")",
    "  tables()",
    "}",
  ]
  assert lines_of(through, []) == [11]
    as "a load through a helper is reported at the call"
  let fixture = [
    "pub fn a_test() {",
    "  use <- unitest.tag(\"real_tables\")",
    "  fixture_tables.shared()",
    "}",
  ]
  assert lines_of(fixture, []) == [] as "the fixture is no whole table"
  let untagged = [
    "pub fn a_test() {",
    "  client_tables.with_content_tables()",
    "}",
  ]
  assert lines_of(untagged, []) == [7]
    as "an untagged test that loads a whole table is reported at its line: it runs in the gleam-test shards on every pull request"
  let untagged_helper = [
    "fn tables() {",
    "  client_tables.with_content_tables()",
    "}",
  ]
  assert lines_of(untagged_helper, []) == []
    as "a helper no test calls is no test"
  // Written in two pieces so the check workflow's scan for real sweeps does not count this planted one.
  let sweep_line =
    "  use <- whole_data." <> "sweep(needs: [whole_data.client_tables()])"
  let swept = [
    "pub fn a_test() {",
    "  use <- unitest.tag(\"real_tables\")",
    sweep_line,
    "  client_tables.shared()",
    "}",
  ]
  assert lines_of(swept, []) == []
    as "a load after the sweep guard runs nightly"
  let before_sweep = [
    "pub fn a_test() {",
    "  use <- unitest.tag(\"real_tables\")",
    "  client_tables.shared()",
    sweep_line,
    "}",
  ]
  assert lines_of(before_sweep, []) == [8]
    as "a load before the sweep guard runs on a pull request"
  let listed = [NamedCheck("test/planted_test.gleam", "a_test", "a count")]
  assert lines_of(direct, listed) == [] as "a listed test may load"
  assert lines_of(fixture, listed) == [1]
    as "a listed test with no load left is a breach"
}

pub fn no_real_tables_test_outside_the_named_data_checks_loads_a_whole_table_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "whole_table_rule",
    breaches: whole_table_rule.breaches(
      files: repository.sources(under: ["test"]),
      named: whole_table_rule.named_data_checks(),
    ),
  )
}
