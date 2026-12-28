//// The character rule's checks of a player report (0x06C5): a report the client's own windows can
//// send is saved, and one they cannot is refused, no ask and no end of the connection, a warning
//// in the log. Expected values come from these places.
//// - `opcode.0x6c5`: the body holds the reported character's identity (a realm and a character
////   id), a reason (3 bits, 0 to 3), a source (4 bits, 0 to 11), a text, a context (the reported
////   unit's id, 0 for none), the days from now of the report's time and the ignore bit; the
////   client checks none of it when it sends (`0x14073e640`).
//// - `0x1407058b0` (GameLib.PrepareInfractionReport, the string form the stock report window's
////   name box calls): a report from the typed name has the identity zero (realm 0, id 0), the
////   source 0, the context 0 and the name as the text. `0x14070f5d0`
////   (FriendshipLib.PrepareInfractionReportInvite): a report of a friend invite has the identity
////   zero, the source 2, and as its context the invite's id, which the client's record keeps at
////   +0x10 from the 0x03BA entry's first field (`0x1405db4d0`, `opcode.0x3ba`). A zero identity
////   names no character: the server resolves the character from the typed name or the held
////   invite.
//// - `0x14073edb0` (GetAvailableReasons, with the fact records `opcode.0x6c5` names): the reasons
////   the client's window offers for a source, which only fills the reason picker. Sources 0, 4
////   and 7 offer the four reasons (Spam 0, Bot 1, Cheat 2, AFK 3); every other source offers
////   none or Spam alone, and `ReportPlayer.lua` lines 181 to 220 hide the picker for them and
////   send the report with the reason it was built with, Spam 0 (`0x14070f5d0`,
////   `0x140731740`). So a reason above 0 from any source but 0, 4 and 7 is one the window cannot
////   send, and reason 0 from any source is one it does.
//// - The server's choices, marked as such in `genesis_prime/character/support/report`: a report
////   of the reporter's own character is refused (the client's menu hides it, but a typed name or
////   an add-on can name it, `0x140661db0`), a report of a character of another realm or of an id
////   no character can hold is refused as an unknown character, a text over 500 UTF-16 units or
////   holding a 0 unit is refused, and a context of 0 is saved as absent. The text's bound is the
////   chat line's (501 UTF-16 units, `chat.longest_line`), since a chat report's text is a chat
////   line.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{type Out, Ask, Log}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/character/message as character_message
import genesis_prime/character/support/report
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/data/message/player_report.{type PlayerReport, PlayerReport}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/friend_invite_support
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
/// window sends a report of a unit (a context of 0 and no text).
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
  // is what every source's report can carry.
  list.each(numbers(0, 15), fn(source) {
    let #(_, outs) =
      taken(message: report_of(
        realm_id: friendship_support.realm(),
        character_id: other_character,
        reason: 0,
        source:,
      ))
    let as_expected = case source <= 11 {
      True -> saved(outs:)
      False -> refused(outs:)
    }
    assert as_expected
      as {
        "source "
        <> int.to_string(source)
        <> " is refused with a warning when it is above 11, saved when not"
      }
  })
}

