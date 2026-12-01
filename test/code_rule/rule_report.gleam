//// Where every code rule reports what it found: the one place that decides
//// whether a breach fails the test or only prints a warning, and the one that
//// logs each fire.
////
//// ```
//// rule's breaches ──► report ──► Passed | Warned(lines) | Failed(lines)
////                        │
////                        ├─ `warn_only_rules` holds the names that only warn
////                        └─ a breach appends one line to the fire log
////                           (`scripts/workflow/rule_fire.sh`, the writer the check script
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
/// breach. `fire_log` names the file; none leaves it to `scripts/workflow/rule_fire.sh`.
pub fn report(
  rule rule: String,
  breaches breaches: List(String),
  fire_log fire_log: Option(String),
) -> Outcome {
  report_rows(rule:, rows: [#("", breaches)], fire_log:)
}

/// `report` for a rule of rows: each row is a name and its breaches, and each row with a
/// breach appends its own line, named `RULE/ROW` (spaces of the row's name written as `_`),
/// so the log counts the row that fired. A row named "" is the rule itself.
pub fn report_rows(
  rule rule: String,
  rows rows: List(#(String, List(String))),
  fire_log fire_log: Option(String),
) -> Outcome {
  let fired = list.filter(rows, fn(row) { row.1 != [] })
  let breaches = list.flat_map(fired, fn(row) { row.1 })
  case breaches {
    [] -> Passed
    [_, ..] -> {
      let warns = list.contains(warn_only_rules, rule)
      let kind = case warns {
        True -> "warn"
        False -> "fail"
      }
      list.each(fired, fn(row) {
        fire(rule: fire_name(rule:, row: row.0), kind:, fire_log:)
      })
      case warns {
        True ->
          Warned(
            list.map(breaches, fn(breach) {
              "check WARNING: rule " <> rule <> ": " <> breach
            }),
          )
        False -> Failed(breaches)
      }
    }
  }
}

fn fire_name(rule rule: String, row row: String) -> String {
  case row {
    "" -> rule
    _ -> rule <> "/" <> string.replace(row, " ", "_")
  }
}

/// Reports to the default fire log and fails the test on a failing breach,
/// listing every line.
pub fn check(rule rule: String, breaches breaches: List(String)) -> Nil {
  finish(rule:, outcome: report(rule:, breaches:, fire_log: None))
}

/// `check` for a rule of rows, each a name and its breaches: the fire log names the rows
/// that fired.
pub fn check_rows(
  rule rule: String,
  rows rows: List(#(String, List(Breach))),
) -> Nil {
  let rows = list.map(rows, fn(row) { #(row.0, breach_lines(row.1)) })
  finish(rule:, outcome: report_rows(rule:, rows:, fire_log: None))
}

/// `check` for the breaches of a rule that reports `Breach` values.
pub fn check_breaches(
  rule rule: String,
  breaches breaches: List(Breach),
) -> Nil {
  check(rule:, breaches: breach_lines(breaches))
}

fn finish(rule rule: String, outcome outcome: Outcome) -> Nil {
  case outcome {
    Passed -> Nil
    Warned(lines) -> list.each(lines, io.println)
    Failed(lines) -> panic as { rule <> " broke:\n" <> string.join(lines, "\n") }
  }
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
  let environment = [shellout.LetBeStderr, ..environment]
  case
    shellout.command(
      run: "scripts/workflow/rule_fire.sh",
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
