//// The spell a "use a tool" objective is linked to (`genesis_prime/shared/quest/tool_link`): a
//// type 5 objective has no client rule (`QuestObjective.type.5`), so the link is a server choice
//// Jim approved on 2026-12-06. Expected values come from these places.
//// - `Spell4.description` and `Spell4Base.targetGroupIdCastGroup`: the client's rows. A spell
////   names a quest as a token such as "Q5041" (a Q and digits that no letter or digit touches);
////   the objective's reward pane is `QuestObjective.targetGroupIdRewardPane`.
//// - The rule: the spell that names the quest whose cast group is the pane (B, the pane not 0),
////   else the one spell that names the quest (A); the spells of cast objectives
////   (`QuestObjective.type.11.data`) are left out. Two that match the pane equally, or several
////   that name it with none matching, or none, give no link.
//// - The fixture's rows (`table_rows -- Spell4 28447 28479 29062 27684 25450 25306`): quest
////   5041 is named by spell 28447 (Spell4Base 14929, cast group 2049) and spell 28479
////   (Spell4Base 14961, cast group 0); its objective 7367 has the pane 2049. Quest 5257 is named
////   by spell 29062 alone, whose cast group 12687 is not its objective 7722's pane 7595. Quest
////   3915 is named by spell 25306, the spell of its type 11 objective 5197, and by spell 25450.
////   Quest 4975 is named by spell 27684 alone, the spell of its type 11 objective 7082. No spell
////   of the fixture names quest 6591.
//// - A spell that advances a goal names it by its row (`Spell4Effects.effectType.42`: the
////   quest and the slot) and is its link before either rule by name, whatever its description
////   says: rows 166903 (7402 slot 0, Spell4 39619), 93960 (8000 slot 0, 41780), 87410 (6650
////   slot 2, 39690) and 59362 (5825 slot 0, 31748). Rows 76698 (Spell4 36260) and 125282
////   (36713) both advance quest 6916 slot 0.

import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/tool_objective
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/tool_link.{
  ByAdvance, ByCastGroup, ByOnlyName, Link, SeveralAdvance, SeveralMatch,
  SeveralNameNoneMatches,
}
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/spell/shortcut_spell
import gleam/dict
import gleam/int
import gleam/list
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer, Text}
import support/quest_support
import tools/owned_test
import unitest

/// A row to link: the cells changed first (a table, a row id and the cells), the quest and the
/// reward pane of its objective, and what the link is.
type Case {
  Case(
    why: String,
    edits: List(#(String, Int, List(#(String, planted_table.Cell)))),
    quest: Int,
    pane: Int,
    link: Result(tool_link.Link, tool_link.Why),
  )
}

pub fn the_link_of_a_row_is_the_spell_of_its_pane_else_the_only_spell_naming_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(cases(), fn(row) {
    use tables <- fixture_tables.changes(edits: row.edits)
    assert tool_link.link_of(
        tables:,
        quest_id: row.quest,
        index: 0,
        objective: scripted_goal(pane: row.pane),
      )
      == row.link
      as row.why
  })
}

/// A scripted goal with this reward pane: all the link reads of a goal no spell advances.
fn scripted_goal(pane pane: Int) -> quest_row.Objective {
  quest_row.Objective(
    objective_id: 0,
    kind: objective_kind.Scripted,
    flags: 0,
    count: 1,
    data: 0,
    reward_pane: pane,
    checklist: False,
    time_limit_ms: 0,
    marked: True,
  )
}

/// A goal a spell's row advances, and the spell that row belongs to.
type AdvancedCase {
  AdvancedCase(objective: Int, quest: Int, slot: Int, spell4_id: Int)
}

