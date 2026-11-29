//// The gap rule: every case of the two rules it merged (a module with gaps the registry
//// does not call; a test that reads a gap registry without the `gaps` tag) is a row of one
//// table, each planted once in made-up files with the expectation its old test held. The
//// last tests run the rule over the tree and over the modules the schema generates.
//// Expected values are the rules' own: the registry is the one place the measure reads the
//// entries from, so a module it does not call has entries nobody sees, and `./check fast`
//// runs only the tests tagged `gaps`.

import code_rule/gap_rule.{Registry, TestTag}
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import genesis_prime/message_generator
import gleam/list
import gleam/string
import owned_test
import unitest

const module_path = "src/genesis_prime/game/planted_module.gleam"

const registry_path = "dev/genesis_prime/coverage/gaps.gleam"

const test_path = "test/planted_test.gleam"

fn planted_module() -> SourceFile {
  planted.file(module_path, [
    "//// A planted module.",
    "",
    "pub fn gaps() -> List(String) {",
    "  []",
    "}",
  ])
}

fn registry_with(lines: List(String)) -> SourceFile {
  planted.file(registry_path, ["pub fn registry() -> List(String) {", ..lines])
}

/// A registry that imports the module (under `import_line`) and has `body` in its function.
fn registry_importing(import_line: String, body: String) -> SourceFile {
  planted.file(registry_path, [
    import_line,
    "",
    "pub fn registry() -> List(String) {",
    "  " <> body,
    "}",
  ])
}

const plain_import = "import genesis_prime/game/planted_module"

fn not_called(line: Int) -> Breach {
  Breach(path: module_path, line:, rule: gap_rule.registry_rule_name)
}

fn untagged(line: Int) -> Breach {
  Breach(path: test_path, line:, rule: gap_rule.test_tag_rule_name)
}

fn test_file(lines: List(String)) -> SourceFile {
  planted.file(test_path, lines)
}

/// A planted test that asserts on `call`.
fn test_calling(call: String) -> SourceFile {
  test_file(["pub fn row_test() {", "  assert " <> call <> " != []", "}"])
}

/// One planted case: the rule's row, the files read, what the rule reports, and why.
type Case {
  Case(
    rule: gap_rule.Rule,
    files: List(SourceFile),
    expected: List(Breach),
    reason: String,
  )
}

fn registry_cases() -> List(Case) {
  let module = [planted_module()]
  let unregistered = registry_with(["  []", "}"])
  [
    Case(
      Registry(unregistered),
      module,
      [not_called(3)],
      "a module the registry does not import is a breach at its declaration",
    ),
    Case(
      Registry(registry_importing(plain_import, "[]")),
      module,
      [not_called(3)],
      "an import with no call of gaps() is a breach",
    ),
    Case(
      Registry(registry_importing(plain_import, "[planted_module.gaps]")),
      module,
      [not_called(3)],
      "a mention of the function that does not call it is a breach",
    ),
    Case(
      Registry(registry_importing(plain_import, "planted_module.gaps(1)")),
      module,
      [not_called(3)],
      "a call of gaps with an argument is no call of the function that takes none",
    ),
    Case(
      Registry(registry_importing(plain_import, "planted_module.gaps()")),
      module,
      [],
      "the call by the module's name",
    ),
    Case(
      Registry(registry_importing(
        plain_import <> " as planted",
        "planted.gaps()",
      )),
      module,
      [],
      "the call by the module's alias",
    ),
    Case(
      Registry(unregistered),
      [
        planted.file(module_path, [
          "pub fn gaps_of(row: Int) -> List(String) {",
          "  []",
          "}",
          "",
          "fn gaps() -> List(String) {",
          "  []",
          "}",
        ]),
      ],
      [],
      "a function with parameters, or a private one, is no declaration of gaps",
    ),
    Case(
      Registry(unregistered),
      [generated_module()],
      [Breach(path: generated_path, line: 7, rule: gap_rule.registry_rule_name)],
      "a generated module the registry does not call is a breach at its declaration",
    ),
    Case(
      Registry(registry_importing(
        "import genesis_prime/message/planted_message",
        "planted_message.gaps()",
      )),
      [generated_module()],
      [],
      "a generated module the registry calls is no breach",
    ),
  ]
}

const generated_path = "src/genesis_prime/message/planted_message.gleam"

fn generated_module() -> SourceFile {
  planted.file(generated_path, [
    message_generator.generated_marker
      <> " by `genesis_prime/generate_messages`;",
    "//// never edited by hand.",
    "",
    "import genesis_prime/gap",
    "",
    "/// What this message's codec leaves unhandled, which the coverage measure prints.",
    "pub fn gaps() -> List(gap.Entry) {",
    "  []",
    "}",
  ])
}

