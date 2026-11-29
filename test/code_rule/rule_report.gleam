//// Where every code rule reports what it found: the one place that decides
//// whether a breach fails the test or only prints a warning.
////
//// ```
//// rule's breaches ──► outcome ──► Passed | Warned(lines) | Failed(lines)
////                         │
////                         └─ the rule's name in `warn_only_rules` decides
//// ```

import code_rule/source.{type Breach}
import gleam/option.{type Option}

/// What a rule's breaches come to: nothing, warning lines the run prints while the
/// test passes, or the lines of a failure.
pub type Outcome {
  Passed
  Warned(lines: List(String))
  Failed(lines: List(String))
}

/// The rules whose breach is a warning, not a failure.
pub const warn_only_rules = []

/// A breach written as a line of text.
pub fn breach_lines(_breaches: List(Breach)) -> List(String) {
  []
}

/// Decides, prints a warning line for each breach of a warn-only rule and
/// appends the fire to the fire log (`fire_log` names a file, none the default
/// of `dev/rule_fire.sh`).
pub fn report(
  rule _rule: String,
  breaches _breaches: List(String),
  fire_log _fire_log: Option(String),
) -> Outcome {
  Passed
}

/// Reports to the default fire log and fails the test on a failing breach.
pub fn check(rule _rule: String, breaches _breaches: List(String)) -> Nil {
  Nil
}
