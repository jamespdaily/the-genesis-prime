//// The gap the row bot states reaches the coverage measure: the turret flow is not played over
//// a real socket, and `tutorial_bot.gaps()` says so in the registry the section prints
//// (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_registry_lists_the_turret_flow_as_a_row_bot_gap_without_a_change_log_word_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  // The registry holds one entry of the area "Row bot": the turret flow, the real clock and the
  // press the bot does not send. `gaps.breaches` is the measure's own check of a sentence: it
  // stops the measure on a blank area, a change-log word or an entry listed twice.
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Row bot" })
  let assert [entry] = entries
    as "one entry of the registry is in the area Row bot"
  list.each(["turret flow", "real", "no press"], fn(words) {
    assert string.contains(entry.missing, words)
      as { "the sentence names " <> words <> ": " <> entry.missing }
  })
  assert gaps.breaches(entries: [entry]) == []
    as "the sentence holds no change-log word and the entry is whole"
}
