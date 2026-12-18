//// The character rule's checks of a player report (0x06C5): a report the client's own windows can
//// send is saved, and one they cannot is refused, no ask and no end of the connection, a warning
//// in the log. Expected values come from these places.
//// - `opcode.0x6c5`: the body holds the reported character's identity (a realm and a character
////   id), a reason (3 bits, 0 to 3), a source (4 bits, 0 to 11), a text, a context (the reported
////   unit's id, 0 for none), the days from now of the report's time and the ignore bit; the
////   client checks none of it when it sends (`0x14073e640`).
//// - `0x14073edb0` (GetAvailableReasons, with the fact records `opcode.0x6c5` names): the reasons
////   the client's window offers for a source. Sources 0, 4 and 7 offer the four reasons (Spam 0,
////   Bot 1, Cheat 2, AFK 3), sources 1, 2, 3, 5, 6 and 8 offer Spam alone, sources 9, 10 and 11
////   offer none, so a report of a reason the source does not offer is one the window cannot send.
//// - The server's choices, marked as such in `genesis_prime/character/support/report`: a report
////   of the reporter's own character is refused (the client's menu hides it, but a typed name or
////   an add-on can name it, `0x140661db0`), a report of a character of another realm or of an id
////   no character can hold is refused as an unknown character, a text over 500 UTF-16 units or
////   holding a 0 unit is refused, and a context of 0 is saved as absent.

import character/world_entry_support
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, Ask, Log}
import genesis_prime/character/message as character_message
import genesis_prime/character/support/report
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_report.{type PlayerReport, PlayerReport}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/friendship_support
import tools/owned_test

/// The id of a character other than the reporter, in the tests' realm.
const other_character = 4242

/// The most a character id of the client's 64 bits can hold that the store keeps (a signed
/// 64-bit number).
const largest_stored_id = 9_223_372_036_854_775_807

/// The source the stock window sends for a report of a chat line (Chat, 5), and Default, 0.
const default_source = 0

/// A report of the character `character_id` of the realm `realm_id`: the other fields as the stock
/// window sends a report of a player by name.
fn report_of(
  realm_id realm_id: Int,
  character_id character_id: Int,
  reason reason: Int,
  source source: Int,
) -> PlayerReport {
  PlayerReport(
    realm_id:,
    character_id:,
    reason:,
    source:,
    text: "",
    context_id: 0,
    days_from_now: 0,
    ignore_permanently: 0,
  )
}

/// The rule's step on the client's report, and the character's id.
fn taken(message message: PlayerReport) -> #(store.CharacterId, List(Out)) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(_held, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.ReportAsked(
        asked: report.ReportsPlayer(message:),
        own_realm: friendship_support.realm(),
      ),
    )
  #(player.character.character_id, outs)
}

/// Whether the outs are one warning and no ask: the refusal.
fn refused(outs outs: List(Out)) -> Bool {
  case outs {
    [Log(level: step.LogWarning, ..)] -> True
    _ -> False
  }
}

/// Whether the outs are one ask to save a player report, whatever its fields.
fn saved(outs outs: List(Out)) -> Bool {
  case outs {
    [Ask(request: store.Support(store.SavePlayerReport(..)), ..)] -> True
    _ -> False
  }
}

/// Whether the outs are the ask to save the request, that no friendship follows.
fn saves(outs outs: List(Out), request request: store.SupportRequest) -> Bool {
  outs
  == [
    Ask(
      request: store.Support(request:),
      kind: character_ask.SavingPlayerReport(
        ignore: None,
        own_realm: friendship_support.realm(),
      ),
    ),
  ]
}

