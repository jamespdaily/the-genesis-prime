//// What the rule does with a tool script, a visible, required, marked type 5 objective of the
//// tool table (`genesis_prime/character/quest/objective`, `script_of`, `counts`, `advance` and
//// `buttons`): the press of its linked spell at a unit of its reward pane counts one, and
//// nothing completes it when the quest is accepted. Expected values come from these places.
//// - `QuestObjective.type.5`, `opcode.0x361`: nothing the client sends completes a type 5
////   objective; the server's 0x361 does, and the client then shows it done.
//// - `QuestObjective.type.5.button`, `0x1403b9fb0`, `opcode.0x176`: the client keeps and draws
////   the tracker button of a type 5 objective, keyed by the spell, kind 2 and the objective's
////   id; it ignores an add it holds and removes only an exact match.
//// - `0x140550c50` (`QuestObjectiveCountsUnit`): a unit of the objective's reward pane
////   TargetGroup counts for an objective whatever its type, and the group test reads the
////   unit's Creature2 id for a type 1 group.
//// - `0x140553790`: flags 1 and 2 keep an objective closed behind the ones before it.
//// - The link of the row to its spell is the server choice of `shared/quest/tool_link`, and
////   that a count of n needs n presses at n different units is the coordinator's decision of
////   2026-12-06 (`counted_already`: a cast objective counts a unit once).
//// - The order of the server's rules is the one `script_of` documents: a spell or an item
////   that names an objective the tool table does not hold, the arrival table, the kill table,
////   the click table, the tool table, the stand-in.
////
//// The client's rows in the fixture (`table_rows -- QuestObjective`, `TargetGroup`, `Quest2`):
//// - quest 5041: objective 7367 (type 5, count 5, flags 4, pane 2049, marker 33227), its only
////   one. TargetGroup 2049 (type 1) lists Creature2 19895, 19897, 19894, 20781, 61852, 61854
////   and 61855. Spell4 28447 names the quest ("Q5041") and its cast group is TargetGroup 2049.
//// - quest 5257: objective 7721 (type 3, count 1, flags 4) and 7722 (type 5, count 1, flags 7,
////   pane 7595 = Creature2 21646). Spell4 29062 names the quest; its cast group 12687 is not
////   the pane.
//// The client's rows of the goals a spell advances and of the checklist a press counts
//// (`test/fixture/client_topics/quest_buttons.tsv`):
//// - quest 7402: objective 13544 (type 5, count 12, flags 0, pane 6776), its only one.
////   TargetGroup 6776 (type 11) names the groups 6773, 4393 and 9111, and 6773 lists
////   Creature2 35889 and 35893. Spell4 39619 is its button, by row 166903, which advances
////   quest 7402 slot 0.
//// - quest 7782: objective 14590 (type 12) and then 13987 (type 14, count 8, flags 7), a
////   checklist of TargetGroup 4906, which lists Creature2 39082 alone. Spell4 41170 names the
////   quest and its cast group is 4906.
//// The spawn counts given to `objective_units.reused` are the test's own.
//// - `0x140611680`: the client counts a unit of a checklist by the bit of its checklist index.
////
//// The client's rows of the extractor robot (`test/fixture/client_topics/extractor_robot.tsv`):
//// - quest 5887: objective 9215 (type 5, count 4, flags 0, no pane), 9218 (type 5, hidden,
////   flags 11) and 8858 (type 32, count 25, flags 5, pane 4196, which lists Creature2 26034).
////   Quest 5888, the Dominion's: 9219, 9220 (flags 3) and 8859. Spell4 31895 ("Q5887 and
////   Q5888") is their button, and it is cast on the caster (Spell4TargetMechanics 1).
////
//// The client's rows of quest 5881 (`table_rows -- Quest2 5881`, not in the fixture): its three
//// objectives 8855, 8965 and 8966 are type 5, count 3, flags 20, panes 3956, 3957 and 3958,
//// and Spell4 31721 names it.

import genesis_prime/character/quest/objective.{
  Add, Advanced, Button, Remove, SendProgress,
}
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/quest_advance
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/objective_advance.{Advance}
import genesis_prime/shared/quest/objective_event.{Cast, Killed}
import genesis_prime/shared/quest/quest_view
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/inbound_support
import support/quest_support
import support/settle_support
import tools/owned_test
import unitest

