//// The character rule's checks of the texts of a plain mail: each text that fails them is
//// result 92 (`Mail_InvalidText`), with no ask, no money and no end of the connection. Expected
//// values come from these places.
//// - `0x1403e0b60.rule_8`, `0x1403e0b60.rule_9`: the subject is 1 to 49 UTF-16 units with no line
////   break, the body 0 to 499 units with line breaks allowed.
//// - `0x1403e0b60.rule_8_and_9.refused_units`: the units both rules refuse, the two line breaks
////   that rule 9 passes, and the neighbours of each refused range that they pass.
//// - `vector.0x1403e1170.rule8_rule9`: 50 units is over the subject's bound whether they are 50
////   letters or 25 characters of two units each.
//// - `opcode.0x168`: the client's own compose window requires a subject and a body, so a text
////   that fails is a modified client's; the server's choice is result 92 and the connection
////   goes on (a marked guess for an empty body, which rule 9 itself allows).
//// - `GameLib.CodeEnumGenericError.mail_results`: Mail_InvalidText is 92.

import genesis_prime/data/message/mail_send.{type MailSend}
import gleam/int
import gleam/list
import gleam/string
import support/friendship_support
import support/mail_support as support
import tools/owned_test

const invalid_text = 92

const subject = "Hello"

const body = "A line for you."

pub fn mail_rule_empty_subject_or_body_gives_92_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: 500)
  list.each(
    [
      #("an empty subject", "", body),
      #("an empty body", subject, ""),
      #("both empty", "", ""),
    ],
    fn(row) {
      let #(what, subject, body) = row
      let #(held, outs) =
        support.sent(
          state:,
          rules:,
          message: support.plain(subject:, body:, speed: 0),
        )
      assert support.results_of(outs:)
        == [#(support.send_action, 0, invalid_text)]
        as { what <> " is result 92" }
      assert support.asks_nothing(outs:) as { what <> " asks nothing" }
      assert held == state as { what <> " leaves the character as it was" }
    },
  )
}

/// The text of these units.
fn units(units units: List(Int)) -> String {
  friendship_support.text(units:)
}

/// A letter, the unit between two letters, a letter.
fn around(unit unit: Int) -> String {
  units(units: [0x41, unit, 0x42])
}

/// Whether the rule refuses the send of these texts: the result 92 with no ask, or the find.
fn refused(message message: MailSend) -> Bool {
  let #(state, rules) = support.a_player(credits: 500)
  let #(held, outs) = support.sent(state:, rules:, message:)
  case support.results_of(outs:) {
    [] -> {
      // Not refused: the find was asked and nothing else.
      assert outs == [support.find_ask(message:)]
        as "a send the rule does not refuse asks the find"
      False
    }
    results -> {
      assert results == [#(support.send_action, 0, invalid_text)]
        as "a text refused is result 92"
      assert support.asks_nothing(outs:) as "a text refused asks nothing"
      assert held == state as "a text refused leaves the character as it was"
      True
    }
  }
}

fn with_subject(subject subject: String) -> MailSend {
  support.plain(subject:, body:, speed: 0)
}

fn with_body(body body: String) -> MailSend {
  support.plain(subject:, body:, speed: 0)
}

pub fn mail_rule_text_units_follow_rules_8_and_9_test() -> Nil {
  use <- owned_test.run(10_000)
  // The unit counts: 49 units and 499 units pass, one more refuses; units are UTF-16, so 25
  // characters of two units each are 50 units.
  let counted = [
    #("a subject of 49 units", with_subject(string.repeat("a", 49)), False),
    #("a subject of 50 units", with_subject(string.repeat("a", 50)), True),
    #(
      "a subject of 25 characters of two units",
      with_subject(string.repeat("\u{1F600}", 25)),
      True,
    ),
    #("a body of 499 units", with_body(string.repeat("a", 499)), False),
    #("a body of 500 units", with_body(string.repeat("a", 500)), True),
    #(
      "a body of 25 characters of two units",
      with_body(string.repeat("\u{1F600}", 25)),
      False,
    ),
    #(
      "a body of 250 characters of two units",
      with_body(string.repeat("\u{1F600}", 250)),
      True,
    ),
  ]
  list.each(counted, fn(row) {
    let #(what, message, expected) = row
    assert refused(message:) == expected
      as { what <> " is refused: " <> bool(expected) }
  })
  // The line breaks: the subject refuses both, the body passes both.
  list.each([0x0a, 0x0d], fn(unit) {
    let name = "the unit " <> int.to_base16(unit)
    assert refused(message: with_subject(subject: around(unit:)))
      as { "a subject with " <> name <> " is refused" }
    assert !refused(message: with_body(body: around(unit:)))
      as { "a body with " <> name <> " passes" }
  })
  // Each refused unit and the passed neighbour of its range, in both texts.
  let refused_units = [
    0x01, 0x09, 0x1e, 0x7f, 0x90, 0xa0, 0xad, 0x2028, 0x2029, 0xfdd0, 0xfdef,
    0xfeff, 0xfffe, 0xffff,
  ]
  list.each(refused_units, fn(unit) {
    let name = "the unit " <> int.to_base16(unit)
    assert refused(message: with_subject(subject: around(unit:)))
      as { "a subject with " <> name <> " is refused" }
    assert refused(message: with_body(body: around(unit:)))
      as { "a body with " <> name <> " is refused" }
  })
  let passed_units = [
    0x1f,
    0x20,
    0x7e,
    0xa1,
    0xac,
    0xae,
    0x2027,
    0xfdc0,
    0xfdf0,
  ]
  list.each(passed_units, fn(unit) {
    let name = "the unit " <> int.to_base16(unit)
    assert !refused(message: with_subject(subject: around(unit:)))
      as { "a subject with " <> name <> " passes" }
    assert !refused(message: with_body(body: around(unit:)))
      as { "a body with " <> name <> " passes" }
  })
}

fn bool(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}
