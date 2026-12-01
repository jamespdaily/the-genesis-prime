//// The test-tree rule. Expected values are the approved test list on the tests-mirror issue
//// (#1649): a test module sits in the folder of the code it tests, so the tree of `test/` mirrors
//// the tree of `src/genesis_prime` and `dev`. Every case but the two tree tests is planted.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/test_tree
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The code the planted cases mirror: a level with a topic, a tool with a topic.
const code_paths = [
  "src/genesis_prime/unit/cast/cast.gleam",
  "src/genesis_prime/character/quest/objective.gleam",
  "dev/tools/coverage/plan.gleam", "dev/tools/coverage.gleam",
]

fn found(test_paths: List(String)) -> List(String) {
  test_tree.misplaced(test_paths:, code_paths:)
  |> list.map(fn(breach) { breach.path })
}

pub fn the_real_test_tree_has_no_misplaced_test_module_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let paths = repository.tracked_paths()
  let test_paths =
    list.filter(paths, fn(path) {
      string.starts_with(path, "test/") && string.ends_with(path, ".gleam")
    })
  rule_report.check_breaches(
    rule: "test_tree",
    breaches: test_tree.misplaced(test_paths:, code_paths: paths),
  )
}

pub fn a_test_module_loose_under_test_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a loose test", "test/planted_flat_test.gleam", True),
    #("a loose support module", "test/planted_flat_support.gleam", True),
    #("the runner", "test/genesis_prime_test.gleam", False),
    #(
      "the runner's name in a folder that names no code",
      "test/spells/genesis_prime_test.gleam",
      True,
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, path, breach) = row
    assert #(reason, found([path]) == [path]) == #(reason, breach)
  })
}

pub fn a_test_module_in_a_folder_that_names_no_code_or_listed_group_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a folder that names no code", "test/spells/cast_test.gleam"),
    #("a level the code does not have", "test/game/cast_test.gleam"),
    #("a topic the level does not have", "test/unit/quest/cast_test.gleam"),
    #("a topic one level too deep", "test/unit/cast/deep/cast_test.gleam"),
    #("data folders hold no module", "test/fixture/cast_test.gleam"),
    #("a migration folder that is not priv", "test/migrations/cast_test.gleam"),
    #("a scripts-like folder", "test/script/cast_test.gleam"),
  ]
  list.each(rows, fn(row) {
    let #(reason, path) = row
    assert #(reason, found([path])) == #(reason, [path])
  })
}

pub fn a_test_module_in_a_level_a_tool_or_a_listed_group_folder_is_clean_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a level", "test/unit/cast_test.gleam"),
    #("a topic", "test/unit/cast/cast_test.gleam"),
    #("a tool", "test/tools/coverage_test.gleam"),
    #("a tool's topic", "test/tools/coverage/plan_test.gleam"),
    #("the code rules", "test/code_rule/atom_test.gleam"),
    #("the support modules", "test/support/helper.gleam"),
    #("the migration files", "test/priv/migrations/spawn_test.gleam"),
    #("the scripts", "test/scripts/workflow/play_service/look_test.gleam"),
    #("the scripts' own folder", "test/scripts/data/apply_test.gleam"),
  ]
  list.each(rows, fn(row) {
    let #(reason, path) = row
    assert #(reason, found([path])) == #(reason, [])
  })
}

pub fn a_test_path_a_code_rule_names_is_a_file_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let paths = repository.tracked_paths()
  let rules =
    repository.sources(["test"])
    |> list.filter(fn(file) {
      string.starts_with(file.path, "test/code_rule/")
      && !string.ends_with(file.path, "_test.gleam")
    })
  rule_report.check_breaches(
    rule: "test_tree",
    breaches: test_tree.gone(files: rules, existing: paths),
  )
}

pub fn a_rule_list_naming_a_gone_test_file_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rule =
    planted.file("test/code_rule/planted_rule.gleam", [
      "const kept = \"test/unit/cast_test.gleam\"",
      "const gone = \"test/planted_flat_test.gleam\"",
      "const helper = \"test/support/cast_ffi.erl\"",
      "const not_a_test_path = \"data/cast_test.gleam\"",
    ])
  let existing = ["test/unit/cast_test.gleam"]
  assert planted.lines(test_tree.gone(files: [rule], existing:)) == [2, 3]
  assert test_tree.gone(files: [rule], existing: [
      "test/unit/cast_test.gleam",
      "test/planted_flat_test.gleam",
      "test/support/cast_ffi.erl",
    ])
    == []
}