pub fn the_spell_that_advances_a_goal_is_its_button_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(
    [
      AdvancedCase(objective: 13_544, quest: 7402, slot: 0, spell4_id: 39_619),
      AdvancedCase(objective: 14_488, quest: 8000, slot: 0, spell4_id: 41_780),
      AdvancedCase(objective: 13_480, quest: 6650, slot: 2, spell4_id: 39_690),
      AdvancedCase(objective: 8753, quest: 5825, slot: 0, spell4_id: 31_748),
    ],
    fn(row) {
      let objective =
        quest_support.objective_at(
          tables:,
          quest_id: row.quest,
          index: row.slot,
        )
      assert objective.objective_id == row.objective
        as "the slot is the objective the row names"
      assert tool_link.link_of(
          tables:,
          quest_id: row.quest,
          index: row.slot,
          objective:,
        )
        == Ok(Link(spell4_id: row.spell4_id, rule: ByAdvance))
        as {
          "the spell whose row advances goal "
          <> int.to_string(row.objective)
          <> " is its button"
        }
    },
  )
}

pub fn a_goal_two_spells_advance_has_no_button_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert tool_link.link_of(
      tables:,
      quest_id: 6916,
      index: 0,
      objective: quest_support.objective_at(tables:, quest_id: 6916, index: 0),
    )
    == Error(SeveralAdvance)
    as "rows 76698 (Spell4 36260) and 125282 (36713) both advance quest 6916 slot 0, so no one spell is its button, though 36260's cast group is the pane 3848"
}

fn cases() -> List(Case) {
  [
    Case(
      why: "quest 5041 is named by spells 28447 and 28479; the cast group of 28447 is the pane 2049 (B)",
      edits: [],
      quest: 5041,
      pane: 2049,
      link: Ok(Link(spell4_id: 28_447, rule: ByCastGroup)),
    ),
    Case(
      why: "spell 28479 no longer names quest 5041, and 28447, whose cast group is the pane, is the only one that does (B)",
      edits: [
        #("Spell4", 28_479, [
          #("description", Text("A spell that names no quest")),
        ]),
      ],
      quest: 5041,
      pane: 2049,
      link: Ok(Link(spell4_id: 28_447, rule: ByCastGroup)),
    ),
    Case(
      why: "spell 29062 alone names quest 5257 and its cast group 12687 is not the pane 7595 (A)",
      edits: [],
      quest: 5257,
      pane: 7595,
      link: Ok(Link(spell4_id: 29_062, rule: ByOnlyName)),
    ),
    Case(
      why: "spell 25306 is the spell of quest 3915's type 11 objective and is left out, so spell 25450 is the one that names it (A)",
      edits: [],
      quest: 3915,
      pane: 7561,
      link: Ok(Link(spell4_id: 25_450, rule: ByOnlyName)),
    ),
    Case(
      why: "two spells name quest 5041 and neither cast group is the pane 6299",
      edits: [],
      quest: 5041,
      pane: 6299,
      link: Error(SeveralNameNoneMatches),
    ),
    Case(
      why: "pane 0 is no group: spell 28479 has cast group 0, and it does not match; two spells name the quest",
      edits: [],
      quest: 5041,
      pane: 0,
      link: Error(SeveralNameNoneMatches),
    ),
    Case(
      why: "spell 28479 has the cast group 2049 too: two spells match the pane equally",
      edits: [
        #("Spell4Base", 14_961, [#("targetGroupIdCastGroup", Integer(2049))]),
      ],
      quest: 5041,
      pane: 2049,
      link: Error(SeveralMatch),
    ),
    Case(
      why: "a goal with no pane takes a spell cast on the caster: 31895 and 32369 (\"Q5877 and Q5888\", Spell4TargetMechanics 4, targetType 1) name quest 5888, and 31895 is cast on the caster",
      edits: [],
      quest: 5888,
      pane: 0,
      link: Ok(Link(spell4_id: 31_895, rule: ByOnlyName)),
    ),
    Case(
      why: "32369 made a spell cast on the caster too (target mechanic 1): two such spells name quest 5888",
      edits: [
        #("Spell4Base", 18_596, [#("spell4TargetMechanicId", Integer(1))]),
      ],
      quest: 5888,
      pane: 0,
      link: Error(SeveralNameNoneMatches),
    ),
    Case(
      why: "a goal with a pane keeps both spells: neither has the pane 4196 as its cast group",
      edits: [],
      quest: 5888,
      pane: 4196,
      link: Error(SeveralNameNoneMatches),
    ),
    Case(
      why: "no spell of the tables names quest 6591",
      edits: [],
      quest: 6591,
      pane: 6299,
      link: Error(tool_link.NoSpellNames),
    ),
    Case(
      why: "spell 27684, the only spell that names quest 4975, is the spell of its type 11 objective 7082 and is left out",
      edits: [],
      quest: 4975,
      pane: 2311,
      link: Error(tool_link.NoSpellNames),
    ),
    Case(
      why: "a token inside a word is no token: 'SQ5041' and 'Q50412' name nothing, 'Q5041.' does",
      edits: [
        #("Spell4", 28_447, [#("description", Text("Tool SQ5041 and Q50412"))]),
        #("Spell4", 28_479, [#("description", Text("Tool Q5041."))]),
      ],
      quest: 5041,
      pane: 0,
      link: Ok(Link(spell4_id: 28_479, rule: ByOnlyName)),
    ),
  ]
}

