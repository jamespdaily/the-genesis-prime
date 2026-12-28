//// The router-arms rule. Each arm of `taken`, `event_taken`, `timer_fired`, `read_store` and
//// `read_map` in the character's rule file is one call into a feature's step module, after the
//// check that the message comes from the attached unit where there is one, or a `panic` with its
//// reason. Every case is planted but the last, which reads the real tree.

import code_rule/planted
import code_rule/repository
import code_rule/router_arms
import code_rule/rule_report
import gleam/list
import tools/owned_test
import unitest

const router = "src/genesis_prime/character/character_rule.gleam"

/// The breach lines of a router file whose `taken` holds these arms, from line 3 on.
fn breach_lines(arms arms: List(String)) -> List(Int) {
  let lines =
    list.flatten([
      ["fn taken(state, message) {", "  case message {"],
      arms,
      [
        "  }",
        "}",
        "fn event_taken(state, event) {",
        "  case event {",
        "    Died -> event_step.died(state:)",
        "  }",
        "}",
        "fn timer_fired(state, timer) {",
        "  case timer {",
        "    MailTimer -> mail_step.mail_due(state:)",
        "  }",
        "}",
        "fn read_store(state, reading) {",
        "  case reading {",
        "    ForMail(reading:) -> mail_step.answered(state:, reading:)",
        "  }",
        "}",
        "fn read_map(state, reading) {",
        "  case reading {",
        "    ForTravel(reading:) -> travel_step.answered(state:, reading:)",
        "  }",
        "}",
      ],
    ])
  planted.lines(router_arms.breaches(file: planted.file(router, lines)))
}

pub fn router_arms_hold_one_call_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #("one call", ["    A(x:) -> step.a(state:, x: x.y)"], []),
      #(
        "one call after the unit check",
        [
          "    A(from:) -> {",
          "      use <- from_unit(state:, from:, what: \"an a\")",
          "      step.a(state:)",
          "    }",
        ],
        [],
      ),
      #("another router", ["    A(event:) -> event_taken(state:, event:)"], []),
      #("a helper of the router's file", ["    A -> settled(state:)"], [3]),
      #("a panic with its reason", ["    A | B -> panic as \"neither\""], []),
      #("a panic with no reason", ["    A -> panic"], [3]),
      #(
        "a let",
        ["    A -> {", "      let x = step.a(state:)", "      x", "    }"],
        [3],
      ),
      #(
        "a nested case",
        [
          "    A(x:) ->",
          "      case x {",
          "        True -> step.a(state:)",
          "        False -> step.b(state:)",
          "      }",
        ],
        [4],
      ),
      #("a record update", ["    A -> State(..state, paused: True)"], [3]),
      #(
        "a record update in an argument",
        ["    A -> step.a(state: State(..state, paused: True))"],
        [3],
      ),
      #("a call in an argument", ["    A -> step.a(state:, x: f(state))"], [3]),
      #("a constant chosen by the router", ["    A -> step.a(told: None)"], [3]),
      #("a guard", ["    A(x:) if x -> step.a(state:)"], [3]),
      #(
        "another use line",
        [
          "    A -> {",
          "      use <- bool.guard(when: state, return: state)",
          "      step.a(state:)",
          "    }",
        ],
        [3],
      ),
    ],
    fn(row) {
      let #(name, arms, expected) = row
      assert #(name, breach_lines(arms:)) == #(name, expected)
    },
  )
  let no_routers = planted.file(router, ["fn step() {", "  Nil", "}"])
  assert list.length(router_arms.breaches(file: no_routers)) == 5
    as "a router that is gone is a breach, so a rename cannot empty the rule"
  let before_the_case =
    planted.file(router, [
      "fn taken(message) {",
      "  let x = message",
      "  case x {",
      "    A -> step.a()",
      "  }",
      "}",
      "fn event_taken(event) {",
      "  case event {",
      "    A -> step.a()",
      "  }",
      "}",
      "fn timer_fired(timer) {",
      "  case timer {",
      "    A -> step.a()",
      "  }",
      "}",
      "fn read_store(reading) {",
      "  case reading {",
      "    A -> step.a()",
      "  }",
      "}",
      "fn read_map(reading) {",
      "  case reading {",
      "    A -> step.a()",
      "  }",
      "}",
    ])
  assert planted.lines(router_arms.breaches(file: before_the_case)) == [1]
    as "a router is its case alone"
}

pub fn the_characters_router_arms_hold_one_call_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let assert Ok(file) =
    repository.sources(["src/genesis_prime/character"])
    |> list.find(fn(file) { file.path == router })
    as "the router is read"
  rule_report.check_breaches(
    rule: "router_arms",
    breaches: router_arms.breaches(file:),
  )
}
