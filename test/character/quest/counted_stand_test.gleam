//// A collect slot counts each stand of its creatures once (`genesis_prime/character/quest/
//// objective` `advance`). Expected values come from these places.
//// - QuestObjective 14551, slot 0 of quest 8050: type 32, sixteen uses of the creatures
////   of TargetGroup 5164 and 5165 (Creature2 40114 to 40121).
//// - The world database holds 32 stands of those eight creatures in World 1061:
////   8, 2, 1, 9, 6, 5, 1 and none, in Creature2 order.
//// - A stand is a spawn: its creature that stands again has the same spawn id.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/quest/objective_event
import gleam/dict
import gleam/set
import support/fixture_tables
import support/quest_support
import tools/owned_test

const quest = 8050

const goal = 14_551

/// A use of Creature2 40114 as the unit `unit_id` of the spawn `spawn`.
fn used(unit_id unit_id: Int, spawn spawn: Int) -> objective_event.Event {
  objective_event.Used(
    target: quest_support.unit_of(creature: 40_114),
    checklist_index: 0,
    unit: objective_event.SpawnedUnit(unit_id:, spawn_id: SpawnId(spawn)),
    by_item: False,
  )
}

pub fn a_respawned_body_at_a_counted_stand_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let reused =
    objective_units.reused(
      tables:,
      spawn_counts: dict.from_list([
        #(40_114, 8),
        #(40_115, 2),
        #(40_116, 1),
        #(40_117, 9),
        #(40_118, 6),
        #(40_119, 5),
        #(40_120, 1),
      ]),
      placed_counts: dict.new(),
      touches: [],
      presses: dict.new(),
    )
  assert !set.contains(reused, goal)
    as "32 stands are enough for 16, so no stand counts twice"
  let use_of = fn(log: QuestLog, unit_id, spawn) {
    objective.advance(
      log:,
      tables:,
      event: used(unit_id:, spawn:),
      reused:,
      scripts: objective.no_rows(),
      now_ms: 0,
    )
  }
  let accepted = quest_support.logged(tables:, quest_id: quest, done: [])
  let first = use_of(accepted, 100, 7)
  assert quest_support.progress_of(log: first.log, quest_id: quest) == [1]
    as "the first use of a stand counts"
  let respawned = use_of(first.log, 200, 7)
  assert quest_support.progress_of(log: respawned.log, quest_id: quest) == [1]
    && respawned.effects == []
    as "the unit that stands there again counts nothing, and nothing is told"
  let elsewhere = use_of(respawned.log, 200, 8)
  assert quest_support.progress_of(log: elsewhere.log, quest_id: quest) == [2]
    as "a use of another stand counts"
}
