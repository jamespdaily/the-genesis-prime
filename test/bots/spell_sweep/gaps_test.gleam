//// The gap the sweep states reaches the coverage measure: the bot cancels the open cast of a
//// refused release, and `spell_sweep.gaps()` says that whether the client does this is not
//// read, in the registry the section prints (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_registry_lists_the_cancel_after_a_refused_release_as_a_spell_sweep_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Spell sweep" })
  let assert [entry] = entries
    as "one entry of the registry is in the area Spell sweep"
  list.each(["0x801", "refuses the release", "not read"], fn(words) {
    assert string.contains(entry.missing, words)
      as { "the sentence names " <> words <> ": " <> entry.missing }
  })
  assert gaps.breaches(entries: [entry]) == []
    as "the sentence holds no change-log word and the entry is whole"
}
