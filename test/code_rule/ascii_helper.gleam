//// The ASCII-helper rule: the digit, letter, alphanumeric and hex tests of a grapheme live in
//// `genesis_prime/platform/ascii` and nowhere else.

import code_rule/source.{type Breach, type SourceFile}

/// The one file that holds the tests.
pub const home = "src/genesis_prime/platform/ascii.gleam"

/// Each spelled-out set of digits in the file, one breach on the line where it starts.
pub fn digit_sets(file file: SourceFile) -> List(Breach) {
  let _ = file
  panic as "digit_sets is not written yet"
}

/// Each function of the file named for a character test, one breach on its line.
pub fn definitions(file file: SourceFile) -> List(Breach) {
  let _ = file
  panic as "definitions is not written yet"
}
