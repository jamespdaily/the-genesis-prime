//// The ASCII-helper rule: the digit, letter, alphanumeric and hex tests of a grapheme live in
//// `genesis_prime/data/ascii` and nowhere else. Two things are a breach in any other file:
////
//// - a character set spelled out for a test: a string literal that holds the ten digits in
////   order and repeats no character (so a 64-digit hash, which repeats, is data and no set),
////   or the ten strings `"0"` to `"9"` in order, one separator apart, as a `case` pattern or a
////   list;
//// - a function named for such a test (`is_digit`, `is_a_digit`, `is_digits`, `is_letter`,
////   `is_word`, `is_alphanumeric`, `is_hex_digit`) other than an `is_word` of one statement
////   that calls `ascii` on its own grapheme, which is how a caller adds its own extra
////   characters;
//// - a string literal that spells out an alphabet (an in-order run of six or more ASCII
////   letters, and no character twice) as the haystack of `string.contains` or
////   `list.contains`: a letter test by search. The same literal as the needle, or sliced for a
////   letter by position, or turned into a list to build with, is data and no breach.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import genesis_prime/data/ascii
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
    False -> {
      let module = syntax.parse(file)
      module.functions
      |> list.filter(fn(definition) {
        let function = definition.definition
        list.contains(function_names, function.name)
        && !{
          function.name == "is_word"
          && calls_ascii_on_its_grapheme(module:, definition:)
        }
      })
      |> list.map(fn(definition) { definition.definition.location.start })
      |> breaches_at(file:, rule: "defines a character test of its own")
    }
  }
}

/// Each string search in a spelled-out alphabet in the file, one breach on the line of the
/// literal, in order.
pub fn alphabet_searches(file file: SourceFile) -> List(Breach) {
  case file.path == home {
    True -> []
    False -> {
      let module = syntax.parse(file)
      let contains = spans_of(module, from: "gleam/string", named: "contains")
      let contains_in_list =
        spans_of(module, from: "gleam/list", named: "contains")
      let to_graphemes =
        spans_of(module, from: "gleam/string", named: "to_graphemes")
      syntax.expressions(module)
      |> list.filter_map(fn(expression) {
        case
          haystack(
            expression,
            searches: list.append(contains, contains_in_list),
          )
        {
          Some(haystack) ->
            literal_of(haystack, to_graphemes:) |> option.to_result(Nil)
          None -> Error(Nil)
        }
      })
      |> list.filter(fn(literal) { is_an_alphabet(literal.1) })
      |> list.map(fn(literal) { literal.0 })
      |> breaches_at(file:, rule: "searches a spelled-out alphabet")
    }
  }
}

/// Where each reference to the named function of the module is written.
fn spans_of(
  module: glance.Module,
  from from: String,
  named name: String,
) -> List(glance.Span) {
  syntax.references_to(module:, from: [from], named: [name])
  |> list.map(syntax.location_of)
}

/// The expression searched in, when the expression is a call of one of the `searches`
/// functions: the first argument, or the left of the pipe that feeds the call.
fn haystack(
  expression: glance.Expression,
  searches searches: List(glance.Span),
) -> Option(glance.Expression) {
  case expression {
    glance.Call(function:, arguments:, ..) ->
      case list.contains(searches, syntax.span_of(function)) {
        True ->
          syntax.argument(
            arguments:,
            label: "does",
            position: syntax.FirstArgument,
          )
        False -> None
      }
    glance.BinaryOperator(
      name: glance.Pipe,
      left:,
      right: glance.Call(function:, ..),
      ..,
    ) ->
      case list.contains(searches, syntax.span_of(function)) {
        True -> Some(left)
        False -> None
      }
    _ -> None
  }
}

/// The string literal an expression is made of, with the byte offset it starts at: the literal
/// itself, or the literal turned into a list by `string.to_graphemes`, called or piped.
fn literal_of(
  expression: glance.Expression,
  to_graphemes to_graphemes: List(glance.Span),
) -> Option(#(Int, String)) {
  case expression {
    glance.String(location:, value:) -> Some(#(location.start, value))
    glance.Call(function:, arguments: [glance.UnlabelledField(item)], ..) ->
      case list.contains(to_graphemes, syntax.span_of(function)) {
        True -> literal_of(item, to_graphemes:)
        False -> None
      }
    glance.BinaryOperator(name: glance.Pipe, left:, right:, ..) -> {
      let function = case right {
        glance.Call(function:, ..) -> function
        _ -> right
      }
      case list.contains(to_graphemes, syntax.span_of(function)) {
        True -> literal_of(left, to_graphemes:)
        False -> None
      }
    }
    _ -> None
  }
}

/// Whether the text holds six ASCII letters in a row, each the next code point after the last,
/// and no character twice.
fn is_an_alphabet(text: String) -> Bool {
  let graphemes = string.to_graphemes(text)
  let points =
    list.map(string.to_utf_codepoints(text), string.utf_codepoint_to_int)
  list.length(list.unique(graphemes)) == list.length(graphemes)
  && longest_run(points) >= 6
}

fn longest_run(points: List(Int)) -> Int {
  let #(_, _, longest) =
    list.fold(points, #(-1, 0, 0), fn(state, point) {
      let #(previous, run, longest) = state
      let run = case is_letter_code(point), point == previous + 1 {
        True, True -> run + 1
        True, False -> 1
        False, _ -> 0
      }
      #(point, run, int.max(longest, run))
    })
  longest
}

fn is_letter_code(point: Int) -> Bool {
  case string.utf_codepoint(point) {
    Ok(codepoint) -> ascii.is_letter(string.from_utf_codepoints([codepoint]))
    Error(Nil) -> False
  }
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

/// Whether the body is one expression and it calls a function of the `ascii` module, under
/// whatever name the file imports it, on the function's first parameter: given as an argument
/// or piped in.
fn calls_ascii_on_its_grapheme(
  module module: glance.Module,
  definition definition: glance.Definition(glance.Function),
) -> Bool {
  let function = definition.definition
  case function.body, function.parameters {
    [glance.Expression(_)],
      [glance.FunctionParameter(name: glance.Named(grapheme), ..), ..]
    -> {
      let narrowed = glance.Module(..module, functions: [definition])
      let ascii =
        syntax.references_where(
          module: narrowed,
          from: [syntax.module_name(home)],
          accepts: fn(_) { True },
        )
        |> list.map(syntax.location_of)
      list.any(syntax.expressions(narrowed), fn(expression) {
        calls_on(expression, ascii:, grapheme:)
      })
    }
    _, _ -> False
  }
}

/// Whether the expression calls a function written at one of the `ascii` spans on the variable.
fn calls_on(
  expression: glance.Expression,
  ascii ascii: List(glance.Span),
  grapheme grapheme: String,
) -> Bool {
  let is_ascii = fn(function: glance.Expression) {
    list.contains(ascii, syntax.span_of(function))
  }
  case expression {
    glance.Call(function:, arguments:, ..) ->
      is_ascii(function)
      && list.any(arguments, fn(argument) {
        case argument {
          glance.UnlabelledField(glance.Variable(name:, ..))
          | glance.LabelledField(item: glance.Variable(name:, ..), ..) ->
            name == grapheme
          glance.UnlabelledField(_) | glance.LabelledField(..) -> False
          glance.ShorthandField(label:, ..) -> label == grapheme
        }
      })
    glance.BinaryOperator(
      name: glance.Pipe,
      left: glance.Variable(name:, ..),
      right:,
      ..,
    ) ->
      name == grapheme
      && case right {
        glance.Call(function:, ..) -> is_ascii(function)
        _ -> is_ascii(right)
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
