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
  assert says(["285", "681", "name no refusal"])
    as "a gap counts the 285 where the rows name no refusal"
  assert says(["285", "16", "156", "18", "prerequisite is not evaluated"])
    as "a gap counts the 285 behind each prerequisite the rows allow"
  assert says(["285", "49", "quest's 28", "checks the spell before the quest"])
    as "a gap counts the 285 where the rows name the quest's 28 first"
  assert !says(["refuses 28"])
    as "no gap counts a 28 the server gives before a prerequisite of the client's: it answers them in the client's order"
  assert says(["12 yards", "105", "11 items"])
    as "a gap counts the 105 the character's distance of 12 yards gives"
  assert says(["89", "19 items", "cast group"])
    as "a gap counts the 89 the creature outside the spell's target group gives"
  assert says(["180", "earlier in the run", "schematic"])
    as "a gap names the 180 an earlier item's schematic gives"
  assert says(["320", "earlier in the run", "owns the mount", "24 items"])
    as "a gap counts the 320 an earlier item's mount or vanity pet gives"
  assert says(["no target", "1216", "337", "244", "145"])
    as "a gap counts the no target answers by what their spells hold"
  assert says(["ground", "position", "91", "1 item whose rows name a quest"])
    as "a gap names the position a ground spell's use carries"
  assert gaps.breaches(entries:) == []
    as "each sentence holds no change-log word and each entry is whole"
}

/// The gap that counts the "no target" answers says what the sweep now reads of them: the
/// child casts a Proxy row gives (326 give them; the 6 items behind a type 115 gate and
/// the 5 behind a type 71 gate give none), the recipes of the 244
/// GiveSchematic rows, the 145 with no effect row and the 490 with other effects, and that the item
/// is consumed in 1186 and kept in 30. It no longer says the sweep reads no effect, and it leaves
/// open whether retail sends a Proxy's child as its own cast.
pub fn the_gap_text_states_the_gave_counts_and_what_became_of_the_item_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let assert [entry] =
    list.filter(gaps.registry(), fn(entry) {
      entry.area == "Item sweep"
      && string.contains(entry.missing, "answers \"no target\"")
    })
    as "one gap counts the no target answers"
  let text = entry.missing
  list.each(
    [
      "1216",
      "326 gave a child cast",
      "83602",
      "6 items, 61514, 61735, 85543, 86550, 90286 and 91771",
      "prerequisite of type 115, which the server reads for no character",
      "5 items, 85663, 86549, 90291, 91768 and 91964",
      "prerequisite of type 71",
      "244",
      "145",
      "1186 consumed, 30 kept",
      "retail",
    ],
    fn(part) {
      assert string.contains(text, part)
        as { "the gap text names " <> part <> ": " <> text }
    },
  )
  assert string.contains(
    text,
    "type 71 on the caster or the target: whether each gate fails for the bot's character is open",
  )
    as "the open question is stated for the type 71 gates"
  assert list.length(string.split(text, "whether each gate fails")) == 2
    as "the open question is asked once, for the type 71 items, and not for the type 115 items"
  assert string.contains(text, "so no child cast starts for any character")
    as "the type 115 items are stated as a missing rule that holds for every character"
  assert !string.contains(text, "73584") && !string.contains(text, "129 s")
    as "the gap names no item whose Proxy starts and no unmeasured timing"
  assert !string.contains(text, "reads no effect")
    as "the sweep reads the effect now"
}

/// Type 115 is stated as a missing prerequisite rule in the prerequisite gaps, with the six items
/// the sweep counts behind it.
pub fn the_prerequisite_gaps_state_type_115_as_a_missing_rule_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let assert [entry] =
    list.filter(gaps.registry(), fn(entry) {
      entry.area == "Prerequisites"
      && string.contains(entry.missing, "the rule of type 115")
    })
    as "one prerequisite gap states type 115"
  list.each(
    [
      "reads for no character",
      "61514, 61735, 85543, 86550, 90286 and 91771",
      "39856",
      "Spell4 83602, 83566 and 87369",
    ],
    fn(part) {
      assert string.contains(entry.missing, part)
        as { "the gap text names " <> part }
    },
  )
}
