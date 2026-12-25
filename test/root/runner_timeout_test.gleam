//// The runner ends a test that passes its limit and names it in its report. Only the
//// runner can end a test (`unitest`'s own process per test, killed at its timeout), so the
//// planted fixture (`support/planted_hang_test`) runs in a VM of its own, as the program
//// `genesis_prime_test` with `--tag planted_hang --timeout 3000 --json-report FILE`.
//// Expected values are unitest 2.0.0's: the report's `outcome` is `failed` with `kind`
//// `timeout` for the test it ended, `message` `Test timed out after 3000ms` and the
//// test's file and line, and the quick test of the same run passes.

import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/string
import root/serving_node
import simplifile
import support/recording_support
import tools/owned_test
import unitest

type Entry {
  Entry(
    function: String,
    outcome: String,
    kind: String,
    message: String,
    file: String,
    line: Int,
  )
}

fn entry_decoder() -> decode.Decoder(Entry) {
  use function <- decode.field("function", decode.string)
  use outcome <- decode.field("outcome", decode.string)
  use kind <- decode.optional_field("kind", "", decode.string)
  use message <- decode.optional_field("message", "", decode.string)
  use file <- decode.optional_field("file", "", decode.string)
  use line <- decode.optional_field("line", 0, decode.int)
  decode.success(Entry(function:, outcome:, kind:, message:, file:, line:))
}

/// The line, from 1, of `pub fn NAME` in the source text.
fn function_line(source: String, name: String) -> Int {
  let assert Ok(#(index, _)) =
    string.split(source, "\n")
    |> list.index_map(fn(line, index) { #(index + 1, line) })
    |> list.find(fn(row) { string.starts_with(row.1, "pub fn " <> name <> "(") })
    as "the fixture holds the function"
  index
}

pub fn a_planted_hung_test_is_ended_at_the_limit_and_named_in_the_report_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use folder <- recording_support.in_folder
  let report = folder <> "/report.json"
  let node =
    serving_node.start_node_with(
      "genesis_prime_test",
      [#("GENESIS_TEST_SHARD", ""), #("GENESIS_TEST_PROGRESS_FILE", "")],
      ["--tag", "planted_hang", "--timeout", "3000", "--json-report", report],
    )
  assert serving_node.await_exit(node) == 1
    as "a run with a test that timed out exits 1"
  let assert Ok(text) = simplifile.read(report)
    as "the run wrote its report when it ended"
  let assert Ok(entries) =
    json.parse(text, decode.at(["tests"], decode.list(entry_decoder())))
    as "the report is unitest's JSON"
  let assert Ok(hung) =
    list.find(entries, fn(entry) { entry.function == "a_hung_planted_test" })
    as "the report names the hung test"
  assert hung.outcome == "failed"
  assert hung.kind == "timeout" as "it failed by its timeout"
  assert hung.message == "Test timed out after 3000ms"
  assert hung.file == "test/support/planted_hang_test.gleam"
  let assert Ok(fixture) = simplifile.read(hung.file)
    as "the fixture the report names is readable"
  assert hung.line == function_line(fixture, "a_hung_planted_test")
    as "the line is the hung test's function in the fixture's source"
  let assert Ok(quick) =
    list.find(entries, fn(entry) { entry.function == "a_quick_planted_test" })
    as "the report names the quick test"
  assert quick.outcome == "passed" as "the quick test of the run passed"
  assert list.length(entries) == 2
    as "the run held the two planted tests only: the tag selected them"
}