/// Quest 5041, whose one objective 7367 is a tool row of count 5, linked to Spell4 28447.
const the_quest = 5041

const the_objective = 7367

const the_spell = 28_447

/// Creatures of TargetGroup 2049, quest 5041's pane.
const pane_creatures = [19_895, 19_897, 19_894, 20_781, 61_852]

/// A creature of no pane of these quests.
const a_beast = 73_464

/// The rows of the tool table these tests use: every objective they name.
fn tool_rows(objectives objectives: List(Int)) -> objective.ScriptRows {
  objective.ScriptRows(..objective.no_rows(), tools: set.from_list(objectives))
}

/// The log and effects after the event, with the tool table holding these objectives.
fn advanced(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
  tools tools: List(Int),
) -> objective.Advanced {
  advanced_reusing(log:, tables:, event:, tools:, reused: set.new())
}

/// `advanced` where the objectives in `reused` count a unit again.
fn advanced_reusing(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
  tools tools: List(Int),
  reused reused: set.Set(Int),
) -> objective.Advanced {
  objective.advance(
    log:,
    tables:,
    event:,
    reused:,
    scripts: tool_rows(objectives: tools),
    now_ms: 0,
  )
}

/// Quest 7402's only objective 13544, its button Spell4 39619 and two creatures of its pane.
const served_quest = 7402

const served_goal = 13_544

const served_spell = 39_619

const first_server = 35_889

const second_server = 35_893

/// Quest 7782's checklist 13987 (slot 1), its button Spell4 41170 and the Surface Corruption.
const corruption_quest = 7782

const corruption_goal = 13_987

const cleansing_spell = 41_170

const corruption = 39_082

/// The objectives whose units are too few, with this many spawns of each creature.
fn reused_with(
  tables tables: table_store.Tables,
  stands stands: List(#(Int, Int)),
) -> set.Set(Int) {
  objective_units.reused(
    tables:,
    spawn_counts: dict.from_list(stands),
    placed_counts: dict.new(),
    touches: [],
    presses: dict.new(),
  )
}

/// A press at a Surface Corruption and the mask it leaves.
type BitCase {
  BitCase(why: String, log: quest_log.QuestLog, effects: List(objective.Effect))
}

pub fn a_press_at_a_surface_corruption_sets_its_bit_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let event =
    quest_support.cast_at_bit(
      spell: cleansing_spell,
      creature: corruption,
      unit_id: 1,
      checklist_index: 5,
    )
  let press = fn(log) {
    advanced(log:, tables:, event:, tools: [corruption_goal])
  }
  let open =
    quest_support.logged(tables:, quest_id: corruption_quest, done: [0])
  let first = press(open)
  let assert Ok(relogged) =
    quest_log.from_rows(
      rows: quest_log.rows(log: first.log, now_ms: 0),
      tables:,
    )
    as "the saved rows are ones the client takes"
  list.each(
    [
      BitCase(why: "the first press sets the unit's bit 5", log: open, effects: [
        SendProgress(
          quest_id: corruption_quest,
          objective_index: 1,
          progress: 32,
        ),
      ]),
      BitCase(
        why: "the same unit again sets nothing",
        log: first.log,
        effects: [],
      ),
      BitCase(
        why: "the same unit after a login sets nothing: the mask is saved",
        log: relogged,
        effects: [],
      ),
    ],
    fn(row) {
      assert press(row.log).effects == row.effects as row.why
    },
  )
}

pub fn a_press_counts_a_named_goal_once_and_not_twice_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let log = quest_support.logged(tables:, quest_id: served_quest, done: [])
  let event =
    quest_support.cast_at_unit(
      spell: served_spell,
      creature: first_server,
      unit_id: 1,
    )
  let press = advanced(log:, tables:, event:, tools: [served_goal])
  assert press.effects
    == [SendProgress(quest_id: served_quest, objective_index: 0, progress: 1)]
    as "the press of 39619 at a unit of pane 6776 counts one"
  assert quest_advance.advance(
      log: press.log,
      tables:,
      advances: [
        Advance(quest_id: served_quest, objective_index: 0, amount: 1),
      ],
      with: Some(event),
      scripts: objective.ScriptRows(
        ..objective.no_rows(),
        tools: set.from_list([served_goal]),
      ),
      now_ms: 0,
    )
    == Advanced(log: press.log, effects: [])
    as "row 166903 of the same cast adds nothing: a goal in the tool table is counted by the press"
}

