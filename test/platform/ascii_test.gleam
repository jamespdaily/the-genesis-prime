//// The ASCII character tests (`genesis_prime/platform/ascii`). Expected values are the ASCII
//// table: the digits are U+0030 to U+0039, the capitals U+0041 to U+005A and the small letters
//// U+0061 to U+007A. A grapheme is one character, so an empty text or a longer one is no digit,
//// and a letter or digit of another script is not one either.

import genesis_prime/platform/ascii
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import qcheck
import simplifile
import support/fixture_tables
import tools/owned_test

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
    assert ascii.is_hex_digit(grapheme)
      == { digit || in_range(point, 0x41, 0x46) || in_range(point, 0x61, 0x66) }
      as { "is_hex_digit of code point " <> int.to_string(point) }
  })
}

/// Every grapheme the client's tables hold in the committed rows, once each.
fn fixture_graphemes() -> List(String) {
  let assert Ok(files) = simplifile.read_directory(fixture_tables.folder)
    as "the fixture folder could not be listed"
  list.flat_map(files, fn(file) {
    let assert Ok(text) = simplifile.read(fixture_tables.folder <> "/" <> file)
      as { "could not read " <> file }
    string.to_graphemes(text)
  })
  |> set.from_list
  |> set.to_list
}

pub fn over_the_clients_text_the_ascii_tests_answer_as_the_old_unicode_and_digit_tests_did_test() -> Nil {
  use <- owned_test.run(10_000)
  let graphemes = fixture_graphemes()
  assert list.any(graphemes, ascii.is_digit)
    as "the fixture holds a digit, so the proof reads something"
  assert list.any(graphemes, ascii.is_letter)
    as "the fixture holds a letter, so the proof reads something"
  list.each(graphemes, fn(grapheme) {
    let old_digit = result.is_ok(int.parse(grapheme))
    let old_word =
      old_digit || string.lowercase(grapheme) != string.uppercase(grapheme)
    assert ascii.is_digit(grapheme) == old_digit
      as { "is_digit differs on " <> string.inspect(grapheme) }
    assert ascii.is_alphanumeric(grapheme) == old_word
      as { "is_alphanumeric differs on " <> string.inspect(grapheme) }
  })
}
