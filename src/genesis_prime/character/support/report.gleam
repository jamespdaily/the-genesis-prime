//// The player's bug report (0x0830), suggestion (0x0833) and report about another player
//// (0x06C5): each is checked as the client allows, then the store is asked to save it as one row.
//// The client expects no answer to any of them, so a refusal and a save are logged and nothing is
//// sent back; a player report that asks to ignore the player then has the friendship rule add the
//// ignore entry, which tells the client as its own add does. A pure rule: the character's rule
//// asks the store and carries the effects out.
////
//// ```
//// 0x0830 / 0x0833 / 0x06C5 ─▶ plan ─▶ Settled(effects)   a refusal, logged, nothing asked
////                                   ├▶ Save(draft) ─ the store inserts the row ─▶ saved ─▶ effects
////                                   ├▶ SavePlayer(draft) ─ the store inserts the row ─▶ player_saved
////                                   │     ─▶ effects, and the ignore add when the report asked
////                                   └▶ FindPlayer(name, facts) ─ the store finds the name
////                                         ─▶ found_player ─▶ SavePlayer or a refusal
//// ```

import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/friend_invite
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/bug_report.{type BugReport}
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_report.{type PlayerReport, PlayerReport}
import genesis_prime/data/message/suggestion.{type Suggestion}
import genesis_prime/data/table/bug_subcategory
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The most UTF-16 units a report's text holds: a marked guess. The client's own code caps
/// nothing; the stock bug window disables its send button above 500 characters
/// (`opcode.0x830`).
pub const text_units = 500

/// The most a character id or a unit id is as the store keeps it, a signed 64-bit number: a larger
/// number the client's 64-bit field can hold is not a character of this server.
const largest_stored_id = 9_223_372_036_854_775_807

/// The most UTF-16 units the text of a report about a player holds: the chat line's, since a
/// report made from the chat window carries the reported line as its text (`0x140731740`).
const player_text_units = chat.longest_line

/// The sources whose report window lets the player pick any reason: Default 0, InWorld 4 and
/// PvpMatch 7 (`0x14073edb0`, `ReportPlayer.lua` lines 181 to 220). Every other source hides the
/// picker, and its report goes out with the reason it was built with, Spam 0
/// (`0x14070f5d0`, `0x140731740`).
const sources_offering_every_reason = [0, 4, 7]

/// The source of a report from the report window's name box (Default, 0), whose identity is zero
/// and whose text is the typed name (`0x1407058b0`).
const typed_name_source = 0

/// The source of a report of a friend invite (FriendRequest, 2), whose identity is zero and whose
/// context is the invite's id (`0x14070f5d0`).
const friend_invite_source = 2

/// The largest reason and the largest source the client's enumerations hold
/// (`lua.IncidentReportLib.CodeEnumReportPlayerReason`, `...CodeEnumReportPlayerSource`).
const largest_reason = 3

const largest_source = 11

