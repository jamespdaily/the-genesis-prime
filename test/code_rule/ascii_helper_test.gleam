//// The ASCII-helper rule. Expected values are the writing-code rule that one shared function
//// replaces copies: `genesis_prime/platform/ascii` holds the digit, letter, alphanumeric and hex
//// tests, and no other file spells out the ten digits as a set or defines a function for such a
//// test. A string that holds the digits as data (a hash, a test vector: it repeats characters)
//// is no set. Every case but the real tree is planted.

import code_rule/ascii_helper
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{SourceFile}
import code_rule/syntax
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The ten digits as text, built here so this file spells out no set itself.
fn digits() -> String {
  int.range(from: 0, to: 10, with: "", run: fn(text, digit) {
    text <> int.to_string(digit)
  })
}

fn set_lines(lines: List(String)) -> List(Int) {
  planted.lines(
    ascii_helper.digit_sets(planted.file("src/planted/site.gleam", lines)),
  )
}

fn definition_lines(lines: List(String)) -> List(Int) {
  planted.lines(
    ascii_helper.definitions(planted.file("src/planted/site.gleam", lines)),
  )
}

pub fn a_spelled_out_set_of_the_digits_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("the digits alone", ["pub const a = \"" <> digits() <> "\""], [1]),
    #(
      "the digits and the lower-case hex letters",
      ["pub const a = \"" <> digits() <> "abcdef\""],
      [1],
    ),
    #(
      "both cases of hex and a dash",
      ["pub const a = \"" <> digits() <> "abcdefABCDEF-\""],
      [1],
    ),
    #(
      "letters before the digits, as a word set",
      ["pub const a = \"_abcXYZ" <> digits() <> "\""],
      [1],
    ),
    #("the digits and a point", ["pub const a = \"" <> digits() <> ".\""], [1]),
    #(
      "the ten strings as a case pattern",
      [
        "pub fn f(x) {",
        "  case x {",
        "    \"0\" | \"1\" | \"2\" | \"3\" | \"4\" | \"5\" | \"6\" | \"7\" | \"8\" | \"9\" -> True",
        "    _ -> False",
        "  }",
        "}",
      ],
      [3],
    ),
    #(
      "the ten strings as a list",
      [
        "pub const a = [",
        "  \"0\", \"1\", \"2\", \"3\", \"4\", \"5\", \"6\", \"7\", \"8\", \"9\",",
        "]",
      ],
      [2],
    ),
    #(
      "a set on each of two lines",
      [
        "pub const a = \"" <> digits() <> "\"",
        "pub const b = \"" <> digits() <> "abcdef\"",
      ],
      [1, 2],
    ),
  ]
  list.each(rows, fn(row) {
    assert set_lines(row.1) == row.2 as { "wrong breaches for " <> row.0 }
  })
}

pub fn text_that_holds_the_digits_as_data_or_part_of_them_is_no_set_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let hash = digits() <> "abcdef"
  let rows = [
    #("a 64-digit hash vector", [
      "pub const a = \"" <> string.repeat(hash, 4) <> "\"",
    ]),
    #("digits repeated in a longer text", [
      "pub const a = \"ZZ" <> digits() <> "QQ" <> digits() <> "\"",
    ]),
    #("a message that holds the digits", [
      "pub const a = \"opcode 0x" <> digits() <> "ABCDEF: link\"",
    ]),
    #("nine digits", ["pub const a = \"012345678\""]),
    #("the digits out of order", ["pub const a = \"1032547698\""]),
    #("the ten strings with one missing", [
      "pub const a = [\"0\", \"1\", \"2\", \"3\", \"4\", \"5\", \"6\", \"7\", \"9\"]",
    ]),
    #("the ten strings out of order", [
      "pub const a = [\"1\", \"0\", \"2\", \"3\", \"4\", \"5\", \"6\", \"7\", \"8\", \"9\"]",
    ]),
    #("the ten strings with two kinds of separator", [
      "pub const a = [\"0\", \"1\", \"2\", \"3\", \"4\" | \"5\", \"6\", \"7\", \"8\", \"9\"]",
    ]),
    #("the digits in a comment", ["// the digits are " <> digits()]),
    #("the digits as a hex literal", [
      "pub const a = 0x" <> digits() <> "ABCDEF",
    ]),
  ]
  list.each(rows, fn(row) {
    assert set_lines(row.1) == [] as { "a breach for " <> row.0 }
  })
}

