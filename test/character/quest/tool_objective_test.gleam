//// The tool_objective content table (read by `genesis_prime/root/content/objective_set`) and the
//// load's check of its rows (`genesis_prime/character/quest/tool_objective`): the visible scripted
//// objectives that ask the player to use a tool at the units of the objective's reward pane.
//// Expected values come from these places.
//// - `QuestObjective.type.5`: a type 5 objective is done only by the server's 0x361, and
////   `0x140550c50` counts a unit of the objective's reward pane for an objective of any type, so
////   a press of the tool's spell at a pane unit is the count.
//// - A row must be a press the server can see done: a visible (flag 0x8 clear), required
////   (flag 0x20 clear) type 5 objective that no creature links and no spell effect or item
////   names, that no other script table holds, with a marker row, whose link is one spell
////   (`genesis_prime/shared/quest/tool_link`), planned as one that takes a unit the press names
////   (`shortcut_spell.Aimed`), and whose reward pane and the spell's cast group share a creature
////   (the press is refused 89 at a unit outside the cast group).
//// - The fixture's rows (`table_rows -- QuestObjective 7367 7722 9659 4849`, `Spell4 28447
////   28479 29062`, `Spell4Base 14929 14961`, `TargetGroup 2049 6299 7595 12687`): 7367 (quest
////   5041, type 5, flags 4, count 5, pane 2049) is linked to spell 28447 by its cast group 2049;
////   7722 (quest 5257, flags 7, count 1, pane 7595 that lists Creature2 21646) is linked to
////   spell 29062 alone, whose cast group 12687 lists the same creature; 9659 (quest 6296, type 12)
////   is linked by Creature2 27768; 4849 (quest 3769) is named by Spell4Effects 89873.
//// - Rows of the client's tables outside the fixture (`table_rows -- QuestObjective 7848 7562`):
////   7848 (quest 5360, pane 7608) is the row whose spell can never count; 7562 (quest 5207,
////   count 5) is named by a self-aimed spell and its pane shares no creature with the spell's
////   cast group.
////   8366 (quest 5594, pane 7684) has no tool row: its one pane creature, 39962, has flags bit 0
////   set and the spell 31056 has no cast group, so every press is refused 89.
//// - A goal with no reward pane takes a spell cast on the caster alone: 9215 (quest 5887) and
////   9219 (quest 5888) are type 5, count 4, pane 0, and Spell4 31895 ("Q5887 and Q5888") is
////   cast on the caster (Spell4TargetMechanics 1, targetType 0). Item2 14762 and 14763 name
////   those goals and have itemSpecialId00 0, so a use of one casts nothing.
//// - A row of the migration is a `server_choice`.

import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/root/content/objective_set
import genesis_prime/unit/spell/shortcut_spell
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{type Cell, Integer, Text}
import tools/owned_test
import unitest

/// The objectives the migration lists, in id order.
const tool_ids = [
  7224, 7225, 7367, 7722, 7854, 7961, 8855, 8920, 8965, 8966, 9690, 10_277,
  13_777, 13_904,
]

/// The objectives migration 0200 adds, in id order.
const button_ids = [8753, 13_480, 13_544, 13_987, 14_488]

/// The objectives migration 0206 adds: the extractor robot of quests 5887 and 5888.
const robot_ids = [9215, 9219]

/// What a row of the table does to the load.
type Outcome {
  Accepted
  Refused(saying: String)
}

/// A row to check: the cells changed first (a table, a row id and the cells), the objective
/// named, the objectives another script table holds, what the load does with it and why.
type Case {
  Case(
    why: String,
    edits: List(#(String, Int, List(#(String, Cell)))),
    objective: Int,
    elsewhere: List(Int),
    outcome: Outcome,
  )
}

/// The ids of every objective table the migrated database holds, read from a database of the
/// test's own.
fn migrated() -> #(String, objective_set.Rows) {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    objective_set.rows(db: content_support.connect(database:))
    as "the query ran"
  #(database, rows)
}

/// What `select` makes of the ids, with the real plans of the tables' spells.
fn selected(
  ids ids: List(Int),
  tables tables: table_store.Tables,
  elsewhere elsewhere: List(Int),
) -> Result(set.Set(Int), List(refusal.Refusal)) {
  let shortcuts = shortcut_spell.shortcuts(tables:)
  tool_objective.select(
    ids:,
    tables:,
    elsewhere: set.from_list(elsewhere),
    press_target: fn(spell4_id) {
      shortcut_spell.press_target(shortcuts:, spell4_id:)
      |> result.map_error(shortcut_spell.not_planned_in_words)
    },
  )
}

