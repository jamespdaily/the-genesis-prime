//// The coverage measure's entries for the Work Order objectives, types 31 and 38 of
//// QuestObjective (`dev/tools/coverage/engine`). Expected values come from these places.
//// - `QuestObjective.type.31`: the placeholder slot is the only objective of 260 quests, and the
////   server gives it a type 38 row; 22 of the quests have no derivable row and are refused at
////   accept, so the entry names them. The picks and the held count are marked guesses.
//// - `QuestObjective.type.38`: the row is picked by the place link of the quest's text.

import gleam/int
import gleam/list
import gleam/string
import support/work_order_support as scenario
import tools/coverage/engine
import tools/coverage_support
import tools/owned_test
import unitest

pub fn the_coverage_measure_lists_the_refused_quests_and_the_type_31_38_guesses_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let declared = coverage_support.engine_named("Quest objectives")
  assert engine.handles(engine: declared, type_number: 31)
    as "type 31 is handled: the server gives the slot a type 38 row and the held count counts"
  let assert Ok(slot) =
    list.find(declared.partial, fn(gap) { gap.type_number == 31 })
    as "type 31 has a partial entry"
  assert slot.fact_key == "QuestObjective.type.31"
  list.each(scenario.refused_quests, fn(quest_id) {
    assert string.contains(slot.reason, int.to_string(quest_id))
      as { "the entry names refused quest " <> int.to_string(quest_id) }
  })
  assert string.contains(slot.reason, "lowest row id")
    as "the entry marks the pick among the matching rows as a guess"
  assert string.contains(slot.reason, "count of the row's output item")
    as "and the held count as a guess"
  assert string.contains(slot.reason, "type 31's data")
    as "and that the server does not use the slot's data"
  let assert Ok(rows) =
    list.find(declared.partial, fn(gap) { gap.type_number == 38 })
    as "type 38 has a partial entry"
  assert string.contains(rows.reason, "place link of the quest's text")
    as "the type 38 entry says what picks the row of a slot"
  assert !string.contains(rows.reason, "no table or text picks")
    as "and no longer says nothing picks it"
  coverage_support.assert_gaps_stated(
    declared:,
    gaps: [slot, rows],
    handled: True,
  )
  list.each([slot.reason, rows.reason], fn(reason) {
    list.each(
      [" now ", " yet ", "no longer", "used to", "so far", " still "],
      fn(word) {
        assert !string.contains(reason, word)
          as { "a gap states what is, never when: " <> word }
      },
    )
  })
}