pub fn the_ascii_module_may_hold_the_digits_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    SourceFile(
      path: ascii_helper.home,
      text: "pub fn is_digit(g) { g == \"" <> digits() <> "\" }\n",
    )
  assert ascii_helper.digit_sets(file) == []
  assert ascii_helper.definitions(file) == []
}

pub fn a_function_named_for_a_character_test_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows =
    list.map(
      [
        "is_digit",
        "is_a_digit",
        "is_digits",
        "is_letter",
        "is_alphanumeric",
        "is_hex_digit",
        "is_word",
      ],
      fn(name) {
        #(
          name,
          [
            "pub const a = 1",
            "fn " <> name <> "(g: String) -> Bool {",
            "  g == \"x\"",
            "}",
          ],
          [2],
        )
      },
    )
  let more = [
    #(
      "a public function",
      ["pub fn is_digit(g: String) -> Bool {", "  True", "}"],
      [1],
    ),
    #(
      "an is_word that does not call ascii",
      ["fn is_word(g: String) -> Bool {", "  g == \"_\"", "}"],
      [1],
    ),
    #(
      "an is_word of two statements that calls ascii",
      [
        "fn is_word(g: String) -> Bool {",
        "  let a = ascii.is_digit(g)",
        "  a || g == \"-\"",
        "}",
      ],
      [1],
    ),
    #(
      "two definitions",
      [
        "fn is_digit(g: String) -> Bool {",
        "  True",
        "}",
        "fn is_hex_digit(g: String) -> Bool {",
        "  True",
        "}",
      ],
      [1, 4],
    ),
  ]
  list.each(list.append(rows, more), fn(row) {
    assert definition_lines(row.1) == row.2
      as { "wrong breaches for " <> row.0 }
  })
}

pub fn a_one_statement_is_word_that_calls_ascii_and_other_names_are_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("an is_word with an extra character", [
      "fn is_word(g: String) -> Bool {",
      "  ascii.is_alphanumeric(g) || g == \"-\"",
      "}",
    ]),
    #("an is_word that asks for a non-empty grapheme", [
      "fn is_word(g: String) -> Bool {",
      "  g != \"\" && ascii.is_alphanumeric(g)",
      "}",
    ]),
    #("a name with its own extra character", [
      "fn is_name_character(g: String) -> Bool {",
      "  g == \"_\" || ascii.is_alphanumeric(g)",
      "}",
    ]),
    #("a call of the shared test", [
      "pub fn f(g: String) -> Bool {",
      "  ascii.is_digit(g)",
      "}",
    ]),
    #("the name in a string", ["pub const a = \"fn is_digit(g)\""]),
  ]
  list.each(rows, fn(row) {
    assert definition_lines(row.1) == [] as { "a breach for " <> row.0 }
  })
}

pub fn no_file_of_the_tree_spells_out_the_digits_outside_the_ascii_module_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "ascii_helper digit sets",
    breaches: list.flat_map(
      repository.sources(under: ["src", "dev", "test"]),
      ascii_helper.digit_sets,
    ),
  )
}

pub fn no_file_of_the_tree_defines_a_character_test_outside_the_ascii_module_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "ascii_helper definitions",
    breaches: list.flat_map(
      repository.sources(under: ["src", "dev", "test"]),
      ascii_helper.definitions,
    ),
  )
}

pub fn the_ascii_module_imports_only_the_standard_library_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    SourceFile(path: ascii_helper.home, text: source.read(ascii_helper.home))
  let foreign =
    list.filter(syntax.imported_modules(file), fn(module) {
      !string.starts_with(module, "gleam/")
    })
  assert foreign == []
    as { "the ascii module imports " <> string.join(foreign, ", ") }
}
