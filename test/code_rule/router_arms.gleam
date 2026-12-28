//// The router-arms rule: each arm of the character's routers is one call into a feature's step
//// module, so a change to how a feature treats a message it takes leaves the router alone.

import code_rule/source.{type Breach, type SourceFile, Breach}

/// A breach for each arm of a router of the file that holds more than one call.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  [Breach(path: file.path, line: 1, rule: "no arm is read yet")]
}
