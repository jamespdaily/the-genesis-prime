//// How many deaths a quest the route bot takes back is given (`quest_plan.lost_to_deaths`),
//// by what set it aside. The rule is the bot's own: three deaths give a quest up, and one
//// that came back from three deaths is given up at its first.

import bots/aside_kind
import bots/quest_plan.{Pass}
import gleam/list
import gleam/option.{Some}
import support/fixture_tables
import support/quest_plan_support
import tools/owned_test

pub fn only_a_quest_lost_to_deaths_comes_back_with_one_death_left_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 3487 holds conLevel 5. Each row: what set it aside, and whether one death and
  // three give it up once it is back.
  let tables = fixture_tables.shared()
  let rows = [
    #(aside_kind.RepeatedDeath, True, True),
    #(aside_kind.TooDear, False, True),
  ]
  list.each(rows, fn(row) {
    let #(kind, at_one, at_three) = row
    let aside =
      quest_plan_support.heard(frames: [])
      |> quest_plan.with_level(level: 5)
      |> quest_plan.sent(action: Pass(3487, Some(2), kind, "lost"))
      |> quest_plan.with_level(level: 6)
    assert quest_plan.returns(tables:, log: aside) == [3487]
    let back = quest_plan.returned(log: aside, quest_id: 3487)
    let given_up = fn(deaths) {
      quest_plan.lost_to_deaths(log: back, quest_id: 3487, deaths:, limit: 3)
    }
    assert given_up(1) == at_one
    assert given_up(3) == at_three
  })
}
