//// Quest objectives of types 35 and 36 (the spell-use kinds) in the objective rule
//// (`genesis_prime/character/quest/objective`). Expected values come from these places.
//// - `QuestObjective.type.35` and `.type.36`: the client has no rule of its own for
////   them. Their data is a Spell4 id, their progress is only the server's 0x361
////   value, and the spell button is the 0x176 of kind 2 whose press sends 0x9d.
//// - The guesses (marked where the rule states them): a cast counts at the cast's go
////   like a type 11 objective; a kill (35) and a hit (36) are not told apart; a cast
////   counts when aimed at a unit of the reward pane, with pane 0 any unit counts, and
////   a self-aimed cast counts with no target.
////
//// The client's rows in the fixture (`table_rows -- QuestObjective`):
//// - quest 6922: objective 12639 (type 35, Spell4 36075, count 10, pane 3789 of
////   Creature2 32647 and 32648).
//// - quest 6585: objective 10231 (type 36, Spell4 34169, count 10, pane 3353 of
////   Creature2 27856, 27857, 35446, 28641 and 28648).
//// - quest 6334: objective 9698 (type 35, Spell4 30193, count 1, pane 0), then 19136
////   (type 22, flags 164).
//// - quest 8893: objective 15968 (type 36, Spell4 47333, count 15, flags 4, pane 0).
//// - quest 6624: objective 10296 (type 32, count 5), then 10297 (type 36, Spell4
////   34435, count 5, flags 7, pane 10844, a type 11 TargetGroup of five sub-groups).
//// - quest 6975: objective 12855 (type 36, Spell4 69964, count 10, flags 0, pane
////   3926, a type 11 TargetGroup of four sub-groups), then 16245 (type 8).

import genesis_prime/character/quest/objective.{
  CompleteByServer, SendProgress, SendState,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId, Spell4Id}
import genesis_prime/data/world/target_group
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/quest/objective_event.{Cast, Killed, TalkedTo}
import gleam/int
import gleam/list
import gleam/option.{None}
import support/fixture_tables
import support/quest_support
import tools/owned_test

const stranger = 73_464

fn advanced(
  log log: quest_log.QuestLog,
  event event: objective_event.Event,
) -> objective.Advanced {
  quest_support.advanced(tables: fixture_tables.shared(), log:, event:)
}

pub fn cast_at_a_pane_unit_counts_for_kind_35_test() -> Nil {
  use <- owned_test.run(60_000)
  let counted =
    advanced(
      log: quest_support.fresh(quest_id: 6922),
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_647,
        unit_id: 900,
      ),
    )
  assert counted.effects
    == [SendProgress(quest_id: 6922, objective_index: 0, progress: 1)]
    as "QuestObjective.type.35 follows the cast objective: row 12639's Spell4 36075 cast at 32647, a unit of its pane 3789, counts one"
}

pub fn cast_at_a_pane_unit_counts_for_kind_36_test() -> Nil {
  use <- owned_test.run(60_000)
  let counted =
    advanced(
      log: quest_support.fresh(quest_id: 6585),
      event: quest_support.cast_at_unit(
        spell: 34_169,
        creature: 27_856,
        unit_id: 900,
      ),
    )
  assert counted.effects
    == [SendProgress(quest_id: 6585, objective_index: 0, progress: 1)]
    as "QuestObjective.type.36 follows the cast objective: row 10231's Spell4 34169 cast at 27856, a unit of its pane 3353, counts one"
}

pub fn cast_with_pane_zero_counts_any_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let first =
    advanced(
      log: quest_support.log_of(rows: [
        quest_support.accepted(quest_id: 6334, progress: [0, 0]),
      ]),
      event: quest_support.cast_at_unit(
        spell: 30_193,
        creature: stranger,
        unit_id: 900,
      ),
    )
  assert list.contains(
    first.effects,
    SendProgress(quest_id: 6334, objective_index: 0, progress: 1),
  )
    as "row 9698 (type 35, pane 0): a unit of any creature counts"
  assert quest_support.progress_of(log: first.log, quest_id: 6334) == [1, 0]
    as "the first objective is at its count of 1 and the type 22 objective is untouched"
  let other =
    advanced(
      log: quest_support.fresh(quest_id: 8893),
      event: quest_support.cast_at_unit(
        spell: 47_333,
        creature: stranger,
        unit_id: 901,
      ),
    )
  assert other.effects
    == [SendProgress(quest_id: 8893, objective_index: 0, progress: 1)]
    as "row 15968 (type 36, pane 0): a unit of any creature counts"
}

