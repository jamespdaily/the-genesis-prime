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
//// - A press (the use of a creature that has an activate spell) counts a slot whose pane's
////   standing creatures are pressed and neither fought nor plants, and which lists none that
////   is (`virtual_pane.presses`), the server's choice (the client names no event for a type 32
////   goal). Quest 6155 goal 9387 (count 12) has the pane 8171, Creature2 27398 "Expedition
////   Supplies" (creation type 8, activate spell 1817).
//// - Quest 7728: goals 14080, 14088 and 14090 (count 10 each) have the panes 5987, 5988 and
////   5989, the Focus, Power and Life Crystals 38425, 38445 and 38446, plants. One broken
////   crystal gives the ten of its goal (bezgelor, from a recording of the retail quest).
//// - Quest 7742: goal 14217 asks 20 fruits of the Prickly Cactus (38681, a plant), one for each.
//// - Quest 3486 (rows of the fixture): objective 4987 (slot 0, type 5, count 1, flags 0) then
////   4485 (slot 1, type 32, count 5, flags 7, virtual item 206, pane 4985 = Creature2 11924 and
////   11925). Creature2 9633 is a creature of no pane of the quest.

import genesis_prime/character/quest/objective.{
  Advanced, CompleteByServer, SendProgress, SendState,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/table/id.{Creature2DifficultyId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/quest/objective_event.{Cast, Killed, TalkedTo, Used}
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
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

const supplies = 27_398

const supplies_quest = 6155

const crystals_quest = 7728

const crystals = [38_425, 38_445, 38_446]

/// The sets the load builds for these tables when `standing` creatures stand.
fn loaded(
  tables tables: table_store.Tables,
  standing standing: List(Int),
) -> objective.ScriptRows {
  let slots =
    virtual_pane.counted(
      tables:,
      standing: set.from_list(standing),
      sets: creature_set.none(),
      touched: set.new(),
    )
  objective.ScriptRows(
    ..objective.no_rows(),
    virtual_panes: virtual_pane.objectives(slots:),
    virtual_presses: virtual_pane.presses(slots:),
  )
}

fn pressed(
  creature creature: Int,
  unit unit: Int,
  by_item by_item: Bool,
) -> objective_event.Event {
  Used(
    target: quest_support.unit_of(creature:),
    checklist_index: -1,
    unit: quest_support.unit_ref(unit_id: unit),
    by_item:,
  )
}

/// The log and the effects after the event on the log, with no unit that counts again.
fn after(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
  scripts scripts: objective.ScriptRows,
) -> objective.Advanced {
  objective.advance(
    log:,
    tables:,
    event:,
    reused: set.new(),
    scripts:,
    now_ms: 0,
  )
}

/// The progress messages a press of the unit writes for quest 6155, or for `quest_id`.
fn press_of(
  tables tables: table_store.Tables,
  standing standing: List(Int),
  creature creature: Int,
  by_item by_item: Bool,
) -> List(objective.Effect) {
  after(
    log: quest_support.logged(tables:, quest_id: supplies_quest, done: []),
    tables:,
    event: pressed(creature:, unit: 11, by_item:),
    scripts: loaded(tables:, standing:),
  ).effects
}

const one_counted = [
  SendProgress(quest_id: supplies_quest, objective_index: 0, progress: 1),
  objective.ReleaseUnit(unit_id: 11),
]

pub fn a_press_of_a_goals_creature_counts_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == one_counted
    as "one press counts one, and the supply goes out of sight"
}

pub fn a_press_of_another_creature_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let standing = [supplies, crystal_guardian]
  assert press_of(tables:, standing:, creature: supplies, by_item: False)
    == one_counted
    as "the goal's own creature counts"
  assert press_of(
      tables:,
      standing:,
      creature: crystal_guardian,
      by_item: False,
    )
    == []
    as "a creature outside the pane does not"
}

