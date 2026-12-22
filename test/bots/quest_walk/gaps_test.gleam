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
    "82 quests", "5864", "25993", "10541", "73465",
    "no go or miss on its target", "why the press misses is open",
  ])
    as "a gap counts the quests a missed press stops and names two"
  assert says(["278 quests", "dies 3 times", "why it loses is not measured"])
    as "a gap counts the quests whose fight the bot loses"
  assert !says(["no press selects"])
    as "no gap says the Turret creature cannot be selected"
  assert says(["faction 438", "faction 648", "faction 609", "5"])
    as "a gap names the five reputation quests"
  assert gaps.breaches(entries:) == []
    as "each sentence holds no change-log word and each entry is whole"
}