pub fn self_aimed_cast_counts_with_no_target_test() -> Nil {
  use <- owned_test.run(60_000)
  // A spell aimed at the caster (Spell4 36077 of row 12641 is one) makes a cast that names no
  // unit. Row 12641's quest 6941 is not in the fixture: its other objective 12640 kills
  // Creature2 32911, which would make that creature fight in every test over the fixture.
  // Row 12639 stands in: the rule reads only the cast's target, not the spell.
  let counted =
    advanced(
      log: quest_support.fresh(quest_id: 6922),
      event: Cast(spell4_id: Spell4Id(36_075), target: None),
    )
  assert list.contains(
    counted.effects,
    SendProgress(quest_id: 6922, objective_index: 0, progress: 1),
  )
    as "a cast of the objective's spell that names no unit counts one, as a cast aimed at the caster does"
}

pub fn cast_of_another_spell_or_at_a_non_pane_unit_does_not_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let log = quest_support.fresh(quest_id: 6922)
  assert advanced(
      log:,
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_648,
        unit_id: 899,
      ),
    ).effects
    == [SendProgress(quest_id: 6922, objective_index: 0, progress: 1)]
    as "the contrast: the objective's own spell at a unit of pane 3789 counts one, so the casts below count nothing for what they differ in"
  assert advanced(
      log:,
      event: quest_support.cast_at_unit(
        spell: 36_077,
        creature: 32_647,
        unit_id: 900,
      ),
    ).effects
    == []
    as "a cast of a spell the objective does not name counts nothing"
  assert advanced(
      log:,
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: stranger,
        unit_id: 901,
      ),
    ).effects
    == []
    as "a cast of the objective's spell at a unit outside pane 3789 counts nothing"
}

pub fn a_type_11_pane_group_counts_its_leaf_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let log =
    quest_support.log_of(rows: [
      quest_support.active(
        quest_id: 6624,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 0b1,
        progress: [5, 0],
      ),
    ])
  let leaves = target_group.listed_creatures(tables:, group: 10_844)
  assert list.contains(leaves, 30_331) && list.contains(leaves, 31_421)
    as "TargetGroup 10844 (type 11) lists the creatures of its sub-groups 3483 and 3664"
  let first =
    advanced(
      log:,
      event: quest_support.cast_at_unit(
        spell: 34_435,
        creature: 30_331,
        unit_id: 900,
      ),
    )
  assert list.contains(
    first.effects,
    SendProgress(quest_id: 6624, objective_index: 1, progress: 1),
  )
    as "a creature of sub-group 3483 counts one"
  let second =
    advanced(
      log: first.log,
      event: quest_support.cast_at_unit(
        spell: 34_435,
        creature: 31_421,
        unit_id: 901,
      ),
    )
  assert list.contains(
    second.effects,
    SendProgress(quest_id: 6624, objective_index: 1, progress: 2),
  )
    as "a creature of another sub-group, 3664, counts one more"
  assert advanced(
      log:,
      event: quest_support.cast_at_unit(
        spell: 34_435,
        creature: stranger,
        unit_id: 902,
      ),
    ).effects
    == []
    as "a creature no sub-group lists counts nothing"
  let group_leaves = target_group.listed_creatures(tables:, group: 3926)
  assert list.contains(group_leaves, 32_683)
    as "TargetGroup 3926 (type 11) lists 32683 of its sub-group 3927"
  assert list.contains(
    advanced(
      log: quest_support.fresh(quest_id: 6975),
      event: quest_support.cast_at_unit(
        spell: 69_964,
        creature: 32_683,
        unit_id: 903,
      ),
    ).effects,
    SendProgress(quest_id: 6975, objective_index: 0, progress: 1),
  )
    as "row 12855 (type 36, pane 3926): a creature of the pane counts one"
}

/// Quest 6922 after this many casts of its spell, each at a unit of its own.
fn after_casts(count count: Int) -> quest_log.QuestLog {
  int.range(
    from: 1,
    to: count + 1,
    with: quest_support.fresh(quest_id: 6922),
    run: fn(log, number) {
      advanced(
        log:,
        event: quest_support.cast_at_unit(
          spell: 36_075,
          creature: 32_647,
          unit_id: 900 + number,
        ),
      ).log
    },
  )
}

