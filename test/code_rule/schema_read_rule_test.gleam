//// The one-read rule for the message schema in `test`. To read and parse the committed schema
//// takes seconds and grows with every message, so a test takes it from
//// `committed_schema.read()`, which does it once for the run. A test that parsed it once for each
//// row of its table took 30 s on CI, over the 20 s a test may take alone.

import code_rule/planted
import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The files that may name the schema's path, on how many lines, and why.
const readers = [
  #("test/support/committed_schema.gleam", 1, "the one read"),
  #(
    "test/code_rule/schema_evidence_test.gleam",
    2,
    "the read of the text its rule takes, and the path it gives that rule",
  ),
]

/// This file, which plants the path.
const this_file = "test/code_rule/schema_read_rule_test.gleam"

const names_of_the_path = [
  "\"src/genesis_prime/data/message/schema.toml\"",
  "message_generator.schema_path",
]

/// Each line of the file that names the committed schema's path.
fn breaches(file: SourceFile) -> List(Breach) {
  string.split(file.text, "\n")
  |> list.index_map(fn(line, index) { #(line, index + 1) })
  |> list.filter(fn(numbered) {
    !string.starts_with(string.trim_start(numbered.0), "//")
    && list.any(names_of_the_path, string.contains(numbered.0, _))
  })
  |> list.map(fn(numbered) {
    Breach(
      path: file.path,
      line: numbered.1,
      rule: "a test reads the message schema for itself",
    )
  })
}

pub fn no_test_reads_the_message_schema_for_itself_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let found =
    repository.sources(under: ["test"])
    |> list.filter(fn(file) { file.path != this_file })
    |> list.flat_map(breaches)
  list.each(readers, fn(row) {
    let #(path, lines, _reason) = row
    assert list.count(found, fn(breach) { breach.path == path }) == lines
      as { path <> " names the schema's path on the lines its row counts" }
  })
  assert list.filter(found, fn(breach) {
      !list.any(readers, fn(row) { row.0 == breach.path })
    })
    == []
    as "take the schema from `committed_schema.read()`"
}

pub fn a_planted_read_of_the_schema_is_reported_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file(path: "test/planted_schema_test.gleam", lines: [
      "// \"src/genesis_prime/data/message/schema.toml\" in a comment",
      "const schema_path = \"src/genesis_prime/data/message/schema.toml\"",
      "fn read() {",
      "  simplifile.read(message_generator.schema_path)",
      "  committed_schema.read()",
      "}",
    ])
  assert planted.lines(breaches(file)) == [2, 4]
    as "the path in a constant and the generator's name for it are reported; a comment and the shared read are not"
}
