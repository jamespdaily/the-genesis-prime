//// The module-name rule. Expected values are the writing-code rule that no module is named
//// `rules`, `types` or `utils`: a name that says only the kind of its content. A module is a
//// tracked `.gleam` or `.erl` file; only a name that is exactly one of the three is refused, so
//// a name that merely holds the word (`spell4_spell_types`, generated from the client's
//// `Spell4SpellTypes.tbl`) stays. Every case but the real tree is planted.

import code_rule/module_name
import code_rule/repository
import code_rule/rule_report
import gleam/list
import tools/owned_test
import unitest

fn breached(paths: List(String)) -> List(String) {
  list.map(module_name.breaches(paths), fn(breach) { breach.path })
}

pub fn a_module_named_rules_types_or_utils_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #("a Gleam rules module", "src/genesis_prime/unit/rules.gleam"),
    #("a Gleam types module", "dev/tools/types.gleam"),
    #("a Gleam utils module", "test/support/utils.gleam"),
    #("an Erlang helper", "src/x/rules.erl"),
  ]
  list.each(rows, fn(row) {
    let breaches =
      module_name.breaches(["src/genesis_prime/unit/unit.gleam", row.1])
    assert list.map(breaches, fn(breach) { #(breach.path, breach.line) })
      == [#(row.1, 1)]
      as { "wrong breaches for " <> row.0 }
  })
}

pub fn a_module_whose_name_only_holds_a_kind_word_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #(
      "a generated module named for a client table",
      "src/genesis_prime/data/table/spell4_spell_types.gleam",
    ),
    #("a name that ends in rules", "src/genesis_prime/unit/unit_rules.gleam"),
    #(
      "a name that starts with rules",
      "src/genesis_prime/unit/rules_engine.gleam",
    ),
    #("a folder named rules", "src/genesis_prime/rules/engine.gleam"),
    #("a migration", "priv/migrations/0014_rules_in_the_schema.sql"),
    #("a markdown file", "docs/rules.md"),
  ]
  list.each(rows, fn(row) {
    assert breached([row.1]) == [] as { "a breach for " <> row.0 }
  })
}

pub fn no_module_of_the_tree_is_named_rules_types_or_utils_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "module_name",
    breaches: module_name.breaches(repository.tracked_paths()),
  )
}