pub fn the_same_unit_counts_once_for_a_tool_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let reused =
    reused_with(tables:, stands: [
      #(first_server, 6),
      #(second_server, 6),
    ])
  let log = quest_support.logged(tables:, quest_id: served_quest, done: [])
  let event =
    quest_support.cast_at_unit(
      spell: served_spell,
      creature: first_server,
      unit_id: 1,
    )
  let first =
    advanced_reusing(log:, tables:, event:, tools: [served_goal], reused:)
  assert advanced_reusing(
      log: first.log,
      tables:,
      event:,
      tools: [served_goal],
      reused:,
    )
    == Advanced(log: first.log, effects: [])
    as "12 units stand for a count of 12, so the unit served once counts nothing again"
}

/// A tool goal, the spawns of its pane's creatures and whether its units are too few.
type SupplyCase {
  SupplyCase(why: String, goal: Int, stands: List(#(Int, Int)), reused: Bool)
}

pub fn a_tool_goal_with_enough_units_is_not_reused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(
    [
      SupplyCase(
        why: "13544 (count 12): 12 spawns of creatures of the groups its pane names",
        goal: served_goal,
        stands: [#(first_server, 11), #(second_server, 1)],
        reused: False,
      ),
      SupplyCase(
        why: "7367 (count 5): 5 spawns of creatures of its pane 2049",
        goal: the_objective,
        stands: [#(19_895, 4), #(19_897, 1)],
        reused: False,
      ),
      SupplyCase(
        why: "13544 with 11 spawns for its 12: a unit counts again",
        goal: served_goal,
        stands: [#(first_server, 10), #(second_server, 1)],
        reused: True,
      ),
    ],
    fn(row) {
      assert set.contains(reused_with(tables:, stands: row.stands), row.goal)
        == row.reused
        as row.why
    },
  )
}

pub fn a_press_outside_the_group_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let log = quest_support.logged(tables:, quest_id: corruption_quest, done: [0])
  assert advanced(
      log:,
      tables:,
      event: quest_support.cast_at_bit(
        spell: cleansing_spell,
        creature: first_server,
        unit_id: 1,
        checklist_index: 5,
      ),
      tools: [corruption_goal],
    )
    == Advanced(log:, effects: [])
    as "Creature2 35889 is not in TargetGroup 4906, and the client refuses the press at it (89)"
}

/// What `script_of` says of the objective at `index` of a quest, over the fixture with these
/// QuestObjective cells edited (objective, column, value).
type ScriptCase {
  ScriptCase(
    why: String,
    quest_id: Int,
    index: Int,
    edits: List(#(Int, String, Int)),
    arrivals: List(Int),
    clicks: List(Int),
    tools: List(Int),
    script: objective.Script,
  )
}

pub fn a_row_in_the_tool_table_is_the_tool_script_and_never_a_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let base =
    ScriptCase(
      why: "a visible, required, marked, unlinked row in the table",
      quest_id: the_quest,
      index: 0,
      edits: [],
      arrivals: [],
      clicks: [],
      tools: [the_objective],
      script: objective.ToolScript,
    )
  let cases = [
    base,
    ScriptCase(
      ..base,
      why: "the same row not in the table is the stand-in",
      tools: [],
      script: objective.StandInOnAccept,
    ),
    ScriptCase(
      ..base,
      why: "a hidden row (flag 0x8) waits for its quest, in the table or not",
      edits: [#(the_objective, "flags", 4 + 8)],
      script: objective.StandInWithQuest,
    ),
    ScriptCase(
      ..base,
      why: "an optional row (flag 0x20) is left alone",
      edits: [#(the_objective, "flags", 4 + 32)],
      script: objective.Optional,
    ),
    ScriptCase(
      ..base,
      why: "a row with no marker waits for its quest",
      edits: [#(the_objective, "worldLocationsIdIndicator00", 0)],
      script: objective.StandInWithQuest,
    ),
    ScriptCase(
      ..base,
      why: "objective 9659 of quest 6296, a row Creature2 27768 links and here made type 5, is its creature's",
      quest_id: 6296,
      index: 1,
      edits: [#(9659, "type", 5), #(9659, "flags", 0)],
      tools: [9659],
      script: objective.UsedByCreature,
    ),
    ScriptCase(
      ..base,
      why: "a row Spell4Effects 89873 names is the cast's",
      quest_id: 3769,
      index: 0,
      script: objective.NamedAction,
    ),
    ScriptCase(
      ..base,
      why: "a tool row a spell advances is the tool's: the load takes one only when the button is that spell",
      quest_id: 3769,
      index: 0,
      tools: [4849],
      script: objective.ToolScript,
    ),
    ScriptCase(
      ..base,
      why: "a row Item2 12448 names is the item's",
      quest_id: 4748,
      index: 0,
      script: objective.NamedAction,
    ),
    ScriptCase(
      ..base,
      why: "a row in the arrival table is a place: the arrival table is read first",
      quest_id: 3667,
      index: 0,
      arrivals: [4770],
      tools: [4770],
      script: objective.PlaceScript,
    ),
    ScriptCase(
      ..base,
      why: "a row in the click table is a click: the click table is read before the tool table",
      clicks: [the_objective],
      script: objective.ClickScript,
    ),
  ]
  list.each(cases, fn(row) {
    use tables <- quest_support.with_objectives(edits: row.edits)
    assert objective.script_of(
        tables:,
        quest_id: row.quest_id,
        index: row.index,
        objective: quest_support.objective_at(
          tables:,
          quest_id: row.quest_id,
          index: row.index,
        ),
        arrival_objectives: set.from_list(row.arrivals),
        scripts: objective.ScriptRows(
          ..tool_rows(objectives: row.tools),
          clicks: set.from_list(row.clicks),
        ),
      )
      == row.script
      as row.why
  })
}

pub fn a_press_at_a_pane_unit_adds_one_count_and_the_last_one_finishes_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // Quest 5041's only objective has count 5: each press at another unit of pane 2049
  // sends the next count (0x361), and the fifth makes the quest Achieved (0x35c).
  let log = quest_support.logged(tables:, quest_id: the_quest, done: [])
  let last =
    list.index_fold(pane_creatures, log, fn(log, creature, index) {
      let press =
        advanced(
          log:,
          tables:,
          event: quest_support.cast_at_unit(
            spell: the_spell,
            creature:,
            unit_id: 100 + index,
          ),
          tools: [the_objective],
        )
      let count = index + 1
      case count {
        5 -> {
          assert press.effects
            == [
              SendProgress(quest_id: the_quest, objective_index: 0, progress: 5),
              ..objective.achieved(tables:, quest_id: the_quest)
            ]
            as "the fifth press is the last: the row is done and the quest Achieved"
        }
        _ -> {
          assert press.effects
            == [
              SendProgress(
                quest_id: the_quest,
                objective_index: 0,
                progress: count,
              ),
            ]
            as "a press before the last adds one count and leaves the quest Accepted"
        }
      }
      press.log
    })
  assert quest_view.objective_done(
    view: quest_log.view(log: last),
    quest: quest_support.quest_of(id: the_quest),
    index: 0,
  )
    as "the objective is done at its count of 5"
  assert quest_log.stored_state(log: last, quest_id: the_quest) == 2
    as "the quest is Achieved"
  // Quest 5257's objective 7722 (count 1, flags 7) is linked to Spell4 29062 by the one
  // description that names the quest, and opens when the talk before it (7721) is done.
  let second = quest_support.logged(tables:, quest_id: 5257, done: [0])
  assert advanced(
      log: second,
      tables:,
      event: quest_support.cast_at_unit(
        spell: 29_062,
        creature: 21_646,
        unit_id: 7,
      ),
      tools: [7722],
    ).effects
    == [
      SendProgress(quest_id: 5257, objective_index: 1, progress: 1),
      ..objective.achieved(tables:, quest_id: 5257)
    ]
    as "a count of 1 is done by the first press"
}

/// A press and the log it is made in.
type PressCase {
  PressCase(why: String, log: quest_log.QuestLog, event: objective_event.Event)
}

pub fn a_press_that_counts_nothing_leaves_the_row_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let open = quest_support.logged(tables:, quest_id: the_quest, done: [])
  let base =
    PressCase(
      why: "the press of the linked spell at a unit of the pane",
      log: open,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
    )
  // The base case counts, so each of the cases below changes one thing and counts nothing.
  assert advanced(log: base.log, tables:, event: base.event, tools: [
      the_objective,
    ]).effects
    == [SendProgress(quest_id: the_quest, objective_index: 0, progress: 1)]
    as base.why
  let cases = [
    PressCase(
      ..base,
      why: "a press of another spell",
      event: quest_support.cast_at_unit(
        spell: 29_062,
        creature: 19_895,
        unit_id: 1,
      ),
    ),
    PressCase(
      ..base,
      why: "a press at a unit of a creature outside the pane",
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: a_beast,
        unit_id: 1,
      ),
    ),
    PressCase(
      ..base,
      why: "a cast with no target: the press of a tool names the unit it is used at",
      event: Cast(spell4_id: Spell4Id(the_spell), target: None),
    ),
    PressCase(
      why: "the row closed behind an earlier objective (flags 7 wait for the talk, objective 7721)",
      log: quest_support.logged(tables:, quest_id: 5257, done: []),
      event: quest_support.cast_at_unit(
        spell: 29_062,
        creature: 21_646,
        unit_id: 1,
      ),
    ),
    PressCase(
      why: "the row already done: no count past its 5",
      log: quest_support.logged(tables:, quest_id: the_quest, done: [0]),
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 2,
      ),
    ),
    PressCase(
      why: "a quest not in the log",
      log: quest_support.logged(tables:, quest_id: 5257, done: [0]),
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
    ),
  ]
  list.each(cases, fn(row) {
    assert advanced(log: row.log, tables:, event: row.event, tools: [
        the_objective,
        7722,
      ])
      == Advanced(log: row.log, effects: [])
      as row.why
  })
  assert advanced(
      log: open,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
      tools: [],
    )
    == Advanced(log: open, effects: [])
    as "a type 5 row not in the tool table counts no press"
}

pub fn the_same_unit_counts_once_and_a_second_unit_counts_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let log = quest_support.logged(tables:, quest_id: the_quest, done: [])
  let first =
    advanced(
      log:,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
      tools: [the_objective],
    )
  assert first.effects
    == [SendProgress(quest_id: the_quest, objective_index: 0, progress: 1)]
    as "the first unit counts one"
  assert advanced(
      log: first.log,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
      tools: [the_objective],
    )
    == Advanced(log: first.log, effects: [])
    as "the same unit counts nothing again: a count of n takes n different units"
  let second =
    advanced(
      log: first.log,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 2,
      ),
      tools: [the_objective],
    )
  assert second.effects
    == [SendProgress(quest_id: the_quest, objective_index: 0, progress: 2)]
    as "another unit, of the same creature, counts again"
  assert advanced(
      log: second.log,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_897,
        unit_id: 1,
      ),
      tools: [the_objective],
    )
    == Advanced(log: second.log, effects: [])
    as "a unit is told apart by its spawn: unit 1 of another creature is the same spawn"
  assert advanced(
      log: second.log,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_897,
        unit_id: 3,
      ),
      tools: [the_objective],
    ).effects
    == [SendProgress(quest_id: the_quest, objective_index: 0, progress: 3)]
    as "a unit of another creature counts again"
}

