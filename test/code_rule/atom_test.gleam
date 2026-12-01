//// The atom and term rule. Expected values are the rule in CLAUDE.md (decode
//// client bytes at the connection into typed values) and its configuration
//// under `[tools.code_rules]`: outside the modules listed in `atom_or_term`,
//// the source makes no atom from a string (`atom.create`, an external to
//// `erlang:binary_to_atom` or `erlang:list_to_atom`) and reads no term from
//// bytes (`erlang:binary_to_term`), so client input can neither fill the atom
//// table nor build terms. A module is named by its path under `src/`. Each
//// call is planted once in a made-up file.

import code_rule/atom
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import gleam/list
import gleam/string
import simplifile
import tools/owned_test
import unitest

fn external_to(function: String) -> List(String) {
  [
    "//// A planted module.",
    "",
    "@external(erlang, \"erlang\", \""
      <> function
      <> "\") pub fn convert(input: a) -> b",
  ]
}

pub fn the_allowed_modules_are_read_from_the_project_file_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let project_file =
    string.join(
      [
        "name = \"planted\"",
        "",
        "[tools.code_rules]",
        "effectful_modules = []",
        "pure_erlang = []",
        "atom_or_term = [",
        "  { module = \"planted/codec\", reason = \"decodes the planted protocol\" },",
        "  { module = \"planted/table\", reason = \"names the planted columns\" },",
        "]",
      ],
      "\n",
    )
  assert atom.allowed(project_file) == ["planted/codec", "planted/table"]
}

pub fn a_call_that_makes_an_atom_from_a_string_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/rule.gleam", [
      "import gleam/erlang/atom",
      "",
      "pub fn make(name: String) -> atom.Atom {",
      "  atom.create(name)",
      "}",
    ])
  assert planted.lines(atom.breaches(file, [])) == [4]
}

pub fn an_external_that_makes_an_atom_from_a_string_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(["binary_to_atom", "list_to_atom"], fn(function) {
    let file = planted.file("src/planted/rule.gleam", external_to(function))
    assert planted.lines(atom.breaches(file, [])) == [3]
      as { "no breach for erlang:" <> function }
  })
}

pub fn an_external_that_reads_a_term_from_bytes_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/rule.gleam", external_to("binary_to_term"))
  assert planted.lines(atom.breaches(file, [])) == [3]
}

pub fn a_listed_module_may_make_atoms_and_read_terms_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/codec.gleam", [
      "import gleam/erlang/atom",
      "",
      "pub fn make(name: String) -> atom.Atom {",
      "  atom.create(name)",
      "}",
      "@external(erlang, \"erlang\", \"binary_to_atom\") pub fn a(input: a) -> b",
      "@external(erlang, \"erlang\", \"list_to_atom\") pub fn b(input: a) -> b",
      "@external(erlang, \"erlang\", \"binary_to_term\") pub fn c(input: a) -> b",
    ])
  assert atom.breaches(file, ["planted/codec"]) == []
}

pub fn a_module_beside_the_listed_one_still_breaks_the_rule_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/other.gleam", external_to("binary_to_term"))
  assert planted.lines(atom.breaches(file, ["planted/codec"])) == [3]
}

pub fn a_call_that_only_reads_an_atom_that_exists_is_not_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/rule.gleam", [
      "import gleam/erlang/atom",
      "",
      "pub fn look(name: String) -> Result(atom.Atom, Nil) {",
      "  atom.get(name)",
      "}",
      "",
      "pub fn spell(value: atom.Atom) -> String {",
      "  atom.to_string(value)",
      "}",
      "@external(erlang, \"erlang\", \"binary_to_existing_atom\") pub fn c(input: a) -> b",
      "@external(erlang, \"erlang\", \"abs\") pub fn d(input: Int) -> Int",
    ])
  assert atom.breaches(file, []) == []
}

pub fn no_module_in_src_outside_the_listed_ones_makes_an_atom_or_reads_a_term_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let assert Ok(project_file) = simplifile.read("gleam.toml")
    as "gleam.toml could not be read"
  let allowed = atom.allowed(project_file)
  let files = repository.sources(["src"])
  rule_report.check_breaches(
    rule: "atom",
    breaches: list.flat_map(files, atom.breaches(_, allowed)),
  )
}

pub fn an_erlang_helper_that_reads_a_term_or_makes_an_atom_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/codec_ffi.erl", [
      "-module(codec_ffi).",
      "-export([read/1, name/1, other/1]).",
      "read(Bytes) -> binary_to_term(Bytes).",
      "name(Text) -> erlang:binary_to_atom(Text).",
      "other(Text) -> list_to_atom(Text).",
    ])
  assert planted.lines(atom.erlang_breaches(file, [])) == [3, 4, 5]
}

pub fn an_erlang_helper_that_is_listed_or_only_mentions_the_calls_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let listed =
    planted.file("src/planted/codec_ffi.erl", [
      "-module(codec_ffi).",
      "read(Bytes) -> binary_to_term(Bytes).",
    ])
  assert atom.erlang_breaches(listed, ["planted/codec_ffi"]) == []
  let mentions =
    planted.file("src/planted/other_ffi.erl", [
      "%% binary_to_term(Bytes) would read a term; this module never calls it.",
      "-module(other_ffi).",
      "known(Text) -> binary_to_existing_atom(Text).",
    ])
  assert atom.erlang_breaches(mentions, []) == []
}

pub fn no_erlang_helper_in_src_outside_the_listed_ones_makes_an_atom_or_reads_a_term_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let assert Ok(project_file) = simplifile.read("gleam.toml")
    as "gleam.toml could not be read"
  let allowed = atom.allowed(project_file)
  let files = repository.erlang_sources(under: ["src"])
  rule_report.check_breaches(
    rule: "atom",
    breaches: list.flat_map(files, atom.erlang_breaches(_, allowed)),
  )
}

pub fn an_erlang_helper_is_read_as_the_compiler_reads_it_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/codec_ffi.erl", [
      "-module(codec_ffi).",
      "refer() -> fun erlang:binary_to_term/1.",
      "spaced(Bytes) -> binary_to_term",
      "  (Bytes).",
      "after_percent(Bytes) -> _ = \"%\", binary_to_term(Bytes).",
      "label() -> <<\"binary_to_term(\">>.",
      "other(Bytes) -> codec:binary_to_term(Bytes).",
      "safe(Bytes) -> safe_binary_to_term(Bytes).",
    ])
  assert planted.lines(atom.erlang_breaches(file, [])) == [2, 3, 5]
}
