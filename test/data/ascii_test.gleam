//// The ASCII character tests (`genesis_prime/data/ascii`). Expected values are the ASCII
//// table: the digits are U+0030 to U+0039, the capitals U+0041 to U+005A and the small letters
//// U+0061 to U+007A. A grapheme is one character, so an empty text or a longer one is no digit,
//// and a letter or digit of another script is not one either.

import genesis_prime/data/ascii
import genesis_prime/data/table/spell4
import genesis_prime/shared/quest/tool_link
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import qcheck
import support/client_tables
import tools/owned_test
import unitest

/// The graphemes from the code points `first` to `last`.
fn graphemes_from(first first: Int, to last: Int) -> List(String) {
  int.range(from: first, to: last + 1, with: [], run: list.prepend)
  |> list.reverse
  |> list.filter_map(string.utf_codepoint)
  |> list.map(fn(point) { string.from_utf_codepoints([point]) })
}

fn digits() -> List(String) {
  graphemes_from(first: 0x30, to: 0x39)
}

fn answers(
  rows: List(#(String, Bool)),
  answer answer: fn(String) -> Bool,
  name name: String,
) -> Nil {
  list.each(rows, fn(row) {
    assert answer(row.0) == row.1
      as {
        name
        <> " of "
        <> string.inspect(row.0)
        <> " should be "
        <> string.inspect(row.1)
      }
  })
}

fn all(graphemes: List(String), answer: Bool) -> List(#(String, Bool)) {
  list.map(graphemes, fn(grapheme) { #(grapheme, answer) })
}

pub fn a_digit_is_one_of_zero_to_nine_and_nothing_else_test() -> Nil {
  use <- owned_test.run(5000)
  let refused = ["a", "/", ":", "", "12", "٣", "３", " ", "-", "Z"]
  answers(
    list.append(all(digits(), True), all(refused, False)),
    answer: ascii.is_digit,
    name: "is_digit",
  )
}

pub fn a_letter_or_alphanumeric_is_an_ascii_letter_and_no_other_test() -> Nil {
  use <- owned_test.run(5000)
  let letters = ["a", "z", "A", "Z", "m", "M"]
  let neighbours = ["@", "`", "[", "{"]
  let others = ["é", "ß", "_", "-", "", "ab", "Ω", "٣", " "]
  answers(
    list.append(all(letters, True), all(list.append(neighbours, others), False)),
    answer: ascii.is_letter,
    name: "is_letter",
  )
  answers(
    list.flatten([
      all(letters, True),
      all(digits(), True),
      all(list.append(neighbours, others), False),
      all(["/", ":"], False),
    ]),
    answer: ascii.is_alphanumeric,
    name: "is_alphanumeric",
  )
}

pub fn a_hex_digit_is_a_digit_or_a_to_f_in_either_case_test() -> Nil {
  use <- owned_test.run(5000)
  let small = ["a", "b", "c", "d", "e", "f"]
  let capital = ["A", "B", "C", "D", "E", "F"]
  let refused = ["g", "G", "/", "", ":", "`", "@", "ab", "٣", "é"]
  assert list.length(list.flatten([digits(), small, capital])) == 22
  answers(
    list.flatten([
      all(digits(), True),
      all(small, True),
      all(capital, True),
      all(refused, False),
    ]),
    answer: ascii.is_hex_digit,
    name: "is_hex_digit",
  )
  answers(
    list.flatten([
      all(digits(), True),
      all(small, True),
      all(capital, False),
      all(refused, False),
    ]),
    answer: ascii.is_lowercase_hex_digit,
    name: "is_lowercase_hex_digit",
  )
}

fn in_range(point: Int, first: Int, last: Int) -> Bool {
  first <= point && point <= last
}

pub fn over_any_ascii_code_point_the_tests_equal_the_ascii_ranges_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(qcheck.bounded_int(0, 127), fn(point) {
    let assert Ok(codepoint) = string.utf_codepoint(point)
    let grapheme = string.from_utf_codepoints([codepoint])
    let digit = in_range(point, 0x30, 0x39)
    let letter = in_range(point, 0x41, 0x5A) || in_range(point, 0x61, 0x7A)
    assert ascii.is_digit(grapheme) == digit
      as { "is_digit of code point " <> int.to_string(point) }
    assert ascii.is_letter(grapheme) == letter
      as { "is_letter of code point " <> int.to_string(point) }
    assert ascii.is_alphanumeric(grapheme) == { digit || letter }
      as { "is_alphanumeric of code point " <> int.to_string(point) }
    let small_hex = in_range(point, 0x61, 0x66)
    let capital_hex = in_range(point, 0x41, 0x46)
    assert ascii.is_hex_digit(grapheme) == { digit || capital_hex || small_hex }
      as { "is_hex_digit of code point " <> int.to_string(point) }
    assert ascii.is_lowercase_hex_digit(grapheme) == { digit || small_hex }
      as { "is_lowercase_hex_digit of code point " <> int.to_string(point) }
    assert ascii.is_uppercase_hex_digit(grapheme) == { digit || capital_hex }
      as { "is_uppercase_hex_digit of code point " <> int.to_string(point) }
    assert ascii.is_capital_letter(grapheme) == in_range(point, 0x41, 0x5A)
      as { "is_capital_letter of code point " <> int.to_string(point) }
    assert ascii.is_identifier_character(grapheme)
      == { digit || letter || point == 0x5F }
      as { "is_identifier_character of code point " <> int.to_string(point) }
  })
}

pub fn a_capital_letter_or_uppercase_hex_digit_is_in_the_capital_ranges_test() -> Nil {
  use <- owned_test.run(5000)
  let capitals = graphemes_from(first: 0x41, to: 0x5A)
  let small = graphemes_from(first: 0x61, to: 0x7A)
  let refused = ["@", "[", "é", "É", "", "AB", "_", "٣", "Ａ"]
  answers(
    list.flatten([all(capitals, True), all(small, False), all(refused, False)]),
    answer: ascii.is_capital_letter,
    name: "is_capital_letter",
  )
  let capital_hex = ["A", "B", "C", "D", "E", "F"]
  answers(
    list.flatten([
      all(digits(), True),
      all(capital_hex, True),
      all(["a", "f", "G", "Z", "/", ":", "@", "", "AB", "٣"], False),
    ]),
    answer: ascii.is_uppercase_hex_digit,
    name: "is_uppercase_hex_digit",
  )
}

pub fn an_identifier_character_is_an_ascii_letter_digit_or_underscore_test() -> Nil {
  use <- owned_test.run(5000)
  let accepted = list.flatten([digits(), ["a", "Z", "m", "_"]])
  let refused = ["-", "/", ":", "@", "`", "{", " ", "", "é", "٣", "__", "a_"]
  answers(
    list.append(all(accepted, True), all(refused, False)),
    answer: ascii.is_identifier_character,
    name: "is_identifier_character",
  )
}

/// The quest tokens of a text as `tool_link` read them before the digit and letter tests
/// became ASCII: the old tokenizer, kept here only to be compared with the new one. A digit is
/// one of `0` to `9`; a letter or digit of any script beside the Q touches it.
fn old_quest_tokens(text: String) -> List(Int) {
  old_scan(rest: string.to_graphemes(text), after_word: False, found: [])
}

fn old_scan(
  rest rest: List(String),
  after_word after_word: Bool,
  found found: List(Int),
) -> List(Int) {
  case rest {
    [] -> list.reverse(found)
    ["Q", ..after] if !after_word -> {
      let #(digits, tail) = list.split_while(after, old_is_digit)
      let touched = case tail {
        [next, ..] -> old_is_alphanumeric(next)
        [] -> False
      }
      case digits, touched, int.parse(string.concat(digits)) {
        [_, ..], False, Ok(quest_id) ->
          old_scan(rest: tail, after_word: False, found: [quest_id, ..found])
        _, _, _ -> old_scan(rest: after, after_word: True, found:)
      }
    }
    [grapheme, ..after] ->
      old_scan(rest: after, after_word: old_is_alphanumeric(grapheme), found:)
  }
}

fn old_is_digit(grapheme: String) -> Bool {
  result.is_ok(int.parse(grapheme))
}

fn old_is_alphanumeric(grapheme: String) -> Bool {
  old_is_digit(grapheme)
  || string.lowercase(grapheme) != string.uppercase(grapheme)
}

/// How many of the texts name a quest, and which texts the old and the new reading give a
/// different answer for.
fn compared(texts: List(String)) -> #(Int, List(String)) {
  let read = list.count(texts, fn(text) { tool_link.quest_tokens(text) != [] })
  let differing =
    list.filter(texts, fn(text) {
      old_quest_tokens(text) != tool_link.quest_tokens(text)
    })
  #(read, differing)
}

pub fn a_letter_of_another_script_beside_a_q_shows_in_the_comparison_test() -> Nil {
  use <- owned_test.run(5000)
  let planted = ["ÀQ5041", "Q5041À", "Q5041", "Q 5041 and Q6", "no quest here"]
  assert compared(planted) == #(4, ["ÀQ5041", "Q5041À"])
    as "a Q touched by a letter of another script is the one input where the old and the new reading differ"
}

pub fn over_the_clients_text_the_ascii_tests_answer_as_the_old_unicode_and_digit_tests_did_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let descriptions =
    list.map(spell4.all(client_tables.shared()), fn(row) { row.description })
  let #(read, differing) = compared(descriptions)
  assert read > 0
    as "no Spell4 description names a quest, so the proof reads nothing"
  assert differing == []
    as { "the readings differ on " <> string.inspect(differing) }
}
