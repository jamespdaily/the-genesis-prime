//// The ASCII-helper rule: the digit, letter, alphanumeric and hex tests of a grapheme live in
//// `genesis_prime/data/ascii` and nowhere else. Two things are a breach in any other file:
////
//// - a character set spelled out for a test: a string literal that holds the ten digits in
////   order and repeats no character (so a 64-digit hash, which repeats, is data and no set),
////   or the ten strings `"0"` to `"9"` in order, one separator apart, as a `case` pattern or a
////   list;
//// - a function named for such a test (`is_digit`, `is_a_digit`, `is_digits`, `is_letter`,
////   `is_word`, `is_alphanumeric`, `is_hex_digit`) other than an `is_word` of one statement
////   that calls `ascii`, which is how a caller adds its own extra characters.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/string
import glexer
import glexer/token

/// The one file that holds the tests.
pub const home = "src/genesis_prime/data/ascii.gleam"

const function_names = [
  "is_digit", "is_a_digit", "is_digits", "is_letter", "is_word",
  "is_alphanumeric", "is_hex_digit",
]

/// Each spelled-out set of digits in the file, one breach on the line where it starts, in order.
pub fn digit_sets(file file: SourceFile) -> List(Breach) {
  case file.path == home {
    True -> []
    False ->
      glexer.new(file.text)
      |> glexer.discard_whitespace
      |> glexer.lex
      |> set_offsets(found: [])
      |> breaches_at(file:, rule: "spells out the digits")
  }
}

/// Each function of the file named for a character test, one breach on the line of its
/// declaration, in order.
pub fn definitions(file file: SourceFile) -> List(Breach) {
  case file.path == home {
    True -> []
    False ->
      syntax.parse(file).functions
      |> list.filter(fn(definition) {
        let function = definition.definition
        list.contains(function_names, function.name)
        && !{ function.name == "is_word" && calls_ascii(function:, file:) }
      })
      |> list.map(fn(definition) { definition.definition.location.start })
      |> breaches_at(file:, rule: "defines a character test of its own")
  }
}

/// Each string search in a spelled-out alphabet in the file, one breach on the line of the
/// literal, in order.
pub fn alphabet_searches(file _file: SourceFile) -> List(Breach) {
  panic as "alphabet_searches is not written yet"
}

fn breaches_at(
  offsets: List(Int),
  file file: SourceFile,
  rule rule: String,
) -> List(Breach) {
  syntax.lines_of(
    text: file.text,
    byte_offsets: list.sort(offsets, int.compare),
  )
  |> list.map(fn(line) { Breach(path: file.path, line:, rule:) })
}

/// Whether the body is one expression and it calls the `ascii` module.
fn calls_ascii(
  function function: glance.Function,
  file file: SourceFile,
) -> Bool {
  case function.body {
    [glance.Expression(expression)] -> {
      let span = syntax.span_of(expression)
      let bytes = <<file.text:utf8>>
      case bit_array.slice(bytes, span.start, span.end - span.start) {
        Ok(slice) ->
          case bit_array.to_string(slice) {
            Ok(text) -> string.contains(text, "ascii.")
            Error(Nil) -> False
          }
        Error(Nil) -> False
      }
    }
    _ -> False
  }
}

fn set_offsets(
  tokens: List(#(token.Token, glexer.Position)),
  found found: List(Int),
) -> List(Int) {
  case tokens {
    [] -> list.reverse(found)
    [#(token.String(value), position), ..rest] ->
      case is_a_set(value) || starts_the_ten(tokens) {
        True -> set_offsets(rest, [position.byte_offset, ..found])
        False -> set_offsets(rest, found)
      }
    [_, ..rest] -> set_offsets(rest, found)
  }
}

/// Whether the text holds the ten digits in order and no character twice.
fn is_a_set(text: String) -> Bool {
  let digits =
    int.range(from: 0, to: 10, with: "", run: fn(text, digit) {
      text <> int.to_string(digit)
    })
  let graphemes = string.to_graphemes(text)
  string.contains(text, digits)
  && list.length(list.unique(graphemes)) == list.length(graphemes)
}

/// Whether the tokens start with the strings `"0"` to `"9"`, each one `|` or one `,` after
/// the last.
fn starts_the_ten(tokens: List(#(token.Token, glexer.Position))) -> Bool {
  case tokens {
    [#(token.String("0"), _), #(separator, _), ..rest]
      if separator == token.VBar || separator == token.Comma
    -> follows(rest, separator:, digit: 1)
    _ -> False
  }
}

fn follows(
  tokens: List(#(token.Token, glexer.Position)),
  separator separator: token.Token,
  digit digit: Int,
) -> Bool {
  case tokens {
    [#(token.String(value), _), ..rest] ->
      case value == int.to_string(digit), digit, rest {
        False, _, _ -> False
        True, 9, _ -> True
        True, _, [#(next, _), ..after] if next == separator ->
          follows(after, separator:, digit: digit + 1)
        True, _, _ -> False
      }
    _ -> False
  }
}
