//// The player's bug report (0x0830) and suggestion (0x0833): each is checked as the client allows,
//// then the store is asked to save it as one row. The client expects no answer to either, so a
//// refusal and a save are logged and nothing is sent back. A pure rule: the character's rule asks
//// the store and carries the effects out.
////
//// ```
//// 0x0830 / 0x0833 ─▶ plan ─▶ Settled(effects)   a refusal, logged, nothing asked
////                         └▶ Save(draft) ─ the store inserts the row ─▶ saved ─▶ effects
//// ```

import genesis_prime/data/gap
import genesis_prime/data/message/bug_report.{type BugReport}
import genesis_prime/data/message/suggestion.{type Suggestion}
import genesis_prime/data/table/bug_subcategory
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store
import gleam/option.{type Option}

/// The most UTF-16 units a report's text holds: a marked guess. The client's own code caps
/// nothing; the stock bug window disables its send button above 500 characters
/// (`opcode.0x830`).
pub const text_units = 500

/// What the report leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Bug reports and suggestions",
      missing: "the client's code caps neither text and checks neither for empty text, and the stock bug window caps its text only by disabling its button above 500 characters: the server refuses a text over 500 UTF-16 units and an empty text, for both kinds, as marked server choices, logs the refusal as a warning and keeps the connection",
    ),
    gap.Entry(
      area: "Bug reports and suggestions",
      missing: "the unit id and the quest id of a bug report are saved as the client sent them, with no check that the unit or the quest exists, and nothing reads the saved reports: no staff tool lists them",
    ),
  ]
}

/// What the client asked of its report window.
pub type Asked {
  /// The client's 0x0830: a bug report.
  ReportsBug(message: BugReport)
  /// The client's 0x0833: a suggestion.
  Suggests(message: Suggestion)
}

/// A report the rule checked and the store is asked to save.
pub type Draft {
  Draft(
    kind: store.ReportKind,
    subcategory_id: Option(Int),
    unit_id: Option(Int),
    quest_id: Option(Int),
    text: String,
  )
}

/// What the rule carries out, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
}

/// What the rule does with the client's request before it asks the store anything.
pub type Plan {
  /// The request is refused or logged here: nothing is asked.
  Settled(effects: List(Effect))
  /// The store is asked to save the draft.
  Save(draft: Draft)
}

/// What the rule does with the client's request: the stub decides nothing, and reads the table
/// of the subcategories so that the server loads it.
pub fn plan(asked _asked: Asked, tables tables: table_store.Tables) -> Plan {
  let _subcategories = bug_subcategory.all(tables)
  Settled(effects: [])
}

/// The store's ask for the draft from the character `character_id`: the stub asks for nothing.
pub fn save_request(
  draft _draft: Draft,
  character_id character_id: store.CharacterId,
) -> store.Request {
  store.Support(request: store.SaveReport(
    character_id:,
    kind: store.BugKind,
    subcategory_id: option.None,
    unit_id: option.None,
    quest_id: option.None,
    text: "",
  ))
}

/// What the answer to the save leads to: the stub logs nothing.
pub fn saved(answer _answer: store.SupportAnswer) -> List(Effect) {
  []
}