/// The first creature of the pane that no other pane of the list holds.
fn only_in(
  tables tables: table_store.Tables,
  pane pane: Int,
  others others: List(Int),
) -> Int {
  let elsewhere =
    list.flat_map(others, fn(other) {
      target_group.listed_creatures(tables:, group: other)
    })
  let assert Ok(creature) =
    target_group.listed_creatures(tables:, group: pane)
    |> list.find(fn(creature) { !list.contains(elsewhere, creature) })
    as "the pane lists a creature the other panes do not"
  creature
}

pub fn the_rows_of_one_spell_in_one_quest_count_by_their_own_pane_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Quest 5881's rows 8855, 8965 and 8966 are all linked to Spell4 31721 and told apart by
  // their panes 3956, 3957 and 3958.
  let rows = [8855, 8965, 8966]
  let row_of = fn(index) {
    list.drop(rows, index) |> list.first |> result.unwrap(0)
  }
  let panes = [3956, 3957, 3958]
  list.index_map(panes, fn(pane, index) {
    let others = list.filter(panes, fn(other) { other != pane })
    let creature = only_in(tables:, pane:, others:)
    let log = quest_support.logged(tables:, quest_id: 5881, done: [])
    let press =
      advanced(
        log:,
        tables:,
        event: quest_support.cast_at_unit(
          spell: 31_721,
          creature:,
          unit_id: 500 + index,
        ),
        tools: rows,
      )
    assert press.effects
      == [SendProgress(quest_id: 5881, objective_index: index, progress: 1)]
      as {
        "a press at a unit of pane "
        <> int.to_string(pane)
        <> " counts row "
        <> int.to_string(row_of(index))
        <> " only"
      }
  })
  Nil
}

