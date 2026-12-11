//// The issue-link rule. Expected values are the writing-code rule that a
//// comment holds no link to an issue or a pull request, and `CLAUDE.md` ("the
//// code never names an issue"): a `//`, `///` or `////` comment, whole-line or
//// after code, that holds `#` and two or more digits, `issue`, `pull request`
//// or `PR` and a number, or an issues or pull URL with a number, is a breach.
//// A string literal holds text, never a comment, so a string that looks like
//// a comment is no breach. Game text such as "Auto-Attack #1" (Spell4 33251)
//// is no citation. Every case but the real tree is planted.

import code_rule/issue_link
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import gleam/list
import tools/owned_test
import unitest

fn lines_of(lines: List(String)) -> List(Int) {
  planted.lines(
    issue_link.breaches(planted.file("src/planted/rule.gleam", lines)),
  )
}

pub fn a_comment_that_names_an_issue_or_pull_request_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a plain comment", ["// see #1483"], [1]),
    #("a doc comment", ["/// see #1483"], [1]),
    #("a module comment", ["//// see #1483"], [1]),
    #("a comment after code", ["pub const x = 1 // see #1483"], [1]),
    #("a number in parentheses", ["// the rule (#1690) holds"], [1]),
    #("issue", ["// as issue 1805 says"], [1]),
    #("a capital Issue", ["// Issue 12 says so"], [1]),
    #("issues", ["// see issues 403 and 1354"], [1]),
    #("pull request", ["// as pull request 1838 says"], [1]),
    #("PR", ["// as PR 77 says"], [1]),
    #("an issues URL", ["// see github.com/x/y/issues/5"], [1]),
    #("a pull URL", ["// see https://github.com/x/y/pull/9"], [1]),
    #("each comment of a multi-line one", ["// first #12", "// then #13"], [
      1,
      2,
    ]),
    #(
      "two comments after a line with a non-ASCII letter",
      [
        "pub const name = \"Größe\"",
        "// see #1483",
        "pub const other = 2",
        "// as issue 12 says",
      ],
      [2, 4],
    ),
  ]
  list.each(rows, fn(row) {
    assert lines_of(row.1) == row.2 as { "wrong breaches for " <> row.0 }
  })
}

pub fn a_comment_that_numbers_a_game_thing_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("Auto-Attack #1", ["// Spell4 33251 is named Auto-Attack #1"]),
    #("a quoted #2", ["// Spell4 33252 reads \"#2\""]),
    #("one digit", ["// the fifth is #5"]),
    #("a colour", ["// the colour #8f978f"]),
    #("the word issue", ["// the issue is open"]),
    #("the words pull request", ["// a pull request"]),
    #("a table row and a hex number", ["// Spell4 44262 and 0x17f"]),
    #("a plain comment", ["// a plain comment with no number"]),
  ]
  list.each(rows, fn(row) {
    assert lines_of(row.1) == [] as { "a breach for " <> row.0 }
  })
}

pub fn a_string_is_no_comment_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a number in a string", ["pub const a = \"see #1483\""], []),
    #("a comment in a string", ["pub const a = \"// issue 12\""], []),
    #(
      "a multi-line string",
      ["pub const a = \"first", "// see #1483", "last\""],
      [],
    ),
    #("a URL in a string", ["pub const a = \"http://x/issues/5\""], []),
    #(
      "a comment after a string",
      ["pub const a = \"http://x/issues/5\" // see #1483"],
      [1],
    ),
    #(
      "a comment after a string that looks like a comment",
      ["pub const a = \"// issue 12\" // as issue 12 says"],
      [1],
    ),
  ]
  list.each(rows, fn(row) {
    assert lines_of(row.1) == row.2 as { "wrong breaches for " <> row.0 }
  })
}

pub fn no_comment_in_src_or_dev_names_an_issue_or_pull_request_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "issue_link",
    breaches: list.flat_map(
      repository.sources(under: ["src", "dev"]),
      issue_link.breaches,
    ),
  )
}
