//// The register-effect rule. Expected values are the Design of the unit as a process
//// (the unit is started by the map and found by its address; the connections' registry holds
//// connections only): no type declares a `Register` or `Unregister` variant, so no rule can
//// build one. The breach is planted once in a made-up file, and the server's own code is
//// checked.

import code_rule/planted
import code_rule/register_effect
import code_rule/repository
import code_rule/rule_report
import gleam/list
import tools/owned_test
import unitest

pub fn a_variant_named_register_or_unregister_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/effect.gleam", [
      "pub type Effect {",
      "  Write(bytes: BitArray)",
      "  Register(address: Int)",
      "}",
      "",
      "pub type Other {",
      "  Unregister(address: Int)",
      "}",
    ])
  assert register_effect.breaches(file) |> planted.lines == [1, 6]
}

pub fn a_type_with_other_variants_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted/effect.gleam", [
      "pub type Effect {",
      "  Write(bytes: BitArray)",
      "  Registered(address: Int)",
      "}",
    ])
  assert register_effect.breaches(file) == []
}

pub fn no_rule_builds_a_register_or_unregister_effect_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  rule_report.check_breaches(
    rule: "register_effect",
    breaches: list.flat_map(
      repository.sources(["src"]),
      register_effect.breaches,
    ),
  )
}