pub fn an_item_used_on_the_creature_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == one_counted
    as "the press counts"
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: True,
    )
    == []
    as "a use by an item does not"
}

pub fn a_kill_counts_a_goal_whose_creatures_are_fought_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scripts = loaded(tables:, standing: [crystal_guardian])
  // Slot 0 (objective 4987) is done, so the slot after it is open.
  let log = quest_support.logged(tables:, quest_id: 3486, done: [0])
  assert after(
      log:,
      tables:,
      event: killed(creature: crystal_guardian),
      scripts:,
    ).effects
    == [SendProgress(quest_id: 3486, objective_index: 1, progress: 1)]
    as "a kill of the fought creature counts one"
  assert after(
      log:,
      tables:,
      event: pressed(creature: crystal_guardian, unit: 11, by_item: False),
      scripts:,
    ).effects
    == []
    as "and its use counts nothing"
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == one_counted
    as "where the pane's creatures are pressed the press counts"
}

pub fn a_pane_with_a_fought_and_a_pressed_creature_counts_the_kill_only_test() -> Nil {
  use <- owned_test.run(60_000)
  assert press_of(
      tables: character_tables.shared(),
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == one_counted
    as "a pane of pressed creatures alone counts the press"
  // Pane 8171 holds the supplies and, edited, the Crystal Guardian, which the server fights.
  use tables <- fixture_tables.changed("TargetGroup", 8171, [
    #("data1", Integer(crystal_guardian)),
  ])
  let both = [supplies, crystal_guardian]
  list.each([both, [supplies]], fn(standing) {
    assert press_of(tables:, standing:, creature: supplies, by_item: False)
      == []
      as "a pane that lists a fought creature counts no press, whether it stands or not"
  })
  assert after(
      log: quest_support.logged(tables:, quest_id: supplies_quest, done: []),
      tables:,
      event: killed(creature: crystal_guardian),
      scripts: loaded(tables:, standing: both),
    ).effects
    == [
      SendProgress(quest_id: supplies_quest, objective_index: 0, progress: 1),
    ]
    as "and the kill counts one"
}

pub fn a_creature_with_no_press_and_no_fight_still_stops_its_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  assert class_of_supplies(tables: character_tables.shared())
    == Ok(virtual_pane.CountedByPress)
    as "a creature with an activate spell is pressed"
  use tables <- fixture_tables.changed("Creature2", supplies, [
    #("spell4IdActivate00", Integer(0)),
  ])
  assert class_of_supplies(tables:)
    == Ok(virtual_pane.Stopped(virtual_pane.NotFought))
    as "with none it stops the goal"
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == []
}

pub fn a_goal_a_cast_advances_is_not_counted_by_the_press_test() -> Nil {
  use <- owned_test.run(60_000)
  assert class_of_supplies(tables: character_tables.shared())
    == Ok(virtual_pane.CountedByPress)
    as "the goal is pressed"
  // Spell4Effects 89873, a QuestAdvanceObjective row, edited to advance the goal.
  use tables <- fixture_tables.changed("Spell4Effects", 89_873, [
    #("dataBits00", Integer(supplies_quest)),
    #("dataBits01", Integer(0)),
  ])
  assert class_of_supplies(tables:)
    == Ok(virtual_pane.Stopped(virtual_pane.NamedByCast))
  assert press_of(
      tables:,
      standing: [supplies],
      creature: supplies,
      by_item: False,
    )
    == []
    as "the cast counts it, so the press does not"
}

/// The class of quest 6155's goal when the supplies stand.
fn class_of_supplies(
  tables tables: table_store.Tables,
) -> Result(virtual_pane.Class, Nil) {
  virtual_pane.counted(
    tables:,
    standing: set.from_list([supplies]),
    sets: creature_set.none(),
    touched: set.new(),
  )
  |> list.find(fn(slot) { slot.quest_id == supplies_quest })
  |> result.map(fn(slot) { slot.class })
}

