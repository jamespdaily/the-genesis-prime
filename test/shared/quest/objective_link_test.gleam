//// The creatures whose rows link a quest objective (`genesis_prime/shared/quest/objective_link`),
//// as the tables' load derives them, and whether a quest log opens a creature's link.
//// Expected values come from these places.
//// - `Creature2.objective_link`: `questAnimStateId` and `questAnimObjectiveIndex` name a
////   quest and the objective's index in it, and `prerequisiteIdAnimState` names a
////   Prerequisite whose type 43 conditions name more (`Prerequisite.prerequisiteTypeId.43`,
////   `.11` for the nested rows); the client reads both columns the same way.
//// - The client's rows in the fixture (`table_rows -- Creature2 12919 12321 19277`):
////   Creature2 12919 names quest 3741, objective index 0 by its questAnim columns;
////   Creature2 12321 has prerequisiteIdAnimState 12379 (type 43 on quest 3655 index 0);
////   Creature2 19277 has prerequisiteIdAnimState 7341, whose type 11 condition names
////   Prerequisite 7340 (type 43 on quest 4975 index 0).
//// - A row that names the same objective by both columns, or two rows that name one
////   objective, are the cases the table has no row for, so the test changes rows
////   (`fixture_tables.change`), each change named where it is made.
//// - The Exile Mine, Creature2 24251 (`table_rows -- Creature2 24251`, `-- Prerequisite
////   29979`, `-- Quest2 5593 5595`): questAnimStateId 0 and prerequisiteIdAnimState 29979,
////   whose flags are 1, conditions type 6 comparison 2 value 0 on quest 5595 and on quest 5593,
////   and a third of type 0 that ends the row. With flags bit 0 set any kept condition passes
////   (`Prerequisite.flags`); a type 6 condition reads the quest's state with 4 to 7 counted as 0
////   (`Prerequisite.prerequisiteTypeId.6`), so comparison 2 against 0 passes for a quest the log
////   holds in state 1 to 3. The client stores 2 in the unit's word 0x1900 when the prerequisite
////   passes and 1 when it fails (`0x14046c4d0`), and a unit whose word is 1 offers nothing
////   (`0x140479560.anim_state_exit`).

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/spell/activate.{type Link}
import gleam/int
import gleam/list
import shared/player/departures_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

/// The Creature2 ids that link the objective.
fn linked(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> List(Int) {
  list.map(
    objective_link.creatures_linked(tables:, quest_id:, index:),
    fn(creature) { creature.value },
  )
}

pub fn creatures_linked_names_the_creatures_of_each_link_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_objectives(edits: [])
  assert linked(tables:, quest_id: 3741, index: 0) == [12_919]
    as "a questAnim column names its objective"
  assert linked(tables:, quest_id: 3655, index: 0) == [12_321]
    as "a prerequisite column's type 43 condition names its objective"
  assert linked(tables:, quest_id: 4975, index: 0) == [19_277]
    as "a nested prerequisite row's type 43 condition names its objective too"
  assert linked(tables:, quest_id: 1854, index: 0) == []
    as "an objective no creature's row names has no creature"
  assert objective_link.is_linked(tables:, quest_id: 3741, index: 0)
    as "and a linked objective is linked"
  assert !objective_link.is_linked(tables:, quest_id: 1854, index: 0)
    as "an unlinked one is not"
}

