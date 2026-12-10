//// What the rule does with a type 32 slot (a virtual item) no creature links, once the slot is
//// in the counted set (`genesis_prime/character/quest/objective`, `counts` and `advance`):
//// a kill of a creature of its reward pane counts, and no other event does. Expected values
//// come from these places.
//// - `0x140550c50` (`QuestObjectiveCountsUnit`): a unit of the objective's reward pane
////   TargetGroup counts for an objective whatever its type (sure). The client counts no
////   virtual item, so the kill as the event that feeds a type 32 slot is the server's marked
////   guess (`QuestObjective.type.32.sources`), as the type 4 objectives are fed
////   (Jim's decision of 2026-12-03, and of 2026-12-06 for this slot).
//// - `QuestObjective.type.4.progress`, `0x1405fb830`, `0x1405fbc40`: the client counts nothing
////   for the objective; a 0x361 sets the progress, the done bit is set when it reaches the
////   count, and the quest is Achieved once every objective without flag 0x20 is done.
////   `0x140553790`: flags 1 and 2 keep an objective closed behind the ones before it.
//// - Quest 3486 (rows of the fixture): objective 4987 (slot 0, type 5, count 1, flags 0) then
////   4485 (slot 1, type 32, count 5, flags 7, virtual item 206, pane 4985 = Creature2 11924 and
////   11925). Creature2 9633 is a creature of no pane of the quest.

import genesis_prime/character/quest/objective.{
  Advanced, SendProgress, SendState,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/objective_event.{Cast, Killed, TalkedTo, Used}
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_tables
import support/quest_support
import tools/owned_test

const crystal_guardian = 11_925

/// The set of counted type 32 objectives these tests plant: objective 4485 alone.
fn counted() -> objective.ScriptRows {
  objective.ScriptRows(
    ..objective.no_rows(),
    virtual_panes: set.from_list([4485]),
  )
}

fn killed(creature creature: Int) -> objective_event.Event {
  Killed(
    target: quest_support.unit_of(creature:),
    checklist_index: -1,
    difficulty: Creature2DifficultyId(0),
    hostile: False,
  )
}

/// Whether the event counts for quest 3486's slot 1 with the counted set holding `rows`.
type CountCase {
  CountCase(
    why: String,
    event: objective_event.Event,
    scripts: objective.ScriptRows,
    counts: Bool,
  )
}

pub fn a_kill_of_a_pane_creature_counts_for_a_type_32_slot_in_the_set_and_no_other_event_or_slot_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let base =
    CountCase(
      why: "a kill of a creature of pane 4985, the slot in the set",
      event: killed(creature: crystal_guardian),
      scripts: counted(),
      counts: True,
    )
  let cases = [
    base,
    CountCase(
      ..base,
      why: "a kill of a creature outside the pane",
      event: killed(creature: 9633),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a kill of a pane creature, the slot not in the set",
      scripts: objective.no_rows(),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a kill of a pane creature, another objective in the set",
      scripts: objective.ScriptRows(
        ..objective.no_rows(),
        virtual_panes: set.from_list([4987]),
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a use of a pane creature",
      event: Used(
        target: quest_support.unit_of(creature: crystal_guardian),
        checklist_index: 0,
        unit: quest_support.unit_ref(unit_id: 11),
        by_item: False,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a cast",
      event: Cast(spell4_id: Spell4Id(24_501), target: None),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a talk to a pane creature",
      event: TalkedTo(
        target: quest_support.unit_of(creature: crystal_guardian),
        checklist_index: 0,
      ),
      counts: False,
    ),
  ]
  list.each(cases, fn(row) {
    assert objective.counts(
        tables:,
        event: row.event,
        quest_id: 3486,
        index: 1,
        objective: quest_support.objective_at(tables:, quest_id: 3486, index: 1),
        scripts: row.scripts,
      )
      == row.counts
      as row.why
  })
}

/// The effects of a kill of a Crystal Guardian on the log, and the log after it.
fn slain(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
) -> objective.Advanced {
  objective.advance(
    log:,
    tables:,
    event: killed(creature: crystal_guardian),
    reused: set.new(),
    scripts: counted(),
    now_ms: 0,
  )
}

pub fn a_type_32_slot_of_count_5_completes_on_the_fifth_kill_and_takes_no_sixth_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // Slot 0 (objective 4987) is done, so the slot after it is open.
  let start = quest_support.logged(tables:, quest_id: 3486, done: [0])
  let #(last, told) =
    list.fold(list.repeat(Nil, 5), #(start, []), fn(so_far, _) {
      let advanced = slain(log: so_far.0, tables:)
      #(advanced.log, list.append(so_far.1, [advanced.effects]))
    })
  assert told
    == [
      [SendProgress(quest_id: 3486, objective_index: 1, progress: 1)],
      [SendProgress(quest_id: 3486, objective_index: 1, progress: 2)],
      [SendProgress(quest_id: 3486, objective_index: 1, progress: 3)],
      [SendProgress(quest_id: 3486, objective_index: 1, progress: 4)],
      [
        SendProgress(quest_id: 3486, objective_index: 1, progress: 5),
        SendState(quest_id: 3486, state: 2),
      ],
    ]
    as "each kill sends one 0x361 and leaves the slot open; the fifth, the count, achieves the quest"
  assert slain(log: last, tables:) == Advanced(log: last, effects: [])
    as "a sixth kill adds nothing to a done slot"
  // The slot's flags 7 keep it closed while the objective before it is open: the kill is lost.
  let closed = quest_support.logged(tables:, quest_id: 3486, done: [])
  assert slain(log: closed, tables:) == Advanced(log: closed, effects: [])
    as "0x140553790: a slot of flags 7 counts nothing while the objective before it is open"
}
