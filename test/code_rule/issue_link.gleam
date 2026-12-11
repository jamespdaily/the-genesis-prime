//// No comment in the repository's Gleam files names an issue or a pull
//// request. The repository keeps its reasoning in the code, the tests and the
//// checks, so a pointer to an issue or pull request in a `//`, `///` or `////`
//// comment is a pointer to something that is not the code.
////
//// The text is lexed with glexer, the one reader here that cannot take a
//// string for a comment. A comment is read only when it holds the text of one
//// of the `forms` (a quick test that cannot miss one), and then each position
//// is tried against them. A comment names an issue or pull request when it
//// holds a form, after a character that is no letter or digit, and then a
//// number that no letter or digit follows:
////
//// - `#` and two or more digits (one digit is game text such as
////   "Auto-Attack #1", and `#8f978f` is a colour);
//// - `issue`, `issues`, `pull request` or `pull requests` in any case, or
////   `PR` in capitals, then white space, an optional `#` and a number;
//// - a URL part `/issues/` or `/pull/` and a number, after any character.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import gleam/list
import gleam/string
import glexer
import glexer/token
import tools/table_generator/naming

const rule_name = "issue_link"

/// One way to name an issue or pull request: the text, whether its case
/// counts, whether white space separates it from the number, and the least
/// digits the number has.
type Form {
  Form(text: String, exact_case: Bool, spaced: Bool, least_digits: Int)
}

const forms = [
  Form("#", True, False, 2),
  Form("/issues/", True, False, 1),
  Form("/pull/", True, False, 1),
  Form("issues", False, True, 1),
  Form("issue", False, True, 1),
  Form("pull requests", False, True, 1),
  Form("pull request", False, True, 1),
  Form("PR", True, True, 1),
]

/// Each comment of the file, whole-line or after code, that names an issue or
/// a pull request, one breach per comment line, in order.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  let found =
    glexer.new(file.text)
    |> glexer.discard_whitespace
    |> glexer.lex
    |> list.filter_map(fn(lexed) {
      case lexed {
        #(token.CommentNormal(text), position)
        | #(token.CommentDoc(text), position)
        | #(token.CommentModule(text), position) ->
          case holds_a_form(text) && scan(text, "") {
            True -> Ok(position.byte_offset)
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  syntax.lines_of(text: file.text, byte_offsets: found)
  |> list.map(fn(line) { Breach(path: file.path, line:, rule: rule_name) })
}

/// Whether the text holds the text of any form: a whole-string search that
/// leaves the grapheme walk for the few comments that could name one.
fn holds_a_form(text: String) -> Bool {
  let lower = string.lowercase(text)
  list.any(forms, fn(form) {
    case form.exact_case {
      True -> string.contains(text, form.text)
      False -> string.contains(lower, form.text)
    }
  })
}

/// Walks the text, `before` being the grapheme just passed ("" at the start).
fn scan(rest: String, before: String) -> Bool {
  case string.pop_grapheme(rest) {
    Error(Nil) -> False
    Ok(#(grapheme, after)) ->
      case list.any(forms, names(_, rest, before)) {
        True -> True
        False -> scan(after, grapheme)
      }
  }
}

/// Whether the form starts the text and a number follows it. A form is read
/// after a character that is no letter or digit; a URL part, after any.
fn names(form: Form, rest: String, before: String) -> Bool {
  let length = string.length(form.text)
  let start = string.slice(rest, 0, length)
  let starts = case form.exact_case {
    True -> start == form.text
    False -> string.lowercase(start) == form.text
  }
  let bounded = string.starts_with(form.text, "/") || !is_word(before)
  starts && bounded && number_after(string.drop_start(rest, length), form)
}

/// Whether the text is, after the white space and the `#` a spaced form
/// allows, at least the form's digits and then no letter or digit.
fn number_after(text: String, form: Form) -> Bool {
  let text = case form.spaced {
    False -> Ok(text)
    True ->
      case string.trim_start(text) {
        trimmed if trimmed == text -> Error(Nil)
        trimmed -> Ok(string.remove_prefix(trimmed, "#"))
      }
  }
  case text {
    Ok(text) -> {
      let #(digits, after) = take_digits(text, 0)
      digits >= form.least_digits && !is_word(string.slice(after, 0, 1))
    }
    Error(Nil) -> False
  }
}

fn take_digits(text: String, count: Int) -> #(Int, String) {
  case string.pop_grapheme(text) {
    Ok(#(grapheme, after)) ->
      case naming.is_digit(grapheme) {
        True -> take_digits(after, count + 1)
        False -> #(count, text)
      }
    Error(Nil) -> #(count, text)
  }
}

/// An ASCII letter or digit.
fn is_word(grapheme: String) -> Bool {
  grapheme != ""
  && string.contains(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
    grapheme,
  )
}
