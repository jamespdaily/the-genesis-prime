//// The character rule's checks of a bug report (0x0830) and a suggestion (0x0833): a request
//// the client's own window can send is saved, and one it cannot is refused, no ask and no end
//// of the connection: a warning for a value the stock client cannot send, a debug line for the
//// empty text the stock `/suggest` sends. Expected values come from these places.
//// - `opcode.0x830`: the subcategory is a row of the client's BugSubcategory table (38 rows, ids
////   1 to 38), and a report holds that, a unit id, a quest id and a text. The stock window keeps
////   its send button off above 500 characters and checks nothing else.
//// - `opcode.0x833`: a suggestion is one text, and the slash command sends it unchecked.
//// - The server's choices, marked as such in `genesis_prime/character/support/report`: a text
////   over 500 UTF-16 units is refused, and so is an empty text of either kind; a number the
////   client sent as 0 (no unit, no quest) is saved as absent.
//// - `0x14018f2d0` (the client's conversion of the report window's text to wide units) stops at
////   the first 0 unit, so the stock client never sends one: a text holding a 0 unit is refused,
////   since Postgres cannot store it.

import character/world_entry_support
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, Log}
import genesis_prime/character/character_rule
import genesis_prime/character/message as character_message
import genesis_prime/character/support/report
import genesis_prime/data/message/bug_report.{BugReport}
import genesis_prime/data/message/suggestion.{Suggestion}
import genesis_prime/data/table/bug_subcategory
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/friendship_support
import tools/owned_test

/// The most UTF-16 units a text holds: the server's choice.
const most_units = 500

/// The rule's step on the client's request, and the character's id.
fn taken(asked asked: report.Asked) -> #(store.CharacterId, List(Out)) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(_held, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.ReportAsked(
        asked:,
        own_realm: friendship_support.realm(),
      ),
    )
  #(player.character.character_id, outs)
}

/// A bug report of the subcategory with this text, no unit and no quest.
fn bug(subcategory subcategory: Int, text text: String) -> report.Asked {
  report.ReportsBug(message: BugReport(
    subcategory_id: subcategory,
    unit_id: 0,
    quest_id: 0,
    description: text,
  ))
}

/// Whether the outs are one log line of this level and no ask: the refusal.
fn refused(outs outs: List(Out), level level: step.LogLevel) -> Bool {
  case outs {
    [Log(level: logged, ..)] -> logged == level
    _ -> False
  }
}

/// Whether the outs are the ask to save the request.
fn saves(outs outs: List(Out), request request: store.SupportRequest) -> Bool {
  outs
  == [
    Ask(request: store.Support(request:), kind: character_ask.SavingReport),
  ]
}

pub fn bug_report_unknown_subcategory_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = bug_subcategory.all(character_tables.shared())
  assert list.length(rows) == 38 as "the client's table holds 38 subcategories"
  // Every row of the client's table is accepted, with the unit and the quest as sent.
  list.each(rows, fn(row) {
    let asked =
      report.ReportsBug(message: BugReport(
        subcategory_id: row.id,
        unit_id: 77,
        quest_id: 0,
        description: "It breaks",
      ))
    let #(who, outs) = taken(asked:)
    assert saves(
      outs:,
      request: store.SaveReport(
        character_id: who,
        kind: store.BugKind,
        subcategory_id: Some(row.id),
        unit_id: Some(77),
        quest_id: None,
        text: "It breaks",
      ),
    )
      as { "subcategory " <> int.to_string(row.id) <> " is saved" }
  })
  // An id outside the table: 0 (the client's value for none), the id after the last row, and the
  // top of the field's 16 bits.
  list.each([0, 39, 65_535], fn(id) {
    let #(_, outs) = taken(asked: bug(subcategory: id, text: "It breaks"))
    assert refused(outs:, level: step.LogWarning)
      as {
        "subcategory "
        <> int.to_string(id)
        <> " is refused with a warning, nothing asked"
      }
  })
}

pub fn bug_report_text_over_500_units_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: what the text is, and whether the rule saves it. A character of two UTF-16 units
  // counts as two.
  let two_units = units_of(units: [0xD83D, 0xDE00])
  list.each(
    [
      #("500 letters", string.repeat("a", most_units), True),
      #("501 letters", string.repeat("a", most_units + 1), False),
      #("250 characters of two units", string.repeat(two_units, 250), True),
      #("251 characters of two units", string.repeat(two_units, 251), False),
    ],
    fn(row) {
      let #(what, text, saved) = row
      let #(who, outs) = taken(asked: bug(subcategory: 1, text:))
      // A text that fits is saved as sent; one that does not is refused with a warning.
      let as_expected = case saved {
        True ->
          saves(
            outs:,
            request: store.SaveReport(
              character_id: who,
              kind: store.BugKind,
              subcategory_id: Some(1),
              unit_id: None,
              quest_id: None,
              text:,
            ),
          )
        False -> refused(outs:, level: step.LogWarning)
      }
      assert as_expected
        as {
          what
          <> " is saved as sent when it fits and refused with a warning when not"
        }
    },
  )
  // The same bound holds for a suggestion.
  let #(_, outs) =
    taken(
      asked: report.Suggests(
        message: Suggestion(text: string.repeat("a", most_units + 1)),
      ),
    )
  assert refused(outs:, level: step.LogWarning)
    as "a suggestion over 500 units is refused with a warning"
}

pub fn suggestion_empty_text_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, outs) = taken(asked: report.Suggests(message: Suggestion(text: "")))
  assert refused(outs:, level: step.LogDebug)
    as "an empty suggestion, which the stock /suggest sends, is refused at debug level"
  let #(_, outs) = taken(asked: bug(subcategory: 1, text: ""))
  assert refused(outs:, level: step.LogDebug)
    as "an empty bug report is refused at debug level"
  let #(who, outs) =
    taken(asked: report.Suggests(message: Suggestion(text: "More benches")))
  assert saves(
    outs:,
    request: store.SaveReport(
      character_id: who,
      kind: store.SuggestionKind,
      subcategory_id: None,
      unit_id: None,
      quest_id: None,
      text: "More benches",
    ),
  )
    as "a suggestion with a text is saved, with no category"
}

pub fn a_text_with_a_nul_unit_is_refused_and_nothing_is_saved_test() -> Nil {
  use <- owned_test.run(10_000)
  // The unit 0 sits first, in the middle and last: the stock client sends none of them.
  list.each(
    [
      #("first", [0x0000, 0x61, 0x62]),
      #("in the middle", [0x61, 0x0000, 0x62]),
      #("last", [0x61, 0x62, 0x0000]),
    ],
    fn(row) {
      let #(place, units) = row
      let text = units_of(units:)
      let #(_, outs) = taken(asked: bug(subcategory: 1, text:))
      assert refused(outs:, level: step.LogWarning)
        as {
          "a bug report with a 0 unit " <> place <> " is refused, nothing saved"
        }
      let #(_, outs) = taken(asked: report.Suggests(message: Suggestion(text:)))
      assert refused(outs:, level: step.LogWarning)
        as {
          "a suggestion with a 0 unit " <> place <> " is refused, nothing saved"
        }
    },
  )
}

/// The text of these UTF-16 units.
fn units_of(units units: List(Int)) -> String {
  friendship_support.text(units:)
}