/// The objectives the migration lists, each with its quest, the spell it is linked to and the
/// rule that links it (`table_rows -- QuestObjective <id>`, `Spell4`, `Spell4Base`).
fn shipped() -> List(#(Int, Int, Int, tool_link.Rule)) {
  [
    #(7367, 5041, 28_447, ByCastGroup),
    #(7224, 5056, 28_353, ByCastGroup),
    #(7225, 5056, 28_315, ByCastGroup),
    #(7854, 5367, 29_633, ByCastGroup),
    #(7961, 5395, 29_724, ByCastGroup),
    #(9690, 6332, 32_748, ByCastGroup),
    #(7722, 5257, 29_062, ByOnlyName),
    #(8855, 5881, 31_721, ByOnlyName),
    #(8965, 5881, 31_721, ByOnlyName),
    #(8966, 5881, 31_721, ByOnlyName),
    #(8920, 5924, 31_756, ByOnlyName),
    #(10_277, 6616, 34_275, ByOnlyName),
    #(13_777, 7411, 39_937, ByOnlyName),
    #(13_904, 5489, 40_527, ByOnlyName),
    #(13_544, 7402, 39_619, ByAdvance),
    #(14_488, 8000, 41_780, ByAdvance),
    #(13_480, 6650, 39_690, ByAdvance),
    #(8753, 5825, 31_748, ByAdvance),
    #(13_987, 7782, 41_170, ByCastGroup),
    #(9215, 5887, 31_895, ByOnlyName),
    #(9219, 5888, 31_895, ByOnlyName),
  ]
}

/// The spell of the extractor robot (`shipped`), the one tool spell cast on the caster.
const caster_spell = 31_895

/// The spells that name a row's quest besides its link, each one a goal with no pane cannot
/// take: Spell4 32369 ("Q5877 and Q5888", Spell4TargetMechanics 4, targetType 1) takes a unit.
fn also_named(objective_id objective_id: Int) -> List(Int) {
  case objective_id {
    9219 -> [32_369]
    _ -> []
  }
}