pub fn a_creature_naming_an_objective_twice_and_two_creatures_naming_it_are_listed_once_each_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 12321 also names quest 3655 index 0 by its questAnim columns, beside its
  // prerequisite column (so `links` holds the pair twice), and Creature2 12919 is changed
  // from quest 3741 to name quest 3655 index 0 as well.
  let rows = {
    let changed =
      fixture_tables.change(
        rows: fixture_tables.rows(),
        table: "Creature2",
        id: 12_321,
        with: [
          #("questAnimStateId", Integer(3655)),
          #("questAnimObjectiveIndex", Integer(0)),
        ],
      )
    let assert Ok(changed) = changed as "the fixture holds Creature2 12321"
    let again =
      fixture_tables.change(
        rows: changed,
        table: "Creature2",
        id: 12_919,
        with: [
          #("questAnimStateId", Integer(3655)),
          #("questAnimObjectiveIndex", Integer(0)),
        ],
      )
    let assert Ok(again) = again as "the fixture holds Creature2 12919"
    again
  }
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  assert linked(tables:, quest_id: 3655, index: 0) == [12_321, 12_919]
    as "each creature is listed once, in Creature2 id order"
  assert linked(tables:, quest_id: 3741, index: 0) == []
    as "and the objective Creature2 12919 no longer names has none"
}

// ---- whether a quest log opens the Exile Mine's link ----

/// Creature2 24251, the Exile Mine.
const the_exile_mine = 24_251

/// The two quests Prerequisite 29979 reads the state of.
const mine_quest_first = 5595

const mine_quest_second = 5593

/// The Exile Mine's link for a player whose quest log holds these rows, as the rule that
/// reads it gives it.
fn mine_link(rows rows: List(QuestRow)) -> Link {
  departures_support.link_of(
    quests: quest_support.view_of(rows:),
    creature_id: the_exile_mine,
  )
}

pub fn an_anim_prerequisite_on_quest_state_opens_the_link_for_a_completed_quest_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5593 is Completed (state 3, not 0) and quest 5595 is not in the log: slot 1 of
  // Prerequisite 29979 passes, so under flags 1 the prerequisite passes and the client's
  // word 0x1900 is 2 (`0x14046c4d0`).
  assert mine_link(rows: [
      quest_support.completed(quest_id: mine_quest_second, at: 1_000_000),
    ])
    == activate.OpenLink
    as "a player who completed quest 5593 is offered the Exile Mine"
}

pub fn an_anim_prerequisite_on_quest_state_opens_the_link_for_an_accepted_quest_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5595 is Accepted with both objectives open (state 1, not 0) and quest 5593 is
  // not in the log: slot 0 of Prerequisite 29979 passes alone, and flags 1 let it decide.
  assert mine_link(rows: [
      quest_support.accepted(quest_id: mine_quest_first, progress: [0, 0]),
    ])
    == activate.OpenLink
    as "a player on quest 5595 is offered the Exile Mine, with quest 5593 never held"
}

pub fn an_anim_prerequisite_on_quest_state_closes_the_link_when_neither_quest_is_met_test() -> Nil {
  use <- owned_test.run(10_000)
  // Neither quest is in the log: both conditions read state 0, comparison 2 against 0
  // fails, so the prerequisite fails, the client's word 0x1900 is 1 (`0x14046c4d0`) and it
  // offers nothing (`0x140479560.anim_state_exit`).
  assert mine_link(rows: []) == activate.ClosedLink
    as "a player with an empty quest log is offered nothing at the Exile Mine"
}

pub fn an_anim_prerequisite_counts_quest_states_four_to_seven_as_unmet_test() -> Nil {
  use <- owned_test.run(10_000)
  // States 4 to 7 (Botched, Mentioned, Abandoned, Ignored) are ones the client holds a
  // quest in without it being in the log, and type 6 counts them as 0
  // (`Prerequisite.prerequisiteTypeId.6`).
  let quest = quest_support.quest_of(id: mine_quest_second)
  list.each([4, 5, 6, 7], fn(state) {
    let rows = [quest_support.known(quest_id: mine_quest_second, state:)]
    assert quest_view.state(view: quest_support.view_of(rows:), quest:) == state
      as { "the log holds quest 5593 in state " <> int.to_string(state) }
    assert mine_link(rows:) == activate.ClosedLink
      as {
        "quest 5593 held only in state "
        <> int.to_string(state)
        <> " reads as 0, so the Exile Mine is closed"
      }
  })
}
