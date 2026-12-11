//// The ASCII-helper rule. Expected values are the writing-code rule that one shared function
//// replaces copies: `genesis_prime/data/ascii` holds the digit, letter, alphanumeric and hex
//// tests, and no other file spells out the ten digits as a set or defines a function for such a
//// test. A string that holds the digits as data (a hash, a test vector: it repeats characters)
//// is no set. Every case but the real tree is planted.

import code_rule/ascii_helper
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile, SourceFile}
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

/// The imports a planted file starts with, so that `ascii.`, `string.` and `list.` name the
/// modules they stand for; the lines of a breach are counted after them.
const imports = [
  "import genesis_prime/data/ascii", "import gleam/list", "import gleam/string",
]

fn with_imports(lines: List(String)) -> SourceFile {
  planted.file("src/planted/site.gleam", list.append(imports, lines))
}

fn after_imports(lines: List(Int)) -> List(Int) {
  list.map(lines, fn(line) { line - list.length(imports) })
}

fn definition_lines(lines: List(String)) -> List(Int) {
  planted.lines(ascii_helper.definitions(with_imports(lines)))
  |> after_imports
}

fn alphabet_lines(lines: List(String)) -> List(Int) {
  planted.lines(ascii_helper.alphabet_searches(with_imports(lines)))
  |> after_imports
}

const small = "abcdefghijklmnopqrstuvwxyz"

const capitals = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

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

pub fn a_search_in_a_spelled_out_alphabet_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let search = fn(haystack: String) {
    [
      "fn f(g: String) -> Bool {",
      "  string.contains(" <> haystack <> ", g)",
      "}",
    ]
  }
  let rows = [
    #("the small letters", search("\"" <> small <> "\""), [2]),
    #("the capitals", search("\"" <> capitals <> "\""), [2]),
    #("both cases", search("\"" <> capitals <> small <> "\""), [2]),
    #("the small letters and an underscore", search("\"" <> small <> "_\""), [2]),
    #("the six hex letters", search("\"abcdef\""), [2]),
    #("a run inside other characters", search("\"-_.abcdefg\""), [2]),
    #(
      "a label on the haystack",
      [
        "fn f(g: String) -> Bool {",
        "  string.contains(does: \"" <> small <> "\", contain: g)",
        "}",
      ],
      [2],
    ),
    #(
      "a piped haystack",
      [
        "fn f(g: String) -> Bool {",
        "  \"" <> small <> "\" |> string.contains(g)",
        "}",
      ],
      [2],
    ),
    #(
      "a list of the letters",
      [
        "fn f(g: String) -> Bool {",
        "  list.contains(string.to_graphemes(\"" <> small <> "\"), g)",
        "}",
      ],
      [2],
    ),
    #(
      "a piped list of the letters",
      [
        "fn f(g: String) -> Bool {",
        "  \"" <> small <> "\" |> string.to_graphemes |> list.contains(g)",
        "}",
      ],
      [2],
    ),
    #(
      "the module under another name",
      [
        "import gleam/string as text",
        "fn f(g: String) -> Bool {",
        "  text.contains(\"" <> small <> "\", g)",
        "}",
      ],
      [3],
    ),
    #(
      "a search on each of two lines",
      [
        "fn f(g: String) -> Bool {",
        "  string.contains(\"" <> small <> "\", g)",
        "    || string.contains(\"" <> capitals <> "\", g)",
        "}",
      ],
      [2, 3],
    ),
  ]
  list.each(rows, fn(row) {
    assert alphabet_lines(row.1) == row.2 as { "wrong breaches for " <> row.0 }
  })
}