pub fn the_button_of_an_open_tool_row_is_given_and_taken_back_when_it_is_done_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let button =
    Button(spell4_id: Spell4Id(the_spell), objective_id: the_objective)
  let given = fn(log) {
    objective.buttons(
      log:,
      tables:,
      scripts: tool_rows(objectives: [the_objective]),
    )
  }
  let open = quest_support.logged(tables:, quest_id: the_quest, done: [])
  assert given(open) == set.from_list([button])
    as "an open tool row has the button of its linked spell and its objective id"
  assert objective.button_changes(held: set.new(), now: given(open))
    == [Add(button:)]
    as "the client is told to add it"
  let done = quest_support.logged(tables:, quest_id: the_quest, done: [0])
  assert given(done) == set.new() as "a done row has no button"
  assert objective.button_changes(held: given(open), now: given(done))
    == [Remove(button:)]
    as "the client is told to remove the button it held, as 0x1403b9fb0 removes an exact match"
  assert objective.button_changes(held: given(open), now: given(open)) == []
    as "a button held and still wanted is not sent again"
  let closed = quest_support.logged(tables:, quest_id: 5257, done: [])
  assert objective.buttons(
      log: closed,
      tables:,
      scripts: tool_rows(objectives: [7722]),
    )
    == set.new()
    as "a row closed behind an earlier objective has no button"
  assert objective.buttons(
      log: quest_support.logged(tables:, quest_id: 5257, done: [0]),
      tables:,
      scripts: tool_rows(objectives: [7722]),
    )
    == set.from_list([Button(spell4_id: Spell4Id(29_062), objective_id: 7722)])
    as "the same row once the earlier objective is done"
  assert objective.buttons(
      log: quest_support.log_of(rows: []),
      tables:,
      scripts: tool_rows(objectives: [the_objective]),
    )
    == set.new()
    as "a quest not in the log gives no button"
  assert objective.buttons(log: open, tables:, scripts: objective.no_rows())
    == set.new()
    as "a type 5 row not in the tool table has no button"
}

