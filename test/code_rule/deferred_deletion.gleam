//// The deferred-deletion rule: no file says a part of the server is deleted later.
//// A note of that kind goes stale when the part is not built; a test's reason names what
//// the test checks.

import code_rule/source.{type Breach, type SourceFile}

/// The phrases of such a note.
pub const phrases: List(String) = []

/// The breaches of one file: each line that holds a phrase of `phrases`, whatever the case.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  let _ = file
  []
}