pub fn a_cast_counts_up_to_count_and_no_further_test() -> Nil {
  use <- owned_test.run(60_000)
  let tenth =
    advanced(
      log: after_casts(count: 9),
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_648,
        unit_id: 950,
      ),
    )
  assert tenth.effects
    == [
      SendProgress(quest_id: 6922, objective_index: 0, progress: 10),
      SendState(quest_id: 6922, state: 2),
      CompleteByServer(quest_id: 6922),
    ]
    as "row 12639 has count 10: the tenth cast sets the progress to the count and completes the quest's only objective; no creature receives quest 6922, so the server completes it (`communicator.completed_by_server`)"
  assert advanced(
      log: tenth.log,
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_647,
        unit_id: 960,
      ),
    ).effects
    == []
    as "a cast at an objective that is done counts nothing"
}

pub fn the_cast_press_sends_progress_and_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let first =
    advanced(
      log: quest_support.fresh(quest_id: 6922),
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_647,
        unit_id: 900,
      ),
    )
  assert list.map(objective.frames(effects: first.effects), fn(sent) {
      sent.message_id
    })
    == [0x361]
    as "opcode.0x361: a cast that leaves the objective short of its count of 10 sends the new progress only"
  let tenth =
    advanced(
      log: after_casts(count: 9),
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_648,
        unit_id: 950,
      ),
    )
  let frames: List(Frame) = objective.frames(effects: tenth.effects)
  assert list.map(frames, fn(sent) { sent.message_id }) == [0x361, 0x35c]
    as "opcode.0x361 then opcode.0x35c: the cast that brings the quest's only objective to its count sends the progress, then the state"
}

pub fn a_spell_use_objective_holds_its_spell_as_a_button_test() -> Nil {
  use <- owned_test.run(60_000)
  assert quest_support.buttons_of(
      log: quest_support.fresh(quest_id: 6922),
      tables: fixture_tables.shared(),
    )
    == [#(36_075, 12_639)]
    as "QuestObjective.type.35.button: an open type 35 objective holds its spell as a button, as a type 11 one does"
  assert quest_support.buttons_of(
      log: quest_support.fresh(quest_id: 6585),
      tables: fixture_tables.shared(),
    )
    == [#(34_169, 10_231)]
    as "an open type 36 objective holds its spell as a button"
}

pub fn a_missing_spell4_row_gives_no_button_test() -> Nil {
  use <- owned_test.run(60_000)
  assert quest_support.buttons_of(
      log: quest_support.fresh(quest_id: 6922),
      tables: fixture_tables.shared(),
    )
    == [#(36_075, 12_639)]
    as "row 12639 names Spell4 36075, which has a row, so the button is held"
  use tables <- quest_support.with_objectives(edits: [
    #(12_639, "data", 99_999_999),
  ])
  assert quest_support.buttons_of(
      log: quest_support.fresh(quest_id: 6922),
      tables:,
    )
    == []
    as "0x14039b340 refuses a press of a spell with no Spell4 row (22), so a type 35 objective naming one holds no button"
}

pub fn a_kill_or_a_talk_does_not_count_a_35_36_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  let killed =
    Killed(
      target: quest_support.unit_of(creature: 32_647),
      checklist_index: -1,
      difficulty: Creature2DifficultyId(0),
      hostile: True,
    )
  assert advanced(
      log: quest_support.fresh(quest_id: 6922),
      event: quest_support.cast_at_unit(
        spell: 36_075,
        creature: 32_647,
        unit_id: 900,
      ),
    ).effects
    == [SendProgress(quest_id: 6922, objective_index: 0, progress: 1)]
    as "the contrast: a cast counts one"
  assert advanced(log: quest_support.fresh(quest_id: 6922), event: killed).effects
    == []
    as "the guess: a type 35 objective counts the cast, not a kill of a pane unit"
  assert advanced(
      log: quest_support.fresh(quest_id: 6585),
      event: TalkedTo(
        target: quest_support.unit_of(creature: 27_856),
        checklist_index: 0,
      ),
    ).effects
    == []
    as "a talk counts nothing for a type 36 objective"
}
