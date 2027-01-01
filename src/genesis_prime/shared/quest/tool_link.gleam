//// The spell a tool goal is linked to, the button a press of which counts it: a "use a tool"
//// objective (type 5, `QuestObjective.type.5`) or a type 14 checklist of units the client
//// never offers. The client has no rule for the link: the server gives the button (`0x176`),
//// so the link is a server choice that Jim approved on 2026-12-06, read from the client's
//// rows:
////
//// ```
//// Spell4Effects effectType 42 (quest, slot) ─▶ the spells that advance the goal ─┐
//// Spell4.description  "... Q5041 ..." ─▶ the spells that name the quest ─────────┼▶ link_of
//// Spell4Base.targetGroupIdCastGroup, the group the goal counts ──────────────────┘
//// Spell4TargetMechanics.targetType, for a goal that counts no group ──────────────┘
//// ```
////
//// - **The group a goal counts** (`counted_group`) is a checklist's own TargetGroup, else the
////   objective's reward pane (`QuestObjective.targetGroupIdRewardPane`).
//// - **`ByAdvance`, first**: the one spell with a row that advances the goal on the caster
////   (`objective_action.advancing_spells`). Two such spells are no link.
//// - **A spell names a quest** when its description holds a token of a Q and digits that no
////   letter or digit touches ("Q5041", not "SQ5041" or "Q50412"). The spells of the cast
////   objectives (`QuestObjective.type.11.data`) are left out: they are those objectives' own.
//// - **`ByCastGroup`**: of the spells that name the quest, the one whose cast group
////   (`Spell4Base.targetGroupIdCastGroup`) is the goal's group, the group not 0. The client
////   counts a unit of the reward pane for an objective of any type (`0x140550c50`), and the
////   cast group is the units a spell can be aimed at.
//// - **`ByOnlyName`**: when no spell's cast group is the group, the one spell that names the
////   quest.
//// - **A goal that counts no group** takes a spell cast on the caster (the load of the tool
////   table), so where a spell that names the quest is one, those that are not are left out.
////   Quest 5888 is named by 31895, cast on the caster, and by 32369, which takes a unit.
//// - No link: none names the quest, several name it and none has the group as its cast group,
////   two have it as their cast group, or two spells advance the goal.

import genesis_prime/data/ascii
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/target_mechanic
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string

/// How a spell came to be the link.
pub type Rule {
  /// It is the one spell with a row that advances the goal.
  ByAdvance
  /// Its cast group is the group the goal counts.
  ByCastGroup
  /// It is the one spell that names the quest, of those the goal can take, and its cast group
  /// is not that group.
  ByOnlyName
}

/// The spell an objective is linked to and how.
pub type Link {
  Link(spell4_id: Int, rule: Rule)
}

/// Why an objective has no link.
pub type Why {
  /// No spell's description names the quest.
  NoSpellNames
  /// Several spells name the quest, and none has the goal's group as its cast group.
  SeveralNameNoneMatches
  /// More than one spell has the goal's group as its cast group.
  SeveralMatch
  /// More than one spell advances the goal.
  SeveralAdvance
}

/// The key of the naming spells in the tables' store: for each quest the Spell4 ids whose
/// description names it, in id order, the spells of cast objectives left out.
const naming_key: table_store.DerivedKey(Dict(Int, List(Int))) =
  table_store.DerivedKey("ToolNaming")

/// The naming spells of each quest, as a value the tables' load builds once, under the tables'
/// key. It is built before the shortcut spells, which plan the spells the links name.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: naming_key, build: fn(tables) {
    Ok(named_by(tables:))
  })
}

/// The TargetGroup whose units a tool goal counts, 0 for none.
pub fn counted_group(objective objective: quest_row.Objective) -> Int {
  case objective_kind.used_checklist_group(objective.kind) {
    Ok(group) -> group.value
    Error(Nil) -> objective.reward_pane
  }
}

/// The link of the objective at `index` of the quest, or why it has none.
pub fn link_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Result(Link, Why) {
  case objective_action.advancing_spells(tables:, quest_id:, index:) {
    [spell4_id] -> Ok(Link(spell4_id:, rule: ByAdvance))
    [_, _, ..] -> Error(SeveralAdvance)
    [] -> by_name(tables:, quest_id:, group: counted_group(objective:))
  }
}