/// What the load makes of each case, over the fixture with its edits.
fn checked(cases cases: List(Case)) -> Nil {
  list.each(cases, fn(row) {
    use tables <- fixture_tables.changes(edits: row.edits)
    let result =
      selected(ids: [row.objective], tables:, elsewhere: row.elsewhere)
    case row.outcome {
      Accepted -> {
        assert result == Ok(set.from_list([row.objective]))
          as { row.why <> ": the load takes the row" }
      }
      Refused(saying:) -> {
        let assert Error([refusal]) = result
          as { row.why <> ": one refusal for the objective" }
        assert refusal.row == RowId(row.objective)
        assert string.contains(refusal.rule, saying)
          as {
            row.why
            <> ": the rule says "
            <> saying
            <> "; it said "
            <> refusal.rule
          }
      }
    }
  })
}

pub fn the_tool_load_check_refuses_each_row_a_press_could_not_finish_test() -> Nil {
  use <- owned_test.run(60_000)
  checked(cases: cases())
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Quest 5360's objective 7848 (pane 7608) is linked to spell 29581, whose cast group and
  // the pane share no creature: no press at a pane unit could count. Quest 5207's objective
  // 7562 is named by a spell cast at the caster and its pane lists no creature the press is
  // let through at; the plan is asked only of a row no other rule refuses, so the reason is
  // the pane's alone. Quest 5594's objective 8366 (spell 31056, cast group 0) has one pane
  // creature, 39962, whose Creature2.flags bit 0 is set and whose activate spell is another:
  // the client refuses every press at it (89), so the step could never count.
  let expected = [
    #(7848, "share no creature"),
    #(7562, "share no creature"),
    #(8366, "every creature listed has Creature2.flags bit 0 set"),
  ]
  list.each(expected, fn(row) {
    let #(objective, saying) = row
    let name = int.to_string(objective)
    let assert Error([refusal]) =
      selected(ids: [objective], tables:, elsewhere: [])
      as { name <> " is refused" }
    assert string.contains(refusal.rule, saying)
      as {
        name <> ": the rule says " <> saying <> "; it said " <> refusal.rule
      }
    assert !string.contains(refusal.rule, "holds no plan")
      as { name <> ": a row another rule refuses is not blamed on the plan" }
  })
}

