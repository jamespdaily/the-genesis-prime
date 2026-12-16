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
  assert says(["285", "1402", "name no refusal"])
    as "a gap counts the 285 where the rows name no refusal"
  assert says(["285", "72", "271", "18", "prerequisite is not evaluated"])
    as "a gap counts the 285 behind each prerequisite the rows allow"
  assert says(["285", "50", "quest's 28", "checks the spell before the quest"])
    as "a gap counts the 285 where the rows name the quest's 28 first"
  assert !says(["refuses 28"])
    as "no gap counts a 28 the server gives before a prerequisite of the client's: it answers them in the client's order"
  assert says(["12 yards", "105", "11 items"])
    as "a gap counts the 105 the character's distance of 12 yards gives"
  assert says(["89", "18 items", "cast group"])
    as "a gap counts the 89 the creature outside the spell's target group gives"
  assert says(["180", "earlier in the run", "schematic"])
    as "a gap names the 180 an earlier item's schematic gives"
  assert says(["no target", "684", "316", "245", "119"])
    as "a gap counts the no target answers by what their spells hold"
  assert says(["ground", "position", "91", "1 item whose rows name a quest"])
    as "a gap names the position a ground spell's use carries"
  assert gaps.breaches(entries:) == []
    as "each sentence holds no change-log word and each entry is whole"
}
