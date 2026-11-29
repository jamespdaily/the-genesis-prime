//// Where every code rule reports what it found: the one place that decides
//// whether a breach fails the test or only prints a warning, and the one that
//// logs each fire.
////
//// ```
//// rule's breaches ──► report ──► Passed | Warned(lines) | Failed(lines)
////                        │
////                        ├─ `warn_only_rules` holds the names that only warn
////                        └─ a breach appends one line to the fire log
////                           (`dev/rule_fire.sh`, the writer the check script
////                           and the hooks use too)
//// ```

import code_rule/source.{type Breach}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import shellout

/// What a rule's breaches come to: nothing, warning lines the run prints while the
/// test passes, or the lines of a failure.
pub type Outcome {
  Passed
  Warned(lines: List(String))
  Failed(lines: List(String))
}

/// The rules whose breach is a warning, not a failure: the breach is reported
/// and no test fails on it.
pub const warn_only_rules = ["raw_type", "server_table", "order_coverage"]

/// A breach written as a line of text.
pub fn breach_lines(breaches: List(Breach)) -> List(String) {
  list.map(breaches, fn(breach) {
    breach.path <> ":" <> int.to_string(breach.line) <> ": " <> breach.rule
  })
}

/// Decides, words a `check WARNING: rule NAME: ...` line for each breach of a
/// warn-only rule (`check` prints them) and appends one line to the fire log for a rule with any
/// breach. `fire_log` names the file; none leaves it to `dev/rule_fire.sh`.
pub fn report(
  rule rule: String,
  breaches breaches: List(String),
  fire_log fire_log: Option(String),
) -> Outcome {
  case breaches {
    [] -> Passed
    [_, ..] ->
      case list.contains(warn_only_rules, rule) {
        True -> {
          let lines =
            list.map(breaches, fn(breach) {
              "check WARNING: rule " <> rule <> ": " <> breach
            })
          fire(rule:, kind: "warn", fire_log:)
          Warned(lines)
        }
        False -> {
          fire(rule:, kind: "fail", fire_log:)
          Failed(breaches)
        }
      }
  }
}

/// Reports to the default fire log and fails the test on a failing breach,
/// listing every line.
pub fn check(rule rule: String, breaches breaches: List(String)) -> Nil {
  case report(rule:, breaches:, fire_log: None) {
    Passed -> Nil
    Warned(lines) -> list.each(lines, io.println)
    Failed(lines) -> panic as { rule <> " broke:\n" <> string.join(lines, "\n") }
  }
}

/// `check` for the breaches of a rule that reports `Breach` values.
pub fn check_breaches(
  rule rule: String,
  breaches breaches: List(Breach),
) -> Nil {
  check(rule:, breaches: breach_lines(breaches))
}

fn fire(
  rule rule: String,
  kind kind: String,
  fire_log fire_log: Option(String),
) -> Nil {
  let environment = case fire_log {
    Some(path) -> [shellout.SetEnvironment([#("GENESIS_RULE_FIRE_LOG", path)])]
    None -> []
  }
  case
    shellout.command(
      run: "dev/rule_fire.sh",
      with: [rule, kind],
      in: ".",
      opt: environment,
    )
  {
    Ok(printed) -> io.print(printed)
    Error(#(_status, message)) ->
      io.println("check WARNING: rule fire log not written: " <> message)
  }
}
