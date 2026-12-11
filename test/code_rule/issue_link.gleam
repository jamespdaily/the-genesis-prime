//// No comment in the source names an issue or a pull request. The repository
//// keeps its reasoning in the code, the tests and the checks, so a pointer to
//// an issue or pull request in a `//`, `///` or `////` comment is a pointer
//// to something that is not the code.
////
//// The text is lexed with glexer, the one reader here that cannot take a
//// string for a comment, and each comment token is read for the forms below.
//// A comment names an issue or pull request when it holds:
////
//// - `#` and two or more digits, after a character that is no letter or
////   digit and before one (one digit is game text such as "Auto-Attack #1",
////   and `#8f978f` is a colour);
//// - `issue`, `issues`, `pull request`, `pull requests` or `PR`, then a
////   space and a number, with an optional `#` before it;
//// - a URL with `/issues/` or `/pull/` and a number.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import gleam/list
import gleam/string
import glexer
import glexer/token

const rule_name = "issue_link"

/// Words that, with a number after them, name an issue or pull request, read
/// in any case. `PR` is read only in capitals.
const named_words = ["issues", "issue", "pull requests", "pull request"]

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
          case names_issue(text) {
            True -> Ok(position.byte_offset)
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  syntax.lines_of(text: file.text, byte_offsets: found)
  |> list.map(fn(line) { Breach(path: file.path, line:, rule: rule_name) })
}

/// Whether the text of one comment holds a form above.
fn names_issue(text: String) -> Bool {
  scan(text, "")
}

/// Walks the text, `before` being the grapheme just passed ("" at the start).
fn scan(rest: String, before: String) -> Bool {
  case string.pop_grapheme(rest) {
    Error(Nil) -> False
    Ok(#(grapheme, after)) ->
      case starts_a_citation(rest, grapheme, before) {
        True -> True
        False -> scan(after, grapheme)
      }
  }
}

fn starts_a_citation(rest: String, grapheme: String, before: String) -> Bool {
  case grapheme {
    "#" -> !is_word(before) && number_at(string.drop_start(rest, 1), 2)
    "/" -> is_number_after(rest, "/issues/") || is_number_after(rest, "/pull/")
    _ ->
      !is_word(before)
      && {
        string.starts_with(rest, "PR")
        && named_number(rest, "PR")
        || list.any(named_words, fn(word) {
          string.lowercase(string.slice(rest, 0, string.length(word))) == word
          && named_number(rest, word)
        })
      }
  }
}

/// Whether the word at the start of the text is followed by a space, an
/// optional `#` and a number.
fn named_number(rest: String, word: String) -> Bool {
  let after = string.drop_start(rest, string.length(word))
  case string.trim_start(after) {
    trimmed if trimmed == after -> False
    trimmed -> {
      let trimmed = case string.starts_with(trimmed, "#") {
        True -> string.drop_start(trimmed, 1)
        False -> trimmed
      }
      number_at(trimmed, 1)
    }
  }
}

fn is_number_after(rest: String, prefix: String) -> Bool {
  string.starts_with(rest, prefix)
  && number_at(string.drop_start(rest, string.length(prefix)), 1)
}

/// Whether the text starts with at least `least` digits and then no letter or
/// digit.
fn number_at(text: String, least: Int) -> Bool {
  let #(digits, after) = take_digits(text, 0)
  digits >= least && !is_word(string.slice(after, 0, 1))
}

fn take_digits(text: String, count: Int) -> #(Int, String) {
  case string.pop_grapheme(text) {
    Ok(#(grapheme, after)) ->
      case is_digit(grapheme) {
        True -> take_digits(after, count + 1)
        False -> #(count, text)
      }
    Error(Nil) -> #(count, text)
  }
}

fn is_digit(grapheme: String) -> Bool {
  string.contains("0123456789", grapheme) && grapheme != ""
}

/// An ASCII letter or digit.
fn is_word(grapheme: String) -> Bool {
  grapheme != ""
  && string.contains(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
    grapheme,
  )
}
