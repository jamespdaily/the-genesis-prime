//// The gaps the item sweep states reach the coverage measure: `item_sweep.gaps()` names what the
//// sweep leaves unread, in the registry the section prints (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_gaps_name_class_prerequisites_cooldown_groups_the_type_127_effect_and_the_no_spell_rows_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Item sweep" })
  let says = fn(words: List(String)) {
    list.any(entries, fn(entry) {
      list.all(words, fn(word) { string.contains(entry.missing, word) })
    })
  }
  assert says(["class", "prerequisite", "not evaluated"])
    as "a gap says the class and race prerequisites are not evaluated"
  assert says(["cooldown group"])
    as "a gap names the cooldown groups the bot does not wait out"
  assert says(["type 127", "talent"])
    as "a gap names the type 127 effect of an item's spell"
  assert says(["no Spell4 row", "sends no use"])
    as "a gap names the rows whose spell has no Spell4 row, for which the client sends no use"
  assert says(["285", "not build"])
    as "a gap names the 285 the server answers for a spell it does not build"
  assert says(["ground", "position"])
    as "a gap names the position a ground spell's use carries"
  assert gaps.breaches(entries:) == []
    as "each sentence holds no change-log word and each entry is whole"
}