pub fn the_link_of_each_shipped_tool_row_is_the_spell_measured_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let listed = quest_log.listed_objectives(tables:)
  list.each(shipped(), fn(row) {
    let #(objective_id, quest_id, spell4_id, rule) = row
    let name = int.to_string(objective_id)
    let assert Ok(places) = dict.get(listed, objective_id)
      as { name <> " is listed by a quest" }
    let assert [#(quest, index, objective)] = places
      as { name <> " is listed by one quest" }
    assert quest.id == quest_id
      as { name <> " is an objective of quest " <> int.to_string(quest_id) }
    let pane = tool_link.counted_group(objective:)
    assert tool_link.link_of(tables:, quest_id:, index:, objective:)
      == Ok(Link(spell4_id:, rule:))
      as { name <> " is linked to spell " <> int.to_string(spell4_id) }
    case rule {
      ByCastGroup -> {
        let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
          as { name <> "'s spell has a Spell4 row" }
        let assert Ok(base) =
          spell4_base.get(
            tables:,
            id: Spell4BaseId(row.spell4_base_id_base_spell),
          )
          as { name <> "'s spell has a Spell4Base row" }
        assert base.target_group_id_cast_group == pane
          as { name <> ": the cast group of the spell is the objective's pane" }
      }
      ByAdvance -> {
        assert list.any(spell4_effects.all(tables), fn(effect) {
          effect.effect_type == 42
          && effect.spell_id == spell4_id
          && effect.data_bits00 == quest_id
          && effect.data_bits01 == index
        })
          as { name <> ": a row of the spell advances the goal" }
      }
      ByOnlyName -> {
        assert tool_link.naming(tables:, quest_id:)
          == [spell4_id, ..also_named(objective_id:)]
          as {
            name
            <> ": the description of spell "
            <> int.to_string(spell4_id)
            <> " names quest "
            <> int.to_string(quest_id)
            <> " and no other spell the goal can take, but a cast objective's, does"
          }
      }
    }
  })
}

/// Whether the spell is planned as one that takes a unit the press names.
fn aimed(
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  spell4_id spell4_id: Int,
) -> Nil {
  let name = int.to_string(spell4_id)
  let assert Ok(planned) = shortcut_spell.planned_of(shortcuts:, spell4_id:)
    as { "spell " <> name <> " is planned" }
  case planned {
    shortcut_spell.Aimed(..) -> Nil
    shortcut_spell.Planned(..) ->
      panic as { "spell " <> name <> " is aimed at the caster, not at a unit" }
    shortcut_spell.NoSpell4Row ->
      panic as { "spell " <> name <> " has no Spell4 row" }
    shortcut_spell.CannotBePlanned(why:) ->
      panic as { "spell " <> name <> " cannot be planned: " <> why }
  }
}

pub fn the_tool_spells_are_planned_aimed_test() -> Nil {
  use <- owned_test.run(60_000)
  let fixture = fixture_tables.shared()
  let linked = tool_objective.candidate_spells(tables: fixture)
  assert list.contains(linked, 28_447)
    as "spell 28447 is the link of quest 5041's objective 7367"
  assert list.contains(linked, 29_062)
    as "spell 29062 is the link of quest 5257's objective 7722"
  assert !list.contains(linked, 28_479)
    as "spell 28479 names quest 5041 but is the link of no tool row"
  assert linked == list.sort(linked, int.compare)
    as "the spells are in Spell4 id order"
  let shortcuts = shortcut_spell.shortcuts(tables: fixture)
  aimed(shortcuts:, spell4_id: 28_447)
  aimed(shortcuts:, spell4_id: 29_062)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let spells =
    list.map(shipped(), fn(row) { row.2 })
    |> list.unique
    |> list.sort(int.compare)
  assert list.length(spells) == 18 as "the 21 rows use 18 spells"
  list.each(spells, fn(spell4_id) {
    case spell4_id == caster_spell {
      // Spell4TargetMechanics 1 has targetType 0, the caster.
      True -> {
        assert shortcut_spell.press_target(shortcuts:, spell4_id:)
          == Ok(target_mechanic.OnTheCaster)
          as "spell 31895 is planned as cast on the caster"
      }
      False -> aimed(shortcuts:, spell4_id:)
    }
  })
  assert list.all(spells, fn(spell4_id) {
    list.contains(tool_objective.candidate_spells(tables:), spell4_id)
  })
    as "the tool spells are among the spells the shortcut plan is built for"
}
