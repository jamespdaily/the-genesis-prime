//// The gaps the quest walker states reach the coverage measure: `quest_walk.gaps()` names
//// what the walker leaves out or stops at, in the registry the section prints
//// (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_gaps_name_the_prerequisite_quests_the_type_33_objective_the_fight_stops_and_the_reputation_quests_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Quest walk" })
  let says = fn(words: List(String)) {
    list.any(entries, fn(entry) {
      list.all(words, fn(word) { string.contains(entry.missing, word) })
    })
  }
  assert says(["Prerequisite row", "1,233", "5,194", "1,236"])
    as "a gap counts the quests a prerequisite leaves out"
  assert says(["type 33", "9097", "9101"])
    as "a gap names the quests that stop at the type 33 objective"
  assert says([
    "0x88c alone", "health 0", "4714", "4713", "20905", "10541", "73465",
    "is open",
  ])
    as "a gap names the corpse the bot presses and the two quests a missed press stops"
  assert says([
    "dies 3 times", "2 of the 43", "3889", "3913", "380 of those 423",
    "is not measured",
  ])
    as "a gap counts the quests whose fight the bot loses and those not walked"
  assert !says(["no press selects"])
    as "no gap says the Turret creature cannot be selected"
  assert says(["faction 438", "faction 648", "faction 609", "5"])
    as "a gap names the five reputation quests"
  assert gaps.breaches(entries:) == []
    as "each sentence holds no change-log word and each entry is whole"
}
