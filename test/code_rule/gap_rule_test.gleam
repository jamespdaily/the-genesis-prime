//// The gap rule: every case of the two rules it merged (a module with gaps the registry
//// does not call; a test that reads a gap registry without the `gaps` tag) is a row of one
//// table, each planted once in made-up files with the expectation its old test held. The
//// last tests run the rule over the tree and over the modules the schema generates.
//// Expected values are the rules' own: the registry is the one place the measure reads the
//// entries from, so a module it does not call has entries nobody sees, and `./check fast`
//// runs only the tests tagged `gaps`.

import code_rule/gap_rule.{EntryType, Registry, TestTag}
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import genesis_prime/character/quest/quest
import gleam/list
import gleam/option.{None}
import gleam/string
import tools/coverage/gaps
import tools/message_generator
import tools/owned_test
import unitest

const module_path = "src/genesis_prime/unit/planted_module.gleam"

const registry_path = "dev/tools/coverage/gaps.gleam"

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

const plain_import = "import genesis_prime/unit/planted_module"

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
        "import genesis_prime/data/message/planted_message",
        "planted_message.gaps()",
      )),
      [generated_module()],
      [],
      "a generated module the registry calls is no breach",
    ),
  ]
}

const generated_path = "src/genesis_prime/data/message/planted_message.gleam"

fn generated_module() -> SourceFile {
  planted.file(generated_path, [
    message_generator.generated_marker <> " by `tools/generate_messages`;",
    "//// never edited by hand.",
    "",
    "import genesis_prime/data/gap",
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
          "import tools/owned_test",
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

/// The name of a source file's module, in `src` or in `dev`.
fn module_name(path: String) -> String {
  syntax.module_name(string.remove_prefix(path, "dev/"))
}

pub fn every_module_that_declares_gaps_is_printed_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["code_rule", "gaps"])
  let declaring =
    repository.sources(under: ["src", "dev"])
    |> list.filter(fn(file) { gaps.declaration(syntax.parse(file)) != None })
    |> list.map(fn(file) { module_name(file.path) })
  assert list.contains(declaring, "genesis_prime/character/quest/quest")
    && list.contains(declaring, "bots/sitting_bot/creature_watch")
    as "the reader finds the modules of src and of dev"
  let registry = gaps.registry()
  let printed = string.split(gaps.report(), "\n")
  let held = list.flat_map(declaring, gaps.gaps_of)
  assert list.all(quest.gaps(), list.contains(held, _))
    as "a module's name reaches its own entries"
  list.each(declaring, fn(name) {
    list.each(gaps.gaps_of(name), fn(entry) {
      assert list.contains(printed, "- " <> entry.missing) as name
    })
  })
  assert list.length(registry) == list.length(held)
    as "the measure holds each module's entries once"
}

/// A module under `src` that imports `imports` and declares `gaps` with the return
/// annotation `annotation`.
fn gaps_giving(imports: String, annotation: String) -> SourceFile {
  planted.file(module_path, [
    imports,
    "",
    "pub fn gaps() " <> annotation <> " {",
    "  []",
    "}",
  ])
}

pub fn a_gaps_function_of_another_type_is_a_breach_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let entries = "import genesis_prime/data/gap"
  let other = [
    Breach(path: module_path, line: 3, rule: gap_rule.entry_type_rule_name),
  ]
  let rows = [
    #(entries, "-> List(gap.Entry)", [], "the entries by the module's name"),
    #(entries <> ".{type Entry}", "-> List(Entry)", [], "the type by its name"),
    #(
      entries <> ".{type Entry as Gap}",
      "-> List(Gap)",
      [],
      "the type by another name",
    ),
    #(entries <> " as stated", "-> List(stated.Entry)", [], "an alias"),
    #(entries, "-> List(String)", other, "a list of another type"),
    #(entries, "-> gap.Entry", other, "one entry, not a list"),
    #(entries, "", other, "no annotation leaves the type unstated"),
    #(
      "import genesis_prime/unit/report.{type Entry}",
      "-> List(Entry)",
      other,
      "another module's Entry",
    ),
    #(
      "import genesis_prime/unit/gap",
      "-> List(gap.Entry)",
      other,
      "another module named gap",
    ),
  ]
  list.each(rows, fn(row) {
    let #(imports, annotation, expected, reason) = row
    assert gap_rule.breaches(rule: EntryType, files: [
        gaps_giving(imports, annotation),
      ])
      == expected
      as reason
  })
  rule_report.check_rows(rule: "gap_rule", rows: [
    #(
      "entry_type",
      gap_rule.breaches(
        rule: EntryType,
        files: repository.sources(under: ["src", "dev"]),
      ),
    ),
  ])
}
