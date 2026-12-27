//// The hobby every character holds (`store/hobby`). No client code or table names when a
//// character gets one, so Cooking at level 1 is bezgelor's rule (`tradeskills/rules.ex:41`),
//// marked. Tradeskill 2 is Cooking and its row's flag 1 marks it a hobby.

import genesis_prime/platform/store/hobby
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/list
import tools/owned_test

pub fn every_character_has_cooking_test() -> Nil {
  use <- owned_test.run(5000)
  let cooking = HeldTradeskill(tradeskill_id: 2, experience: 0, active: True)
  list.each(
    [
      #([], [cooking], "a new character"),
      #([], [cooking], "an old character with no tradeskill"),
      #(
        [
          HeldTradeskill(tradeskill_id: 16, experience: 450, active: True),
          HeldTradeskill(tradeskill_id: 17, experience: 0, active: False),
        ],
        [cooking],
        "an old character with two",
      ),
      #(
        [HeldTradeskill(tradeskill_id: 2, experience: 60, active: True)],
        [],
        "a character who holds it keeps what it has",
      ),
    ],
    fn(case_) {
      let #(held, expected, why) = case_
      assert hobby.lacked(held:, level: 1) == expected as why
    },
  )
}
