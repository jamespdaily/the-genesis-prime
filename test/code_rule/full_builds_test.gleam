import code_rule/full_builds.{Listed}
import code_rule/planted
import code_rule/repository
import tools/owned_test
import unitest

const planted_rows = [
  Listed("genesis_prime/unit/start", "UnitStart", "test/planted_builder.gleam"),
  Listed("genesis_prime/unit/cast/cast", "went", "test/planted_builder.gleam"),
]

fn planted_builder() {
  planted.file(path: "test/planted_builder.gleam", lines: [
    "import genesis_prime/unit/cast/cast",
    "import genesis_prime/unit/start.{UnitStart}",
    "fn unit_start() {",
    "  UnitStart(stay: 1)",
    "}",
    "fn went() {",
    "  cast.went(in_area: [])",
    "}",
  ])
}

pub fn a_listed_record_built_in_full_outside_its_builder_is_a_breach_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file(path: "test/planted_full_test.gleam", lines: [
      "import genesis_prime/unit/cast/cast",
      "import genesis_prime/unit/start.{UnitStart} as unit",
      "const first = unit.UnitStart(stay: 1)",
      "fn full() {",
      "  UnitStart(",
      "    stay: 1,",
      "  )",
      "}",
      "fn went(round) {",
      "  cast.went(in_area: [])",
      "}",
      "fn updated(start) {",
      "  UnitStart(..start, stay: 2)",
      "}",
      "fn matched(start) {",
      "  case start {",
      "    unit.UnitStart(stay: 1, ..) -> True",
      "    _ -> False",
      "  }",
      "}",
    ])
  assert planted.lines(
      full_builds.breaches(rows: planted_rows, files: [file, planted_builder()]),
    )
    == [3, 5, 10]
    as "a full build in a constant or over several lines and a full call are reported; a record update, a pattern and the builder are not"
  let other =
    planted.file(path: "test/planted_other_test.gleam", lines: [
      "import genesis_prime/other.{UnitStart}",
      "fn full() {",
      "  UnitStart(stay: 1)",
      "}",
    ])
  assert full_builds.breaches(rows: planted_rows, files: [other]) == []
    as "another module's record of the same name is not listed"
}

pub fn no_test_builds_a_listed_record_in_full_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  assert full_builds.breaches(
      rows: full_builds.listed,
      files: repository.sources(under: ["test"]),
    )
    == []
    as "write `Record(..builder(), field:)` over the builder in the file the record's row names, and name only the fields the test is about"
}

pub fn every_listed_record_has_its_builder_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  assert full_builds.unbuilt(
      rows: full_builds.listed,
      files: repository.sources(under: ["test"]),
    )
    == []
    as "a row names a support file that builds its record; a record with no builder leaves the list"
  let gone = [
    Listed("genesis_prime/unit/start", "UnitStart", "test/planted_gone.gleam"),
    Listed("genesis_prime/unit/cast/cast", "went", "test/planted_empty.gleam"),
  ]
  let empty = planted.file(path: "test/planted_empty.gleam", lines: ["// none"])
  assert planted.lines(
      full_builds.unbuilt(rows: gone, files: [empty, planted_builder()]),
    )
    == [1, 1]
    as "a builder file that is gone or builds nothing is reported"
}
