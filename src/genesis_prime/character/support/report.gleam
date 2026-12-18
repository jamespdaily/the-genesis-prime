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
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/bug_report.{type BugReport}
import genesis_prime/data/message/player_report.{type PlayerReport}
import genesis_prime/data/message/suggestion.{type Suggestion}
import genesis_prime/data/table/bug_subcategory
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The most UTF-16 units a report's text holds: a marked guess. The client's own code caps
/// nothing; the stock bug window disables its send button above 500 characters
/// (`opcode.0x830`).
pub const text_units = 500

/// What the report leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Bug reports and suggestions",
      missing: "the client's code caps neither text and checks neither for empty text, and the stock bug window caps its text only by disabling its button above 500 characters: the server refuses a text over 500 UTF-16 units and an empty text, for both kinds, as marked server choices, logs the over-long text as a warning and the empty text (which the stock suggestion command sends) at debug level, and keeps the connection",
    ),
    gap.Entry(
      area: "Bug reports and suggestions",
      missing: "a text holding the UTF-16 unit 0 is refused with a warning, for both kinds: the client's conversion of the report window's text (0x14018f2d0) stops at the first 0 unit, so the stock client sends none, and Postgres cannot store one",
    ),
    gap.Entry(
      area: "Bug reports and suggestions",
      missing: "there is no limit on the reports one player may send: each one is a row, however many",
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
  /// The client's 0x06C5: a report about another player.
  ReportsPlayer(message: PlayerReport)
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

/// A report about another player the rule checked and the store is asked to save.
pub type PlayerDraft {
  PlayerDraft(
    reported_character_id: store.CharacterId,
    reason: Int,
    source: Int,
    unit_id: Option(Int),
    days_from_now: Float,
    ignore_permanently: Bool,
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
  /// The store is asked to save the report about a player.
  SavePlayer(draft: PlayerDraft)
}

/// What the rule does with the client's request. A bug report's subcategory must be a row of the
/// client's BugSubcategory table (the client's report window offers those and no other; the
/// value 0 is no row); the text of either kind must be 1 to `text_units` UTF-16 units and hold no
/// unit 0. A refusal asks nothing, a request that passes is a draft for the store, where the
/// client's 0 for a unit or a quest means none.
pub fn plan(
  asked asked: Asked,
  own _own: store.CharacterId,
  own_realm _own_realm: Int,
  tables tables: table_store.Tables,
) -> Plan {
  case asked {
    ReportsPlayer(..) -> Settled(effects: [])
    ReportsBug(message:) ->
      case
        bug_subcategory.get(
          tables:,
          id: id.BugSubcategoryId(message.subcategory_id),
        )
      {
        Error(Nil) ->
          refused(
            step.LogWarning,
            "a bug report names the subcategory "
              <> int.to_string(message.subcategory_id)
              <> ", which the client's table does not hold",
          )
        Ok(_) ->
          checked(Draft(
            kind: store.BugKind,
            subcategory_id: Some(message.subcategory_id),
            unit_id: none_when_zero(message.unit_id),
            quest_id: none_when_zero(message.quest_id),
            text: message.description,
          ))
      }
    Suggests(message:) ->
      checked(Draft(
        kind: store.SuggestionKind,
        subcategory_id: None,
        unit_id: None,
        quest_id: None,
        text: message.text,
      ))
  }
}

/// The draft when its text is 1 to `text_units` units with no unit 0, a refusal when not. The
/// stock client sends no unit 0, since its conversion of the window's text stops at the first
/// one (0x14018f2d0), and no empty bug report, but its suggestion command sends an empty text
/// when typed with no words: that refusal is routine and logs at debug level.
fn checked(draft: Draft) -> Plan {
  let units = bit_stream.utf16_units(draft.text)
  let count = list.length(units)
  case count {
    0 -> refused(step.LogDebug, "the text is empty")
    count if count > text_units ->
      refused(
        step.LogWarning,
        "the text holds "
          <> int.to_string(count)
          <> " UTF-16 units, over the "
          <> int.to_string(text_units)
          <> " the server keeps",
      )
    _ ->
      case list.contains(units, 0) {
        True -> refused(step.LogWarning, "the text holds the UTF-16 unit 0")
        False -> Save(draft:)
      }
  }
}

fn refused(level: LogLevel, why: String) -> Plan {
  Settled(effects: [Log(level:, text: "report refused: " <> why)])
}

/// The client sends 0 for no unit and for no quest.
fn none_when_zero(number: Int) -> Option(Int) {
  case number {
    0 -> None
    number -> Some(number)
  }
}

/// The store's ask for the draft from the character `character_id`.
pub fn save_request(
  draft draft: Draft,
  character_id character_id: store.CharacterId,
) -> store.Request {
  store.Support(request: store.SaveReport(
    character_id:,
    kind: draft.kind,
    subcategory_id: draft.subcategory_id,
    unit_id: draft.unit_id,
    quest_id: draft.quest_id,
    text: draft.text,
  ))
}

/// The store's ask for the draft of a report about a player from the character `character_id`.
pub fn save_player_request(
  draft draft: PlayerDraft,
  character_id character_id: store.CharacterId,
) -> store.Request {
  store.Support(request: store.SavePlayerReport(
    character_id:,
    reported_character_id: draft.reported_character_id,
    reason: draft.reason,
    source: draft.source,
    unit_id: draft.unit_id,
    days_from_now: draft.days_from_now,
    ignore_permanently: draft.ignore_permanently,
    text: draft.text,
  ))
}

/// What the answer to the save leads to: a saved report is logged at info level, a refusal of the
/// row as an error, since the rule checked what the table's checks hold.
pub fn saved(answer answer: store.SupportAnswer) -> List(Effect) {
  case answer {
    store.ReportSaved(report_id:) -> [
      Log(
        level: step.LogInfo,
        text: "report " <> int.to_string(report_id) <> " saved",
      ),
    ]
    store.ReportRefused(constraint:) -> [
      Log(
        level: step.LogError,
        text: "the store refused a report for the constraint " <> constraint,
      ),
    ]
  }
}