pub fn an_alphabet_held_as_data_or_searched_for_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a letter picked out of the alphabet by position", [
      "fn f(index: Int) -> String {",
      "  string.slice(\"" <> small <> "\", index % 26, 1)",
      "}",
    ]),
    #("an alphabet bound to a name", [
      "fn f(number: Int) -> String {",
      "  let alphabet = \"" <> small <> "\"",
      "  string.slice(alphabet, at_index: number / 26, length: 1)",
      "}",
    ]),
    #("the graphemes of both cases as a list to build", [
      "fn f(extra: List(String)) -> List(String) {",
      "  list.append(string.to_graphemes(\""
        <> capitals
        <> small
        <> "\"), extra)",
      "}",
    ]),
    #("the alphabet as the needle", [
      "fn f(text: String) -> Bool {",
      "  string.contains(text, \"" <> small <> "\")",
      "}",
    ]),
    #("five letters in order", [
      "fn f(g: String) -> Bool { string.contains(\"abcde\", g) }",
    ]),
    #("the letters out of order", [
      "fn f(g: String) -> Bool { string.contains(\"zyxwvu\", g) }",
    ]),
    #("a run inside a text that repeats characters", [
      "fn f(g: String) -> Bool { string.contains(\"abcdef and abcdef\", g) }",
    ]),
    #("two separators", [
      "fn f(g: String) -> Bool { string.contains(\"_-\", g) }",
    ]),
    #("a message", [
      "fn f(g: String) -> Bool { string.contains(\"Unable to read the file\", g) }",
    ]),
    #("a list that holds one long string", [
      "fn f(g: String) -> Bool { list.contains([\"" <> small <> "\"], g) }",
    ]),
    #("the alphabet in a comment", ["// the letters are " <> small]),
  ]
  list.each(rows, fn(row) {
    assert alphabet_lines(row.1) == [] as { "a breach for " <> row.0 }
  })
  assert ascii_helper.alphabet_searches(SourceFile(
      path: ascii_helper.home,
      text: "fn f(g) { string.contains(\"" <> small <> "\", g) }\n",
    ))
    == []
}

pub fn an_is_word_that_only_mentions_ascii_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #(
      "the name in a string",
      [
        "fn is_word(g: String) -> Bool {",
        "  g == \"_\" || string.contains(\"ascii.\", g)",
        "}",
      ],
      [1],
    ),
    #(
      "a call on a constant, not on the grapheme",
      [
        "fn is_word(g: String) -> Bool {",
        "  g == \"_\" || ascii.is_digit(\"1\")",
        "}",
      ],
      [1],
    ),
    #(
      "the function named and not called",
      [
        "fn is_word(g: String) -> Bool {",
        "  g == \"_\" || list.is_empty([ascii.is_digit])",
        "}",
      ],
      [1],
    ),
    #(
      "a call of another module with the grapheme",
      [
        "fn is_word(g: String) -> Bool {",
        "  string.contains(\"x\", g) || string.is_empty(g)",
        "}",
      ],
      [1],
    ),
    #(
      "a call of ascii with another value",
      [
        "fn is_word(g: String) -> Bool {",
        "  ascii.is_digit(string.uppercase(\"a\")) || g == \"-\"",
        "}",
      ],
      [1],
    ),
  ]
  list.each(rows, fn(row) {
    assert definition_lines(row.1) == row.2
      as { "wrong breaches for " <> row.0 }
  })
}

pub fn an_is_word_that_calls_the_ascii_module_on_its_grapheme_however_named_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("the module under another name", [
      "import genesis_prime/data/ascii as characters",
      "fn is_word(g: String) -> Bool {",
      "  characters.is_alphanumeric(g) || g == \"-\"",
      "}",
    ]),
    #("the function imported by name", [
      "import genesis_prime/data/ascii.{is_alphanumeric}",
      "fn is_word(g: String) -> Bool {",
      "  is_alphanumeric(g) || g == \"-\"",
      "}",
    ]),
    #("the grapheme piped in", [
      "fn is_word(g: String) -> Bool {",
      "  { g |> ascii.is_alphanumeric } || g == \"-\"",
      "}",
    ]),
    #("the grapheme under another name", [
      "fn is_word(letter: String) -> Bool {",
      "  ascii.is_alphanumeric(letter) || letter == \"-\"",
      "}",
    ]),
    #("a labelled grapheme", [
      "fn is_word(g: String) -> Bool {",
      "  ascii.is_alphanumeric(grapheme: g) || g == \"-\"",
      "}",
    ]),
  ]
  list.each(rows, fn(row) {
    assert definition_lines(row.1) == [] as { "a breach for " <> row.0 }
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

pub fn no_file_of_the_tree_searches_a_spelled_out_alphabet_outside_the_ascii_module_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "ascii_helper alphabet searches",
    breaches: list.flat_map(
      repository.sources(under: ["src", "dev", "test"]),
      ascii_helper.alphabet_searches,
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