pub fn a_relogged_player_is_given_the_button_and_the_count_of_a_tool_row_still_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let scripts = tool_rows(objectives: [the_objective])
  let log = quest_support.logged(tables:, quest_id: the_quest, done: [])
  let one =
    advanced(
      log:,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_895,
        unit_id: 1,
      ),
      tools: [the_objective],
    )
  let two =
    advanced(
      log: one.log,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 19_897,
        unit_id: 2,
      ),
      tools: [the_objective],
    )
  // The log is restored from what was saved, as a login does.
  let rows = quest_log.rows(log: two.log, now_ms: 0)
  let assert Ok(relogged) = quest_log.from_rows(rows:, tables:)
    as "the saved rows are ones the client takes"
  assert quest_view.objective_progress(
      view: quest_log.view(log: relogged),
      quest: quest_support.quest_of(id: the_quest),
      index: 0,
    )
    == 2
    as "the count of 2 is kept"
  assert objective.buttons(log: relogged, tables:, scripts:)
    == set.from_list([
      Button(spell4_id: Spell4Id(the_spell), objective_id: the_objective),
    ])
    as "the button of the row still open is given again"
  let third =
    advanced(
      log: relogged,
      tables:,
      event: quest_support.cast_at_unit(
        spell: the_spell,
        creature: 61_852,
        unit_id: 3,
      ),
      tools: [the_objective],
    )
  assert third.effects
    == [SendProgress(quest_id: the_quest, objective_index: 0, progress: 3)]
    as "the next press counts from 2 to 3"
}

/// The button of the extractor robot.
const robot_spell = 31_895

/// A creature of TargetGroup 4196, the pane of the samples of quests 5887 and 5888.
const an_ikthian = 26_034

/// A side of the extractor robot: its quest, the robot goal, the samples and the progress of
/// the three slots after the fourth summon. The Exile's second slot is hidden (flags 11), so
/// it stands in with the quest, once the samples are counted (`0x1405fbc40`); the Dominion's
/// is shown (flags 3) and stands in as soon as the first is done (`0x140553790`).
type Side {
  Side(quest: Int, robot: Int, samples: Int, after_summons: List(Int))
}

