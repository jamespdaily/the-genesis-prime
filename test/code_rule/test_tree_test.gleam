//// The test-tree rule. Expected values are the approved test list on the tests-mirror issue
//// (#1649): a test module sits in the folder of the code it tests, so the tree of `test/` mirrors
//// the tree of `src/genesis_prime` and `dev`. Every case but the two tree tests is planted.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/test_tree
import gleam/list
import gleam/set
import gleam/string
import tools/owned_test
import unitest

/// The code the planted cases mirror: a level with a topic, a tool with a topic.
const code_paths = [
  "src/genesis_prime/unit/cast/cast.gleam",
  "src/genesis_prime/character/quest/objective.gleam",
  "dev/tools/coverage/plan.gleam", "dev/tools/coverage.gleam",
  "scripts/workflow/play_service/look.sh", "scripts/data/apply.py",
]

fn found(test_paths: List(String)) -> List(String) {
  test_tree.misplaced(test_paths:, code_paths:)
  |> list.map(fn(breach) { breach.path })
}

pub fn the_real_test_tree_has_no_misplaced_helper_file_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "test_tree",
    breaches: test_tree.misplaced_in_tree(repository.tracked_paths()),
  )
}

pub fn a_misplaced_helper_in_the_tracked_tree_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let tracked =
    list.append(code_paths, [
      "test/x_ffi.erl",
      "test/spells/x.sh",
      "test/unit/y_ffi.erl",
    ])
  assert list.map(test_tree.misplaced_in_tree(tracked), fn(breach) {
      breach.path
    })
    == ["test/x_ffi.erl", "test/spells/x.sh"]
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

/// Code beside a folder of only `.sql` files: the SQL folder is no code folder, its parent is.
const sql_paths = [
  "src/genesis_prime/platform/store/sql/save.sql",
  "src/genesis_prime/platform/store/store.gleam",
  "src/genesis_prime/platform/store/helper_ffi.erl",
  "dev/tools/add_account/sql/add.sql", "dev/tools/add_account.gleam",
  "dev/tools/script.mjs", "dev/tools/cast/sql/cast.sql",
  "dev/tools/cast/cast.mjs", "scripts/workflow/play_service/look.sh",
  "scripts/data/apply.py", "scripts/setup/check.py", "scripts/workflow/with_env",
]

fn found_in(
  test_paths: List(String),
  code_paths: List(String),
) -> List(String) {
  test_tree.misplaced(test_paths:, code_paths:)
  |> list.map(fn(breach) { breach.path })
}

pub fn a_test_module_in_a_folder_holding_only_sql_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a folder of only sql", "test/platform/store/sql/save_test.gleam", True),
    #(
      "a tool's folder of only sql",
      "test/tools/add_account/sql/x_test.gleam",
      True,
    ),
    #(
      "the parent with code beside the sql",
      "test/platform/store/x_test.gleam",
      False,
    ),
    #("a tool's gleam and sql", "test/tools/add_account_test.gleam", False),
    #("a tool's mjs beside its sql", "test/tools/cast/x_test.gleam", False),
  ]
  list.each(rows, fn(row) {
    let #(reason, path, breach) = row
    assert #(reason, found_in([path], sql_paths) == [path]) == #(reason, breach)
  })
}

pub fn the_real_sql_only_folders_are_not_code_folders_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let paths = repository.tracked_paths()
  let below_roots =
    list.filter_map(paths, fn(path) {
      case
        list.find(["src/genesis_prime/", "dev/"], string.starts_with(path, _))
      {
        Ok(root) -> Ok(#(string.remove_prefix(path, root), path))
        Error(Nil) -> Error(Nil)
      }
    })
  let folder_of = fn(relative: String) {
    string.split(relative, "/")
    |> list.reverse
    |> list.drop(1)
    |> list.reverse
    |> string.join("/")
  }
  let holds_code = fn(path: String) {
    list.any([".gleam", ".erl", ".mjs"], string.ends_with(path, _))
  }
  let with_code =
    list.filter(below_roots, fn(entry) { holds_code(entry.1) })
    |> list.map(fn(entry) { folder_of(entry.0) })
    |> set.from_list
  let all_folders =
    list.map(below_roots, fn(entry) { folder_of(entry.0) }) |> set.from_list
  let sql_only = set.difference(all_folders, with_code)
  let code_folders = test_tree.code_folders(paths)
  assert !set.is_empty(sql_only)
  assert set.to_list(set.intersection(sql_only, code_folders))
    |> list.filter(fn(folder) {
      // a folder with a code folder below it is a code folder as a parent
      !list.any(set.to_list(with_code), string.starts_with(_, folder <> "/"))
    })
    == []
  assert set.is_subset(with_code, code_folders)
}

pub fn a_test_module_below_a_group_that_mirrors_no_code_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a support folder below support", "test/support/a/b/x_test.gleam", True),
    #(
      "a code rule folder below code_rule",
      "test/code_rule/sub/x_test.gleam",
      True,
    ),
    #(
      "a folder below the migrations",
      "test/priv/migrations/sub/x_test.gleam",
      True,
    ),
    #("a scripts folder that is none", "test/scripts/ci/x_test.gleam", True),
    #(
      "a scripts folder that is one",
      "test/scripts/workflow/play_service/look_test.gleam",
      False,
    ),
    #("the scripts' data folder", "test/scripts/data/apply_test.gleam", False),
    #("the scripts' own folder", "test/scripts/x_test.gleam", False),
  ]
  list.each(rows, fn(row) {
    let #(reason, path, breach) = row
    assert #(reason, found_in([path], sql_paths) == [path]) == #(reason, breach)
  })
}

pub fn a_loose_helper_file_under_test_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a loose erlang helper", "test/x_ffi.erl", True),
    #("a loose shell helper", "test/x.sh", True),
    #("an erlang helper in no code folder", "test/spells/x_ffi.erl", True),
    #("an erlang helper in support", "test/support/x_ffi.erl", False),
    #("an erlang helper in a level", "test/unit/x_ffi.erl", False),
    #(
      "a shell helper in a scripts folder",
      "test/scripts/workflow/play_service/x.sh",
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, path, breach) = row
    assert #(reason, found([path]) == [path]) == #(reason, breach)
  })
}

pub fn a_quoted_text_with_an_escaped_quote_pairs_right_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rule =
    planted.file("test/code_rule/planted_rule.gleam", [
      "const gone = \"a\\\"b\" \"test/gone_test.gleam\"",
    ])
  assert planted.lines(test_tree.gone(files: [rule], existing: [])) == [1]
}