/// The constraint the store names when the reported character does not exist.
const reported_character_gone = "support_report_reported_character_exists"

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
    gap.Entry(
      area: "Reports about a player",
      missing: "the client's code checks nothing of a report about a player beyond the ranges of its enumerations and which reasons its window offers for a source, and the server keeps those checks: a reason above 3, a source above 11, and a reason the source's window cannot send (every reason is sent from the sources 0, 4 and 7, Spam alone from any other) are refused with a warning, and the connection stays",
    ),
    gap.Entry(
      area: "Reports about a player",
      missing: "the server's own choices, marked guesses: a report of the reporter's own character is refused, since the client's window hides it but its typed name and its add-ons can send it; a character of another realm and an id or a unit id above 2^63-1 are refused, since the store keeps no such number; a text over 501 UTF-16 units (the chat line's most, since a chat report carries the line) or holding the unit 0 is refused, and an empty text is saved, since the client sends one for a report made on a unit; a time of days above 0, which the client's own report never holds, is saved as sent; a time that is not a finite number is refused",
    ),
    gap.Entry(
      area: "Reports about a player",
      missing: "a report of a character that does not exist is refused with a warning and saved nowhere, as a marked guess; a reported character deleted after the save is cleared from the row, and the row stays",
    ),
    gap.Entry(
      area: "Reports about a player",
      missing: "a report with the identity zero (realm 0, id 0), which the client sends when it names no character: from the name box (source 0) the character is the one the text names as a name, and from a friend invite (source 2) the character is the one that sent the invite the character holds under the context id, which is no unit, so it is saved as none; a name no character has, an invite not held, and a report from any other source with the identity zero are refused with a warning. A guild or circle invite report (source 6) is refused, since the invite's report id is sent as 0 (open in the schema), and so are the arena and warparty invite reports (source 6) and the account friend invite reports (source 9), whose invites the server does not send",
    ),
    gap.Entry(
      area: "Reports about a player",
      missing: "the ignore bit: the client adds no entry itself, so the server adds the ignore entry for the reported character after the row is saved, by the friendship rule's add by identity, as a marked guess of what the bit asks; the reporter is told as for an add of its own (the entry, or the refusal when the list is full or the entry is held), and the report stays saved whichever it is",
    ),
    gap.Entry(
      area: "Reports about a player",
      missing: "there is no limit on the reports one player may send, the same player may be reported again and again, and nothing reads the saved reports: no staff tool lists them, and the reported player is told nothing",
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

/// What a report about another player holds besides the character it is about, checked.
pub type PlayerFacts {
  PlayerFacts(
    reason: Int,
    source: Int,
    unit_id: Option(Int),
    days_from_now: Float,
    ignore_permanently: Bool,
    text: String,
  )
}

/// A report about another player the rule checked and the store is asked to save.
pub type PlayerDraft {
  PlayerDraft(reported_character_id: store.CharacterId, facts: PlayerFacts)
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
  /// The report names no character, only the name `name` the player typed: the store is asked to
  /// find it, and `found_player` says what the answer leads to.
  FindPlayer(name: String, facts: PlayerFacts)
}

/// What the rule does with the client's request. A report about a player must name a character
/// of this server's realm other than the reporter, or carry the identity zero and name one by the
/// typed name or the friend invite `invites` holds; a source of 0 to 11, a reason of 0 to 3 that
/// its source sends, a unit id and an id that fit the 63 bits the store keeps, a finite days
/// value, and a text of 0 to `player_text_units` units with no unit 0.
/// A bug report's subcategory must be a row of the
/// client's BugSubcategory table (the client's report window offers those and no other; the
/// value 0 is no row); the text of either kind must be 1 to `text_units` UTF-16 units and hold no
/// unit 0. A refusal asks nothing, a request that passes is a draft for the store, where the
/// client's 0 for a unit or a quest means none.
pub fn plan(
  asked asked: Asked,
  own own: store.CharacterId,
  own_realm own_realm: Int,
  invites invites: List(friend_invite.Held),
  tables tables: table_store.Tables,
) -> Plan {
  case asked {
    ReportsPlayer(message:) ->
      case player_plan(message:, own:, own_realm:, invites:) {
        Ok(plan) | Error(plan) -> plan
      }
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
  case text_refusal(text: draft.text, most: text_units, empty_allowed: False) {
    Ok(Nil) -> Save(draft:)
    Error(plan) -> plan
  }
}

/// `Ok` when the text is within `most` UTF-16 units and holds no unit 0, and is not empty
/// unless `empty_allowed`; the refusal when not.
fn text_refusal(
  text text: String,
  most most: Int,
  empty_allowed empty_allowed: Bool,
) -> Result(Nil, Plan) {
  let units = bit_stream.utf16_units(text)
  let count = list.length(units)
  case count {
    0 if !empty_allowed -> Error(refused(step.LogDebug, "the text is empty"))
    count if count > most ->
      Error(refused(
        step.LogWarning,
        "the text holds "
          <> int.to_string(count)
          <> " UTF-16 units, over the "
          <> int.to_string(most)
          <> " the server keeps",
      ))
    _ ->
      case list.contains(units, 0) {
        True ->
          Error(refused(step.LogWarning, "the text holds the UTF-16 unit 0"))
        False -> Ok(Nil)
      }
  }
}

/// The plan for a report about a player, or the refusal: each check is of a value the client's
/// own window cannot send (its sources, its reasons per source, its enumerations, its own
/// character) or of one the store cannot keep. The identity zero (realm 0, id 0) is what the
/// client sends when it names no character: it is no unknown character, but a report whose
/// character comes from the typed name (source 0) or the held friend invite (source 2).
fn player_plan(
  message message: PlayerReport,
  own own: store.CharacterId,
  own_realm own_realm: Int,
  invites invites: List(friend_invite.Held),
) -> Result(Plan, Plan) {
  let PlayerReport(
    realm_id:,
    character_id:,
    reason:,
    source:,
    text:,
    context_id:,
    days_from_now:,
    ignore_permanently:,
  ) = message
  use <- refuse_when(
    context_id > largest_stored_id,
    "the unit id " <> int.to_string(context_id) <> " is no id the server keeps",
  )
  use <- refuse_when(
    reason > largest_reason,
    "the reason " <> int.to_string(reason) <> " is not one of the client's four",
  )
  use <- refuse_when(
    source > largest_source,
    "the source "
      <> int.to_string(source)
      <> " is not one of the client's twelve",
  )
  use <- refuse_when(
    !offers(source:, reason:),
    "the client's window offers the reason "
      <> int.to_string(reason)
      <> " for no report from the source "
      <> int.to_string(source),
  )
  use days <- result.try(
    float32.bits(number: days_from_now)
    |> result.try(float32.value)
    |> result.replace_error(refused(
      step.LogWarning,
      "the days of the report's time are not a finite number",
    )),
  )
  use Nil <- result.try(text_refusal(
    text:,
    most: player_text_units,
    empty_allowed: True,
  ))
  let facts =
    PlayerFacts(
      reason:,
      source:,
      unit_id: none_when_zero(context_id),
      days_from_now: days,
      ignore_permanently: ignore_permanently == 1,
      text:,
    )
  case realm_id, character_id {
    0, 0 -> named_by_context(facts:, context_id:, own:, invites:)
    _, _ -> {
      use <- refuse_when(
        realm_id != own_realm,
        "the reported character is of the realm "
          <> int.to_string(realm_id)
          <> ", not the realm "
          <> int.to_string(own_realm)
          <> " this server serves",
      )
      use <- refuse_when(
        character_id > largest_stored_id,
        "the reported character id "
          <> int.to_string(character_id)
          <> " is no id the server keeps",
      )
      Ok(drafted(
        character_id: store.character_id(number: character_id),
        facts:,
        own:,
      ))
    }
  }
}

/// The plan for a report with the identity zero: from the name box (source 0) the store finds
/// the character the text names; from a friend invite (source 2) the character is the sender of
/// the invite held under the context id, whose id is no unit; a report of any other source
/// names nothing the server holds: it keeps no guild invite's report id, and sends no circle,
/// arena, warparty or account friend invite.
fn named_by_context(
  facts facts: PlayerFacts,
  context_id context_id: Int,
  own own: store.CharacterId,
  invites invites: List(friend_invite.Held),
) -> Result(Plan, Plan) {
  case facts.source {
    source if source == typed_name_source ->
      Ok(FindPlayer(name: facts.text, facts:))
    source if source == friend_invite_source ->
      case list.find(invites, fn(held) { held.id == context_id }) {
        Ok(held) ->
          Ok(drafted(
            character_id: store.character_id(number: held.sender.character_id),
            facts: PlayerFacts(..facts, unit_id: None),
            own:,
          ))
        Error(Nil) ->
          Error(refused(
            step.LogWarning,
            "the report names no character, and the character holds no friend invite "
              <> int.to_string(context_id),
          ))
      }
    source ->
      Error(refused(
        step.LogWarning,
        "the report names no character, and the server holds no invite of the source "
          <> int.to_string(source),
      ))
  }
}

/// The save of the report about the character, or the refusal when it is the reporter's own.
fn drafted(
  character_id character_id: store.CharacterId,
  facts facts: PlayerFacts,
  own own: store.CharacterId,
) -> Plan {
  case character_id == own {
    True ->
      refused(step.LogWarning, "the reported character is the reporter's own")
    False ->
      SavePlayer(draft: PlayerDraft(reported_character_id: character_id, facts:))
  }
}

/// What the store's answer to the find of a typed name leads to: the save when it found a
/// character other than the reporter, a warning when it found none. An answer of another kind is
/// `Error(Nil)`, for the caller to log as unexpected.
pub fn found_player(
  facts facts: PlayerFacts,
  own own: store.CharacterId,
  answer answer: store.FriendshipsAnswer,
) -> Result(Plan, Nil) {
  case answer {
    store.CharacterFound(character_id:, ..) ->
      Ok(drafted(character_id:, facts:, own:))
    store.CharacterNotFound ->
      Ok(refused(step.LogWarning, "no character is named " <> facts.text))
    store.FriendshipSaved(..)
    | store.FriendshipAlreadyStored(..)
    | store.FriendshipMissing
    | store.FriendshipNotHeld
    | store.FriendshipRefused(..)
    | store.FriendshipsAccepted(..)
    | store.FriendshipAcceptRefused(..) -> Error(Nil)
  }
}

/// Whether the client's window sends the reason for a report from the source
/// (`0x14073edb0`, `ReportPlayer.lua` lines 181 to 220): every reason from Default, InWorld and
/// PvpMatch, Spam alone from the others, whose window hides the reason picker.
fn offers(source source: Int, reason reason: Int) -> Bool {
  list.contains(sources_offering_every_reason, source) || reason == 0
}

/// The refusal with this reason when the condition holds, else what `otherwise` gives.
fn refuse_when(
  condition condition: Bool,
  why why: String,
  otherwise otherwise: fn() -> Result(a, Plan),
) -> Result(a, Plan) {
  case condition {
    True -> Error(refused(step.LogWarning, why))
    False -> otherwise()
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
    reason: draft.facts.reason,
    source: draft.facts.source,
    unit_id: draft.facts.unit_id,
    days_from_now: draft.facts.days_from_now,
    ignore_permanently: draft.facts.ignore_permanently,
    text: draft.facts.text,
  ))
}

/// What the answer to the save of a player report leads to: what is logged, and whether the
/// ignore entry the report may have asked for follows (only after a row is saved).
pub type Told {
  Told(effects: List(Effect), saved: Bool)
}

/// What the answer to the save of a report about a player leads to: a saved row is logged at info
/// level and lets the ignore entry follow; a reported character that does not exist is a warning,
/// as a marked guess; any other refusal is an error, as for the
/// other kinds, since the rule checked what the table's checks hold.
pub fn player_saved(answer answer: store.SupportAnswer) -> Told {
  case answer {
    store.ReportRefused(constraint:) if constraint == reported_character_gone ->
      Told(
        effects: [
          Log(
            level: step.LogWarning,
            text: "report refused: the reported character does not exist",
          ),
        ],
        saved: False,
      )
    store.ReportSaved(..) | store.ReportRefused(..) ->
      Told(effects: saved(answer:), saved: case answer {
        store.ReportSaved(..) -> True
        store.ReportRefused(..) -> False
      })
  }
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
