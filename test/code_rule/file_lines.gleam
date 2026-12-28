//// The file-lines rule: the character's rule file and each of its step modules hold no more
//// lines than their ceiling, so a file that many features edit cannot grow back.

import code_rule/source.{type Breach, type SourceFile}

/// A breach for each file of the character that has more lines than its ceiling.
pub fn breaches(files _files: List(SourceFile)) -> List(Breach) {
  panic as "not written"
}
