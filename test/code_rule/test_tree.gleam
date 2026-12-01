//// The test-tree rule: the tests mirror the code.

import code_rule/source.{type Breach, type SourceFile}

/// The test modules that stand in the wrong place.
pub fn misplaced(
  test_paths test_paths: List(String),
  code_paths code_paths: List(String),
) -> List(Breach) {
  let _ = #(test_paths, code_paths)
  panic as "not built"
}

/// The test paths the files name that are no file.
pub fn gone(
  files files: List(SourceFile),
  existing existing: List(String),
) -> List(Breach) {
  let _ = #(files, existing)
  panic as "not built"
}