fn test_tag_cases() -> List(Case) {
  let helper_chain =
    test_file([
      "fn gaps_of_the_cast() {",
      "  cast_cost.gaps()",
      "}",
      "",
      "fn the_cast_entries() {",
      "  gaps_of_the_cast()",
      "}",
      "",
      "fn unrelated() {",
      "  [1]",
      "}",
      "",
      "pub fn through_two_helpers_test() {",
      "  use <- owned_test.run(5000)",
      "  assert the_cast_entries() != []",
      "}",
      "",
      "pub fn through_an_unrelated_helper_test() {",
      "  use <- owned_test.run(5000)",
      "  assert unrelated() != []",
      "}",
    ])
  let calls = [
    #("cast_cost.gaps()", True, "a call of a module's gaps with no arguments"),
    #("gaps.registry()", True, "the registry's own function"),
    #(
      "cast_cost.gaps(1)",
      False,
      "gaps() takes no arguments, so a call with one is another function",
    ),
    #(
      "gaps.registry(1)",
      False,
      "registry() takes no arguments, so a call with one is another function",
    ),
    #(
      "cast_cost.inner.gaps()",
      False,
      "a function of a field is no module's gaps",
    ),
    #("cast_cost.registry()", False, "registry() of another module"),
    #("gaps()", False, "a local function of the same name is no module's"),
  ]
  [
    Case(
      TestTag,
      [
        test_file([
          "import owned_test",
          "import unitest",
          "",
          "pub fn untagged_test() {",
          "  use <- owned_test.run(5000)",
          "  assert cast_cost.gaps() != []",
          "}",
          "",
          "pub fn other_tag_test() {",
          "  use <- owned_test.run(5000)",
          "  use <- unitest.tag(\"coverage\")",
          "  assert cast_cost.gaps() != []",
          "}",
        ]),
      ],
      [untagged(4), untagged(9)],
      "a test that calls a module's gaps without the tag, or with another tag, is a breach at its line",
    ),
    Case(
      TestTag,
      [
        test_file([
          "pub fn registry_test() {",
          "  use <- owned_test.run(5000)",
          "  assert list.any(gaps.registry(), fn(entry) { entry.area == \"Casting\" })",
          "}",
        ]),
      ],
      [untagged(1)],
      "a test that calls the registry without the tag is a breach",
    ),
    Case(
      TestTag,
      [helper_chain],
      [untagged(13)],
      "a test that reads gaps through helpers of its file is a breach, one that calls an unrelated helper is not",
    ),
    Case(
      TestTag,
      [
        test_file([
          "pub fn one_tag_test() {",
          "  use <- owned_test.run(5000)",
          "  use <- unitest.tag(\"gaps\")",
          "  assert cast_cost.gaps() != []",
          "}",
          "",
          "pub fn several_tags_test() {",
          "  use <- owned_test.run(5000)",
          "  use <- unitest.tags([\"registry\", \"gaps\"])",
          "  assert gaps.registry() != []",
          "}",
        ]),
      ],
      [],
      "a test tagged gaps, alone or among several tags, is not a breach",
    ),
    Case(
      TestTag,
      [
        test_file([
          "fn private_test() {",
          "  cast_cost.gaps()",
          "}",
          "",
          "pub fn helper() {",
          "  cast_cost.gaps()",
          "}",
        ]),
      ],
      [],
      "a function that is not a public test is not a breach",
    ),
    ..list.map(calls, fn(row) {
      let #(call, reads, reason) = row
      Case(
        TestTag,
        [test_calling(call)],
        case reads {
          True -> [untagged(1)]
          False -> []
        },
        reason,
      )
    })
  ]
}

pub fn a_merged_rule_refuses_every_breach_its_old_rules_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(list.append(registry_cases(), test_tag_cases()), fn(row) {
    assert gap_rule.breaches(rule: row.rule, files: row.files) == row.expected
      as row.reason
  })
}

fn the_registry() -> SourceFile {
  let assert [registry] =
    list.filter(repository.sources(under: ["dev"]), fn(file) {
      file.path == registry_path
    })
    as "the registry is a file of dev"
  registry
}

pub fn every_src_module_that_declares_gaps_is_called_by_the_registry_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(rule: "gap_rule", rows: [
    #(
      "registry",
      gap_rule.breaches(
        rule: Registry(the_registry()),
        files: repository.sources(under: ["src"]),
      ),
    ),
  ])
}

pub fn the_registry_calls_the_gaps_of_every_generated_message_module_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let assert Ok(files) = message_generator.generated_files()
    as "the schema generates its modules"
  let with_gaps =
    list.filter_map(files, fn(file) {
      case string.contains(file.text, "\npub fn gaps() -> List(gap.Entry) {") {
        True -> Ok(SourceFile(path: file.path, text: file.text))
        False -> Error(Nil)
      }
    })
  assert list.length(with_gaps) >= 10
    as "the real schema gives ten messages and records gaps"
  rule_report.check_rows(rule: "gap_rule", rows: [
    #(
      "registry",
      gap_rule.breaches(rule: Registry(the_registry()), files: with_gaps),
    ),
  ])
}

pub fn every_test_in_the_test_directory_that_reads_a_gap_registry_is_tagged_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(rule: "gap_rule", rows: [
    #(
      "test_tag",
      gap_rule.breaches(rule: TestTag, files: repository.sources(["test"])),
    ),
  ])
}