const sides = [
  Side(quest: 5887, robot: 9215, samples: 8858, after_summons: [4, 0, 0]),
  Side(quest: 5888, robot: 9219, samples: 8859, after_summons: [4, 4, 0]),
]

/// A cast and whether the objective counts it.
type CountCase {
  CountCase(
    why: String,
    event: objective_event.Event,
    quest: Int,
    objective: Int,
    tools: List(Int),
    counts: Bool,
  )
}

pub fn a_tool_goal_with_no_pane_counts_a_cast_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let base =
    CountCase(
      why: "the cast of Spell4 31895 names no unit and counts for 9215, which has no pane",
      event: Cast(spell4_id: Spell4Id(robot_spell), target: None),
      quest: 5887,
      objective: 9215,
      tools: [9215],
      counts: True,
    )
  let cases = [
    base,
    CountCase(
      ..base,
      why: "the cast of another spell",
      event: Cast(spell4_id: Spell4Id(the_spell), target: None),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "the cast at a unit: a goal with no pane names no unit",
      event: quest_support.cast_at_unit(
        spell: robot_spell,
        creature: an_ikthian,
        unit_id: 1,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "the goal without its tool row",
      tools: [],
      counts: False,
    ),
    CountCase(
      why: "a tool goal with a pane (7367) and no unit",
      event: Cast(spell4_id: Spell4Id(the_spell), target: None),
      quest: the_quest,
      objective: the_objective,
      tools: [the_objective],
      counts: False,
    ),
  ]
  list.each(cases, fn(row) {
    let objective =
      quest_support.objective_at(tables:, quest_id: row.quest, index: 0)
    assert objective.objective_id == row.objective
    assert objective.counts(
        tables:,
        event: row.event,
        quest_id: row.quest,
        index: 0,
        objective:,
        scripts: tool_rows(objectives: row.tools),
      )
      == row.counts
      as row.why
  })
}

pub fn four_summons_finish_the_goal_and_open_the_samples_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  use side <- list.each(sides)
  let rows =
    objective.ScriptRows(
      ..tool_rows(objectives: [side.robot]),
      virtual_panes: set.from_list([side.samples]),
    )
  let step = fn(log, event) {
    let counted =
      objective.advance(
        log:,
        tables:,
        event:,
        reused: set.new(),
        scripts: rows,
        now_ms: 0,
      )
    let settled =
      settle_support.settled(
        log: counted.log,
        tables:,
        items: [],
        place: inbound_support.place(),
        arrivals: set.new(),
        rows:,
        held: set.new(),
      )
    #(settled.log, counted.effects, settled.effects)
  }
  let progress = fn(log) {
    let view = quest_log.view(log:)
    list.map([0, 1, 2], fn(index) {
      quest_view.objective_progress(
        view:,
        quest: quest_support.quest_of(id: side.quest),
        index:,
      )
    })
  }
  let summon = Cast(spell4_id: Spell4Id(robot_spell), target: None)
  let kill =
    Killed(
      target: quest_support.unit_of(creature: an_ikthian),
      checklist_index: -1,
      difficulty: Creature2DifficultyId(1),
      hostile: True,
    )
  let accepted = quest_support.logged(tables:, quest_id: side.quest, done: [])
  let #(log, effects, _) = step(accepted, kill)
  assert effects == [] as "a kill before the robot is summoned counts nothing"
  let log =
    list.fold([1, 2, 3, 4], log, fn(log, count) {
      let #(log, effects, _) = step(log, summon)
      assert effects
        == [
          SendProgress(
            quest_id: side.quest,
            objective_index: 0,
            progress: count,
          ),
        ]
        as { "summon " <> int.to_string(count) <> " of 4 counts one" }
      log
    })
  assert progress(log) == side.after_summons
    as "4 summons finish the goal, and no sample is counted by a summon"
  assert objective.buttons(log:, tables:, scripts: rows) == set.new()
    as "the finished goal has no button"
  let #(log, effects, _) = step(log, summon)
  assert effects == [] as "a fifth summon counts nothing"
  let #(_, effects, _) = step(log, kill)
  assert effects
    == [SendProgress(quest_id: side.quest, objective_index: 2, progress: 1)]
    as "a kill of a listed Ikthian now counts a sample"
}