fn cases() -> List(Case) {
  let base =
    Case(
      why: "quest 5041's objective 7367 is the use of spell 28447 at the units of group 2049",
      edits: [],
      objective: 7367,
      elsewhere: [],
      outcome: Accepted,
    )
  [
    base,
    Case(
      ..base,
      why: "quest 5257's objective 7722: spell 29062 alone names the quest and its cast group 12687 lists Creature2 21646 of the pane 7595",
      objective: 7722,
    ),
    Case(
      ..base,
      why: "a type 2 row is not a scripted objective",
      edits: [#("QuestObjective", 7367, [#("type", Integer(2))])],
      outcome: Refused("not 5 (a scripted objective)"),
    ),
    Case(
      ..base,
      why: "flag 0x8 hides it",
      edits: [#("QuestObjective", 7367, [#("flags", Integer(4 + 8))])],
      outcome: Refused("flag 0x8 hides it"),
    ),
    Case(
      ..base,
      why: "flag 0x20 makes it optional",
      edits: [#("QuestObjective", 7367, [#("flags", Integer(4 + 0x20))])],
      outcome: Refused("flag 0x20 makes it optional"),
    ),
    Case(
      ..base,
      why: "no marker row, so no creature can stand at it",
      edits: [
        #("QuestObjective", 7367, [#("worldLocationsIdIndicator00", Integer(0))]),
      ],
      outcome: Refused(
        "none of its worldLocationsIdIndicator markers names a WorldLocation2 row",
      ),
    ),
    Case(
      ..base,
      why: "Creature2 27768 links objective 9659, made a type 5 row with the pane of 7367",
      edits: [
        #("QuestObjective", 9659, [
          #("type", Integer(5)),
          #("flags", Integer(0)),
          #("targetGroupIdRewardPane", Integer(2049)),
        ]),
      ],
      objective: 9659,
      outcome: Refused("a creature links it"),
    ),
    Case(
      ..base,
      why: "an arrival, kill, click or held row of the same objective would finish it a second way",
      elsewhere: [7367],
      outcome: Refused("another script table holds it"),
    ),
    Case(
      ..base,
      why: "spell 28479 has the cast group 2049 too: two spells match the pane equally",
      edits: [
        #("Spell4Base", 14_961, [#("targetGroupIdCastGroup", Integer(2049))]),
      ],
      outcome: Refused(
        "more than one spell has the reward pane as its cast group",
      ),
    ),
    Case(
      ..base,
      why: "neither spell that named quest 5041 does now",
      edits: [
        #("Spell4", 28_447, [
          #("description", Text("A spell that names no quest")),
        ]),
        #("Spell4", 28_479, [
          #("description", Text("A spell that names no quest")),
        ]),
      ],
      outcome: Refused("no spell's description names the quest"),
    ),
    Case(
      ..base,
      why: "two spells name quest 5041 and neither cast group is the pane 6299",
      edits: [
        #("QuestObjective", 7367, [#("targetGroupIdRewardPane", Integer(6299))]),
      ],
      outcome: Refused("none has the reward pane as its cast group"),
    ),
    Case(
      ..base,
      why: "spell 28447 is made a spell cast at the caster (target mechanic 2, target type 0)",
      edits: [
        #("Spell4Base", 14_929, [#("spell4TargetMechanicId", Integer(2))]),
      ],
      outcome: Refused(
        "spell 28447 is not one a press can aim at a unit: it is aimed at the caster",
      ),
    ),
    Case(
      ..base,
      why: "spell 28447's Spell4TargetMechanics row is not in the tables, so its plan cannot be built",
      edits: [
        #("Spell4Base", 14_929, [
          #("spell4TargetMechanicId", Integer(4_000_000)),
        ]),
      ],
      outcome: Refused(
        "spell 28447 is not one a press can aim at a unit: its plan is not built: its Spell4TargetMechanics row is not in the tables",
      ),
    ),
    Case(
      ..base,
      why: "the pane 2049 lists no creature of the cast group 12687 of spell 29062",
      edits: [
        #("QuestObjective", 7722, [#("targetGroupIdRewardPane", Integer(2049))]),
      ],
      objective: 7722,
      outcome: Refused("share no creature"),
    ),
    Case(
      ..base,
      why: "pane 0 names no unit",
      edits: [
        #("QuestObjective", 7367, [#("targetGroupIdRewardPane", Integer(0))]),
      ],
      outcome: Refused("has no reward pane"),
    ),
    Case(
      ..base,
      why: "the QuestObjective table has no row 4000000",
      objective: 4_000_000,
      outcome: Refused("QuestObjective table has no row"),
    ),
    Case(
      ..base,
      why: "9215 has no pane and spell 31895 is made one that takes a unit (target mechanic 3, as spell 28447's)",
      edits: [
        #("Spell4Base", 18_193, [#("spell4TargetMechanicId", Integer(3))]),
      ],
      objective: 9215,
      outcome: Refused("has no reward pane"),
    ),
    Case(
      ..base,
      why: "Item2 14762, which names 9215, is given an ItemSpecial, so a use of it casts",
      edits: [#("Item2", 14_762, [#("itemSpecialId00", Integer(4364))])],
      objective: 9215,
      outcome: Refused("an item names it"),
    ),
  ]
}

pub fn the_load_takes_a_goal_with_no_pane_whose_spell_is_cast_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  let base =
    Case(
      why: "quest 5887's objective 9215: Spell4 31895, cast on the caster, and an item that casts nothing names it",
      edits: [],
      objective: 9215,
      elsewhere: [],
      outcome: Accepted,
    )
  checked(cases: [
    base,
    Case(
      ..base,
      why: "quest 5888's objective 9219, the Dominion's",
      objective: 9219,
    ),
  ])
}