pub fn a_full_goal_takes_no_more_presses_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scripts = loaded(tables:, standing: [supplies])
  let start = quest_support.logged(tables:, quest_id: supplies_quest, done: [])
  let #(last, told) =
    list.fold(
      [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
      #(start, []),
      fn(so_far, unit) {
        let advanced =
          after(
            log: so_far.0,
            tables:,
            event: pressed(creature: supplies, unit:, by_item: False),
            scripts:,
          )
        #(advanced.log, list.append(so_far.1, advanced.effects))
      },
    )
  assert list.filter(told, fn(effect) {
      effect == SendState(quest_id: supplies_quest, state: 2)
    })
    == [SendState(quest_id: supplies_quest, state: 2)]
    as "the twelfth press makes the quest Achieved"
  assert after(
      log: last,
      tables:,
      event: pressed(creature: supplies, unit: 13, by_item: False),
      scripts:,
    )
    == Advanced(log: last, effects: [])
    as "a thirteenth counts nothing"
}

pub fn a_press_goal_with_enough_stands_is_not_reused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let slots =
    virtual_pane.counted(
      tables:,
      standing: set.from_list([supplies]),
      sets: creature_set.none(),
      touched: set.new(),
    )
  let supplied = fn(stands) {
    virtual_pane.supplied_presses(
      tables:,
      slots:,
      spawn_counts: dict.from_list([#(supplies, stands)]),
      sets: creature_set.none(),
    )
  }
  assert set.contains(supplied(21), 9387)
    as "21 supplies for a count of 12: each counts once"
  assert set.contains(supplied(12), 9387) as "12 are enough"
  assert !set.contains(supplied(11), 9387)
    as "11 are too few, so a supply counts again"
  // Pane 8171 edited to list a second creature that no player presses and the server does not
  // fight: Creature2 11925 made creation type 8.
  use tables <- fixture_tables.changes(edits: [
    #("TargetGroup", 8171, [#("data1", Integer(crystal_guardian))]),
    #("Creature2", crystal_guardian, [#("CreationTypeEnum", Integer(8))]),
  ])
  let slots =
    virtual_pane.counted(
      tables:,
      standing: set.from_list([supplies, crystal_guardian]),
      sets: creature_set.none(),
      touched: set.new(),
    )
  assert !set.contains(
    virtual_pane.supplied_presses(
      tables:,
      slots:,
      spawn_counts: dict.from_list([#(supplies, 5), #(crystal_guardian, 50)]),
      sets: creature_set.none(),
    ),
    9387,
  )
    as "only the stands a player presses supply the count"
}

pub fn one_crystal_gives_ten_fragments_of_its_own_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scripts = loaded(tables:, standing: crystals)
  let log = quest_support.logged(tables:, quest_id: crystals_quest, done: [])
  let #(_, told) =
    list.fold(crystals, #(log, []), fn(so_far, creature) {
      let advanced =
        after(log: so_far.0, tables:, event: killed(creature:), scripts:)
      #(advanced.log, list.append(so_far.1, [advanced.effects]))
    })
  assert told
    == [
      [SendProgress(quest_id: crystals_quest, objective_index: 0, progress: 10)],
      [SendProgress(quest_id: crystals_quest, objective_index: 1, progress: 10)],
      [
        SendProgress(quest_id: crystals_quest, objective_index: 2, progress: 10),
        SendState(quest_id: crystals_quest, state: 2),
        CompleteByServer(quest_id: crystals_quest),
      ],
    ]
    as "one broken crystal gives the ten of its own goal"
  let cactus = 38_681
  assert after(
      log: quest_support.logged(tables:, quest_id: 7742, done: []),
      tables:,
      event: killed(creature: cactus),
      scripts: loaded(tables:, standing: [cactus, 38_682]),
    ).effects
    == [SendProgress(quest_id: 7742, objective_index: 0, progress: 1)]
    as "a broken plant that is no crystal gives one"
}