pub fn player_report_unknown_character_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // A character of the reporter's realm is saved as sent, with the context as the unit it names
  // and a context of 0 as none.
  let #(who, outs) =
    taken(
      message: PlayerReport(
        ..report_of(
          realm_id: friendship_support.realm(),
          character_id: other_character,
          reason: 1,
          source: 4,
        ),
        text: "",
        context_id: 77,
        days_from_now: float32.to_bits(-0.5),
      ),
    )
  assert saves(
    outs:,
    request: store.SavePlayerReport(
      character_id: who,
      reported_character_id: store.character_id(number: other_character),
      reason: 1,
      source: 4,
      unit_id: Some(77),
      days_from_now: -0.5,
      ignore_permanently: False,
      text: "",
    ),
  )
    as "a report of a character of this realm is saved, its context as the unit"
  let #(who, outs) =
    taken(message: report_of(
      realm_id: friendship_support.realm(),
      character_id: other_character,
      reason: 0,
      source: default_source,
    ))
  assert saves(
    outs:,
    request: store.SavePlayerReport(
      character_id: who,
      reported_character_id: store.character_id(number: other_character),
      reason: 0,
      source: default_source,
      unit_id: None,
      days_from_now: 0.0,
      ignore_permanently: False,
      text: "",
    ),
  )
    as "a context of 0 is saved as none"
  // A character no realm of this server holds: another realm, and an id above the 63 bits the
  // store keeps. (A character of this realm that does not exist is refused by the store's key,
  // and the store test holds that row.)
  list.each(
    [
      #("another realm", friendship_support.realm() + 1, other_character),
      #("an id above 2^63-1", friendship_support.realm(), largest_stored_id + 1),
    ],
    fn(row) {
      let #(what, realm_id, character_id) = row
      let #(_, outs) =
        taken(message: report_of(realm_id:, character_id:, reason: 0, source: 0))
      assert refused(outs:)
        as { what <> " is refused with a warning, nothing asked" }
    },
  )
  // The context is saved as a signed number too.
  let #(_, outs) =
    taken(
      message: PlayerReport(
        ..report_of(
          realm_id: friendship_support.realm(),
          character_id: other_character,
          reason: 0,
          source: 0,
        ),
        context_id: largest_stored_id + 1,
      ),
    )
  assert refused(outs:) as "a context above 2^63-1 is refused with a warning"
}

pub fn player_report_of_self_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, _rules) = driver.a_medic_at(level: 3)
  let own = store.character_id_number(id: player.character.character_id)
  let #(_, outs) =
    taken(message: report_of(
      realm_id: friendship_support.realm(),
      character_id: own,
      reason: 0,
      source: 4,
    ))
  assert refused(outs:)
    as "a report of the reporter's own character is refused with a warning, nothing asked"
  // The character next to it is saved, so the refusal is the id and not the shape.
  let #(_, outs) =
    taken(message: report_of(
      realm_id: friendship_support.realm(),
      character_id: own + 1,
      reason: 0,
      source: 4,
    ))
  assert saved(outs:) as "a report of another character is saved"
}

pub fn player_report_reason_outside_0_to_3_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The reason is 3 bits: 0 to 3 are the client's four reasons, 4 to 7 name none. Source 0 offers
  // every reason, so the reason alone decides.
  list.each(numbers(0, 7), fn(reason) {
    let #(_, outs) =
      taken(message: report_of(
        realm_id: friendship_support.realm(),
        character_id: other_character,
        reason:,
        source: 0,
      ))
    let as_expected = case reason <= 3 {
      True -> saved(outs:)
      False -> refused(outs:)
    }
    assert as_expected
      as {
        "reason "
        <> int.to_string(reason)
        <> " is saved when it is 0 to 3 and refused with a warning when not"
      }
  })
}

pub fn player_report_source_outside_0_to_11_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The source is 4 bits: 0 to 11 are the client's sources, 12 to 15 name none. Spam, reason 0,
  // is offered by every source that offers anything; sources 9 to 11 offer none (the reasons
  // test holds that), so the sources checked here are the ones that offer Spam.
  list.each(numbers(0, 15), fn(source) {
    let #(_, outs) =
      taken(message: report_of(
        realm_id: friendship_support.realm(),
        character_id: other_character,
        reason: 0,
        source:,
      ))
    let offers_spam = list.contains([9, 10, 11], source) == False
    let as_expected = case source <= 11 && offers_spam {
      True -> saved(outs:)
      False -> refused(outs:)
    }
    assert as_expected
      as {
        "source "
        <> int.to_string(source)
        <> " is refused with a warning when it is above 11 or offers no reason, saved when not"
      }
  })
}

