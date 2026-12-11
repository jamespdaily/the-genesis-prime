//// No comment in the source names an issue or a pull request. The repository
//// keeps its reasoning in the code, the tests and the checks, so a pointer to
//// an issue or pull request in a `//`, `///` or `////` comment is a pointer
//// to something that is not the code.

import code_rule/source.{type Breach, type SourceFile}

/// Each comment of the file, whole-line or after code, that names an issue or
/// a pull request.
pub fn breaches(file _file: SourceFile) -> List(Breach) {
  panic as "the issue-link rule is not built yet"
}