pub fn the_load_refuses_a_button_the_player_cannot_press_test() -> Nil {
  use <- owned_test.run(60_000)
  checked(cases: [
    Case(
      why: "7668 slot 4: Spell4 66449, which advances it, is cast on the caster",
      edits: [],
      objective: 14_232,
      elsewhere: [],
      outcome: Refused(
        "spell 66449 is not one a press can aim at a unit: it is aimed at the caster",
      ),
    ),
    Case(
      why: "4951: Spell4 27392, which names the quest, has no plan",
      edits: [],
      objective: 7009,
      elsewhere: [],
      outcome: Refused(
        "spell 27392 is not one a press can aim at a unit: its plan is not built",
      ),
    ),
    Case(
      why: "7782's checklist: Creature2 39082 given an activate spell is one the client offers a use of",
      edits: [
        #("Creature2", 39_082, [#("spell4IdActivate00", Integer(41_170))]),
      ],
      objective: 13_987,
      elsewhere: [],
      outcome: Refused("the client offers a use of"),
    ),
    Case(
      why: "Item2 12448 names objective 6589, given the pane of 7367",
      edits: [
        #("QuestObjective", 6589, [#("targetGroupIdRewardPane", Integer(2049))]),
      ],
      objective: 6589,
      elsewhere: [],
      outcome: Refused("an item names it"),
    ),
  ])
}

pub fn the_load_takes_a_checklist_and_a_goal_a_spell_advances_test() -> Nil {
  use <- owned_test.run(60_000)
  let base =
    Case(
      why: "13544: Spell4 39619, whose row 166903 advances it, is aimed at a unit of its pane",
      edits: [],
      objective: 13_544,
      elsewhere: [],
      outcome: Accepted,
    )
  checked(cases: [
    base,
    Case(
      ..base,
      why: "13987: a checklist of Surface Corruptions, which the client never offers, and Spell4 41170, whose cast group is its group",
      objective: 13_987,
    ),
    Case(
      ..base,
      why: "a spell effect that reaches the area alone names 13544, so no press counts by it",
      edits: [#("Spell4Effects", 166_903, [#("targetFlags", Integer(4))])],
      outcome: Refused("a spell effect names it"),
    ),
    Case(
      ..base,
      why: "a spell effect that reaches the primary target alone names 13544: a press is at a creature, so no quest advances by it",
      edits: [#("Spell4Effects", 166_903, [#("targetFlags", Integer(2))])],
      outcome: Refused("a spell effect names it"),
    ),
    Case(
      ..base,
      why: "13987 given a QuestDirection is counted by a visit too",
      edits: [
        #("QuestObjective", 13_987, [#("questDirectionId", Integer(1))]),
      ],
      objective: 13_987,
      outcome: Refused("would count it a second way"),
    ),
    Case(
      ..base,
      why: "41170's cast group is another group than the checklist's",
      edits: [
        #("Spell4Base", 25_373, [#("targetGroupIdCastGroup", Integer(2049))]),
      ],
      objective: 13_987,
      outcome: Refused("is not the group the goal counts"),
    ),
  ])
}

pub fn every_row_of_the_tool_table_passes_the_load_check_over_the_client_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, rows) = migrated()
  let ids =
    objective_set.ids(rows:, table: tool_objective.table)
    |> list.sort(int.compare)
  assert ids
    == list.sort(list.flatten([tool_ids, button_ids, robot_ids]), int.compare)
    as "the table holds the 14 rows of migration 0067, the 5 of migration 0200 and the 2 of migration 0206"
  let elsewhere =
    list.flat_map(
      [
        arrival_objective.table,
        kill_objective.table,
        click_objective.table,
        held_objective.table,
      ],
      fn(table) { objective_set.ids(rows:, table:) },
    )
  assert selected(ids:, tables: client_tables.shared(), elsewhere:)
    == Ok(set.from_list(ids))
    as "each row is a visible, required, marked goal that no item that casts a spell names and no other table holds, with one spell a press can finish it by, over the client's own rows"
}

pub fn the_tool_migration_seeds_14_server_choice_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, rows) = migrated()
  assert objective_set.ids(rows:, table: tool_objective.table)
    |> list.sort(int.compare)
    |> list.filter(list.contains(tool_ids, _))
    == tool_ids
    as "migration 0067 seeds the 14 rows of quests 5041, 5056, 5367, 5395, 6332, 5257, 5881, 5924, 6616, 7411 and 5489"
  assert content_support.count(
      database:,
      sql: "select count(*) from tool_objective where source = 'server_choice' and source_row is null",
    )
    == 21
    as "each row, of migrations 0067, 0200 and 0206, is the server's choice"
}