pub fn player_report_reason_not_offered_for_the_source_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x14073edb0`: sources 0, 4 and 7 offer all four reasons, sources 1, 2, 3, 5, 6 and 8 offer
  // Spam (0) alone, sources 9, 10 and 11 offer none.
  list.each(numbers(0, 11), fn(source) {
    list.each(numbers(0, 3), fn(reason) {
      let #(_, outs) =
        taken(message: report_of(
          realm_id: friendship_support.realm(),
          character_id: other_character,
          reason:,
          source:,
        ))
      let offered = case source {
        0 | 4 | 7 -> True
        1 | 2 | 3 | 5 | 6 | 8 -> reason == 0
        _ -> False
      }
      let as_expected = case offered {
        True -> saved(outs:)
        False -> refused(outs:)
      }
      assert as_expected
        as {
          "source "
          <> int.to_string(source)
          <> ", reason "
          <> int.to_string(reason)
          <> " is saved when the source offers the reason and refused with a warning when not"
        }
    })
  })
}

pub fn player_report_text_over_500_units_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(10_000)
  let two_units = string.from_utf_codepoints([of_codepoint(0x1F600)])
  list.each(
    [
      #("an empty text (a report of a unit)", "", True),
      #("500 letters", string.repeat("a", 500), True),
      #("501 letters", string.repeat("a", 501), False),
      #("250 characters of two units", string.repeat(two_units, 250), True),
      #("251 characters of two units", string.repeat(two_units, 251), False),
      #("a text holding the unit 0", "a" <> "\u{0}" <> "b", False),
    ],
    fn(row) {
      let #(what, text, fits) = row
      let #(_, outs) =
        taken(
          message: PlayerReport(
            ..report_of(
              realm_id: friendship_support.realm(),
              character_id: other_character,
              reason: 0,
              source: 5,
            ),
            text:,
          ),
        )
      let as_expected = case fits {
        True -> saved(outs:)
        False -> refused(outs:)
      }
      assert as_expected
        as {
          what <> " is saved when it fits and refused with a warning when not"
        }
    },
  )
}

fn of_codepoint(number: Int) -> UtfCodepoint {
  let assert Ok(codepoint) = string.utf_codepoint(number)
    as "the number is a codepoint"
  codepoint
}

/// The whole numbers from `from` to `to`, both included.
fn numbers(from from: Int, to to: Int) -> List(Int) {
  int.range(from:, to: to + 1, with: [], run: list.prepend)
  |> list.reverse
}

pub fn player_report_days_not_a_finite_number_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The days are the 32 bits of a float the client's DaysFromNow gives, never infinite or not a
  // number; a float the runtime cannot hold is refused, and any finite one is saved as sent.
  list.each(
    [
      #("infinity", 0x7F800000, False),
      #("negative infinity", 0xFF800000, False),
      #("not a number", 0x7FC00000, False),
      #("minus one day", 0xBF800000, True),
      #(
        "plus one day, which the client's own report never holds",
        0x3F800000,
        True,
      ),
    ],
    fn(row) {
      let #(what, days_from_now, fits) = row
      let #(_, outs) =
        taken(
          message: PlayerReport(
            ..report_of(
              realm_id: friendship_support.realm(),
              character_id: other_character,
              reason: 0,
              source: 0,
            ),
            days_from_now:,
          ),
        )
      let as_expected = case fits {
        True -> saved(outs:)
        False -> refused(outs:)
      }
      assert as_expected
        as {
          what <> " is saved when finite and refused with a warning when not"
        }
    },
  )
}