/// The link by the spells that name the quest, for a goal that counts this group.
fn by_name(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  group group: Int,
) -> Result(Link, Why) {
  let every_name = naming(tables:, quest_id:)
  let named = case group {
    0 -> on_the_caster_or_all(tables:, spells: every_name)
    _ -> every_name
  }
  let on_the_group = case group {
    0 -> []
    _ ->
      list.filter(named, fn(spell4_id) {
        cast_group_of(tables:, spell4_id:) == Ok(group)
      })
  }
  case on_the_group, named {
    [spell4_id], _ -> Ok(Link(spell4_id:, rule: ByCastGroup))
    [_, _, ..], _ -> Error(SeveralMatch)
    [], [] -> Error(NoSpellNames)
    [], [spell4_id] -> Ok(Link(spell4_id:, rule: ByOnlyName))
    [], [_, _, ..] -> Error(SeveralNameNoneMatches)
  }
}

/// The spells cast on the caster, or all of them where none is, so that the reason for no
/// link, and the load's reading of one spell's plan, say what the names are.
fn on_the_caster_or_all(
  tables tables: table_store.Tables,
  spells spells: List(Int),
) -> List(Int) {
  case
    list.filter(spells, target_mechanic.casts_on_caster(tables:, spell4_id: _))
  {
    [] -> spells
    on_the_caster -> on_the_caster
  }
}

/// The Spell4 ids whose description names the quest, the spells of cast objectives left out,
/// in id order.
pub fn naming(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Int) {
  dict.get(table_store.derived(tables:, key: naming_key), quest_id)
  |> result.unwrap([])
}

/// The cast group of a spell: `Spell4Base.targetGroupIdCastGroup` of its base spell.
pub fn cast_group_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Int, Nil) {
  use spell <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
  use base <- result.map(spell4_base.get(
    tables:,
    id: Spell4BaseId(spell.spell4_base_id_base_spell),
  ))
  base.target_group_id_cast_group
}

fn named_by(tables tables: table_store.Tables) -> Dict(Int, List(Int)) {
  let of_cast_objectives =
    quest_objective.all(tables)
    |> list.filter_map(fn(row) {
      objective_kind.cast_spell(objective_kind.of_row(row))
      |> result.map(fn(spell4_id) { spell4_id.value })
    })
    |> set.from_list
  spell4.all(tables)
  |> list.filter(fn(row) { !set.contains(of_cast_objectives, row.id) })
  |> list.fold(dict.new(), fn(named, row) {
    list.fold(
      list.unique(quest_tokens(text: row.description)),
      named,
      fn(named, quest_id) {
        dict.upsert(named, quest_id, fn(spells) {
          [row.id, ..option.unwrap(spells, [])]
        })
      },
    )
  })
  |> dict.map_values(fn(_, spells) { list.reverse(spells) })
}

/// The quests a text names: each token of a Q and digits that no letter or digit touches,
/// in the order they appear.
pub fn quest_tokens(text text: String) -> List(Int) {
  case string.contains(text, "Q") {
    False -> []
    True -> scan(rest: string.to_graphemes(text), after_word: False, found: [])
  }
}

fn scan(
  rest rest: List(String),
  after_word after_word: Bool,
  found found: List(Int),
) -> List(Int) {
  case rest {
    [] -> list.reverse(found)
    ["Q", ..after] if !after_word -> {
      let #(digits, tail) = list.split_while(after, ascii.is_digit)
      let touched = case tail {
        [next, ..] -> ascii.is_alphanumeric(next)
        [] -> False
      }
      case digits, touched, int.parse(string.concat(digits)) {
        [_, ..], False, Ok(quest_id) ->
          scan(rest: tail, after_word: False, found: [quest_id, ..found])
        _, _, _ -> scan(rest: after, after_word: True, found:)
      }
    }
    [grapheme, ..after] ->
      scan(rest: after, after_word: ascii.is_alphanumeric(grapheme), found:)
  }
}
