//// What fails the spell sweep's part besides the baseline: a crash, a refusal of a planned
//// ability that its raw rows do not explain, and a cast of an ability the plans leave out.

import bots/spell_sweep/answer.{type Answer}
import bots/spell_sweep/expect.{type Expected}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// A row the part fails on.
pub type Flag {
  /// An error-level log line was written, or a process exited, inside the press's window.
  Crashed(lines: List(String))
  /// A planned ability's press was refused with a result its raw rows do not explain
  /// (`expect.explained_refusals`): 4, the unknown spell, is never explained for a planned one.
  UnexplainedRefusal(result: Int)
  /// An ability the plans leave out was answered by something else than the refusal as an
  /// unknown spell (4); for a tier above 1 only a cast of its own spell counts, because a
  /// held tier the plans leave out plays the best lower tier.
  CastUnplanned
}

/// The flag of a press's answer, or none. `planned` is whether the plans hold the row.
/// A planned row's refusal is flagged unless its raw rows explain it (4 is never explained); a
/// planned row with no answer is held by the baseline. A row the plans leave out is flagged when
/// anything but the refusal as an unknown spell (4) answered it at tier 1, and when its own
/// spell cast at a tier above 1 (a held tier the plans leave out plays the best lower tier,
/// whose answer is another spell's).
pub fn of_answer(
  row row: Expected,
  tier tier: Int,
  planned planned: Bool,
  answer answer: Answer,
) -> Option(Flag) {
  case planned, answer {
    True, answer.Refused(result:) ->
      case list.contains(expect.explained_refusals(row:), result) {
        True -> None
        False -> Some(UnexplainedRefusal(result:))
      }
    True, _ -> None
    False, answer.Refused(result: 4) -> None
    False, answer.NotPressable -> None
    False, answer.Cast(..) -> Some(CastUnplanned)
    False, _ ->
      case tier {
        1 -> Some(CastUnplanned)
        _ -> None
      }
  }
}

/// The flag of the log lines written in a press's window, or none for no line.
pub fn of_crash(lines lines: List(String)) -> Option(Flag) {
  case lines {
    [] -> None
    _ -> Some(Crashed(lines:))
  }
}

/// The flag as a line a person reads.
pub fn describe(flag flag: Flag) -> String {
  case flag {
    Crashed(lines:) -> "crashed: " <> string.join(lines, " | ")
    UnexplainedRefusal(result:) ->
      "refused with result "
      <> int.to_string(result)
      <> " that its raw rows do not explain"
    CastUnplanned -> "answered though its plan is left out"
  }
}