pub fn player_report_reason_not_offered_for_the_source_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x14073edb0` and `ReportPlayer.lua` lines 181 to 220: sources 0, 4 and 7 let the player
  // pick any of the four reasons; a report from every other source goes out with the reason it
  // was built with, Spam (0), and the picker is hidden.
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
        _ -> reason == 0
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

pub fn player_report_text_over_501_units_refused_as_a_server_choice_test() -> Nil {
  use <- owned_test.run(10_000)
  let two_units = string.from_utf_codepoints([of_codepoint(0x1F600)])
  list.each(
    [
      #("an empty text (a report of a unit)", "", True),
      #("500 letters", string.repeat("a", 500), True),
      #("501 letters, the longest chat line", string.repeat("a", 501), True),
      #("502 letters", string.repeat("a", 502), False),
      #(
        "250 characters of two units and a letter, 501 units",
        string.repeat(two_units, 250) <> "a",
        True,
      ),
      #(
        "251 characters of two units, 502 units",
        string.repeat(two_units, 251),
        False,
      ),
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

/// A report as the stock window sends it with no identity: the identity zero (realm 0, id 0).
fn nameless(
  source source: Int,
  text text: String,
  context_id context_id: Int,
  ignore ignore: Int,
) -> PlayerReport {
  PlayerReport(
    realm_id: 0,
    character_id: 0,
    reason: 0,
    source:,
    text:,
    context_id:,
    days_from_now: 0,
    ignore_permanently: ignore,
  )
}

/// The ask the rule makes for the find of the name `name`: the store's read of the folded name,
/// whichever kind holds it.
fn finds(outs outs: List(Out), name name: String) -> Bool {
  case outs {
    [
      Ask(
        request: store.Friendships(store.FindCharacterByName(folded_name:)),
        ..,
      ),
    ] -> folded_name == character_name.fold(name:)
    _ -> False
  }
}

/// The ignore entry a report with the ignore bit asks the friendship rule to add for the
/// character `other`, as the client's own add of an ignore by identity.
fn ignores(other other: Int) -> option.Option(friendship.Asked) {
  Some(
    friendship.AddsByIdentity(message: FriendshipAddByIdentity(
      realm_id: friendship_support.realm(),
      character_id: other,
      friendship_type: 1,
      note: "",
    )),
  )
}

/// The rule's step on the store's answer to its find of a name.
fn found_answer(
  state state: character.State,
  rules rules: character_settings.Rules,
  answer answer: store.FriendshipsAnswer,
) -> List(Out) {
  friendship_support.answered(state:, rules:, answer:).1
}

/// The character after the client's report `message`, and what the rule did with it.
fn stepped(
  message message: PlayerReport,
  invites invites: friend_invite.Invites,
) -> #(character.State, character_settings.Rules, List(Out)) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state = friend_invite_support.holding(state: player.character, invites:)
  let #(state, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.ReportAsked(
        asked: report.ReportsPlayer(message:),
        own_realm: friendship_support.realm(),
      ),
    )
  #(state, rules, outs)
}

pub fn player_report_by_typed_name_finds_the_character_and_saves_test() -> Nil {
  use <- owned_test.run(10_000)
  // The stock window's name box sends the identity zero, source 0 and the typed name as the text
  // (`0x1407058b0`): the character is the one the name finds, and the ignore bit follows it.
  let #(state, rules, outs) =
    stepped(
      message: nameless(source: 0, text: "Ef Gh", context_id: 0, ignore: 1),
      invites: friend_invite.none(),
    )
  assert finds(outs:, name: "Ef Gh")
    as "a typed name is found in the store, and nothing is saved before it is"
  let outs =
    found_answer(
      state:,
      rules:,
      answer: friendship_support.found(number: other_character, name: "Ef Gh"),
    )
  assert outs
    == [
      Ask(
        request: store.Support(request: store.SavePlayerReport(
          character_id: state.character_id,
          reported_character_id: store.character_id(number: other_character),
          reason: 0,
          source: 0,
          unit_id: None,
          days_from_now: 0.0,
          ignore_permanently: True,
          text: "Ef Gh",
        )),
        kind: character_ask.SavingPlayerReport(
          ignore: ignores(other: other_character),
          own_realm: friendship_support.realm(),
        ),
      ),
    ]
    as "the character found is saved with the typed name as the text, and the ignore bit adds the entry for that character"
}

pub fn player_report_by_typed_name_of_no_character_or_self_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, outs) =
    stepped(
      message: nameless(source: 0, text: "No One", context_id: 0, ignore: 1),
      invites: friend_invite.none(),
    )
  assert finds(outs:, name: "No One") as "the typed name is found in the store"
  assert refused(outs: found_answer(
    state:,
    rules:,
    answer: store.CharacterNotFound,
  ))
    as "a typed name no character has is refused with a warning, nothing saved"
  let #(state, rules, outs) =
    stepped(
      message: nameless(source: 0, text: "Ab Cd", context_id: 0, ignore: 0),
      invites: friend_invite.none(),
    )
  assert finds(outs:, name: "Ab Cd") as "the typed name is found in the store"
  assert refused(outs: found_answer(
    state:,
    rules:,
    answer: friendship_support.found(
      number: friendship_support.own_number(state:),
      name: "Ab Cd",
    ),
  ))
    as "the reporter's own name is refused as the own character is, with a warning"
  Nil
}

pub fn player_report_of_a_friend_invite_names_the_character_from_the_held_invite_test() -> Nil {
  use <- owned_test.run(10_000)
  // The invite report has the identity zero, source 2 and the invite's id as its context
  // (`0x14070f5d0`): the character is the one that sent the invite the server holds under that id,
  // and the invite's id is no unit, so it is not saved as one.
  let invites =
    friend_invite_support.invites(
      held: [
        friend_invite_support.held_invite(
          id: 7,
          sender: friend_invite_support.sender(
            number: other_character,
            name: "Ef Gh",
          ),
          watch: 1_000_000_000,
          invitee: 1,
          note: "",
        ),
      ],
      pending: [],
      next_id: 8,
    )
  let #(state, _rules, outs) =
    stepped(
      message: nameless(source: 2, text: "", context_id: 7, ignore: 1),
      invites:,
    )
  assert outs
    == [
      Ask(
        request: store.Support(request: store.SavePlayerReport(
          character_id: state.character_id,
          reported_character_id: store.character_id(number: other_character),
          reason: 0,
          source: 2,
          unit_id: None,
          days_from_now: 0.0,
          ignore_permanently: True,
          text: "",
        )),
        kind: character_ask.SavingPlayerReport(
          ignore: ignores(other: other_character),
          own_realm: friendship_support.realm(),
        ),
      ),
    ]
    as "the invite's sender is saved as the reported character, the invite's id is no unit, and the ignore bit follows the sender"
  // An id the character holds no invite under, and the invite reports of other sources, which the
  // server holds no invite for, are refused with a warning and nothing asked.
  list.each(
    [
      #("an invite id the character does not hold", 2, 8),
      #("a guild invite (source 6), whose id the server sends as 0", 6, 0),
      #("an account friend invite (source 9)", 9, 7),
      #("a chat line with no identity (source 5)", 5, 7),
    ],
    fn(row) {
      let #(what, source, context_id) = row
      let #(_, _, outs) =
        stepped(
          message: nameless(source:, text: "", context_id:, ignore: 0),
          invites:,
        )
      assert refused(outs:)
        as { what <> " is refused with a warning, nothing asked" }
    },
  )
}

pub fn player_report_refused_by_the_store_adds_no_ignore_test() -> Nil {
  use <- owned_test.run(10_000)
  // A report with the ignore bit about a character the store refuses (its key: the character does
  // not exist) saves nothing, so the ignore entry is not asked either.
  let #(state, rules, outs) =
    stepped(
      message: PlayerReport(
        ..report_of(
          realm_id: friendship_support.realm(),
          character_id: other_character,
          reason: 0,
          source: 4,
        ),
        ignore_permanently: 1,
      ),
      invites: friend_invite.none(),
    )
  let assert [
    Ask(kind: character_ask.SavingPlayerReport(ignore: Some(_), ..), ..),
  ] = outs
    as "the report with the ignore bit asks the save, with the ignore held for after it"
  let #(_, after) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForSupport(answer: store.ReportRefused(
            constraint: "support_report_reported_character_exists",
          )),
        ),
      ),
    )
  assert refused(outs: after)
    as "the refusal is one warning: no friendship write or find is asked"
}
