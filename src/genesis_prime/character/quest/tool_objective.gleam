//// The visible scripted objectives that ask the player to use a tool at the units of the
//// objective's reward pane: the rows of the `tool_objective` content table the load checks. A
//// QuestObjective of type 5 is done only by the server's 0x361 (`QuestObjective.type.5`), and the
//// client counts a unit of the objective's reward pane TargetGroup for an objective of any type
//// (`0x140550c50`), so the server counts a press of the tool's spell at a pane unit for a row of
//// this table (`objective.counts`) and puts the tool's button on the tracker (`objective.buttons`,
//// the tracker's button works for a type 5 objective: `0x176`). No client table or code says which
//// type 5 objectives ask for a tool: each is a row the table states as a server choice, and the
//// spell is the one `tool_link` names.
////
//// ```
//// content.load: ids ─▶ select(ids, tables, elsewhere, aimed) ─▶ Set(objective id) | refusals
//// press 0x9d ─▶ cast_state.ShortcutCast ─▶ Cast(spell, unit) ─▶ objective.counts ─▶ one count
//// ```
////
//// - **A row must be a press the server can see done.** The objective is a visible, required
////   script no creature links (`objective.visible_script_broken` is empty in every quest that
////   lists it), no other script table holds it (`elsewhere`), it has a marker whose
////   WorldLocation2 row exists, and no spell effect or item names it (`objective_action.named`):
////   an objective a cast advances stays open until the cast counts, not when a tool is pressed.
////
//// - **The link is one spell** (`tool_link.link_of`) that the shortcut plan takes aimed at a
////   unit the press names (`aimed`): a press of a spell cast at the caster names no unit, so it
////   counts for no unit. The plans are built for the spells `candidate_spells` gives, the
////   objectives that break no other rule, so `aimed` is asked of a row only when it breaks
////   none.
////
//// - **The pane holds a creature the spell can be pressed at.** The press is refused 89 at a
////   creature outside the cast group, or, with no cast group, at one whose Creature2.flags bit 0
////   is set (`activate.passes_cast_group`), so a pane with no creature the cast group lets
////   through could never count. Objective 8366
////   (quest 5594) is such a row, spell 31056 with cast group 0 and one pane creature with
////   flags bit 0 set, so it has no tool row; it is a click on that creature
////   (genesis_prime/character/quest/click_objective).
////
//// The failure points are those of `objective_row`.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_action
import genesis_prime/character/quest/objective_row
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/tool_link
import genesis_prime/shared/spell/activate
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The table's name in the log and in a refusal.
pub const table = "tool_objective"

/// The QuestObjective ids the table's rows hold, or every row the load refuses. `elsewhere`
/// holds the objectives of the other script tables; `aimed` says whether the spell's plan
/// takes a unit the press names, or why not.
pub fn select(
  ids ids: List(Int),
  tables tables: table_store.Tables,
  elsewhere elsewhere: Set(Int),
  aimed aimed: fn(Int) -> Result(Nil, String),
) -> Result(Set(Int), List(Refusal)) {
  objective_row.select(
    table:,
    ids:,
    tables:,
    broken: fn(tables, quest, index, listed_objective) {
      broken_by(
        tables:,
        quest:,
        index:,
        objective: listed_objective,
        elsewhere:,
        aimed:,
      )
    },
  )
}

/// The spells of the type 5 objectives the client's tables alone leave a tool row for, in
/// Spell4 id order: each objective every place of which breaks no rule of the load but the
/// two that need the content tables (`elsewhere`) and the shortcut plans (`aimed`). The
/// shortcut plans are built for these spells, so a row of the table finds its spell planned.
pub fn candidate_spells(tables tables: table_store.Tables) -> List(Int) {
  dict.to_list(quest_log.listed_objectives(tables:))
  |> list.filter_map(fn(entry) {
    let #(_, places) = entry
    case
      list.all(places, fn(place) {
        let #(quest, index, objective) = place
        objective.kind == objective_kind.Scripted
        && tables_broken(
          tables:,
          quest:,
          index:,
          objective:,
          elsewhere: set.new(),
        )
        == []
      })
    {
      False -> Error(Nil)
      True ->
        list.first(places)
        |> result.try(fn(place) {
          let #(quest, index, objective) = place
          tool_link.link_of(tables:, quest_id: quest.id, index:, objective:)
          |> result.map(fn(link) { link.spell4_id })
          |> result.replace_error(Nil)
        })
    }
  })
  |> list.unique
  |> list.sort(int.compare)
}

/// The rules a tool row breaks for the objective at `index` of the quest. The plan of the
/// spell is asked only when no other rule is broken: the plans are built for the spells of
/// the objectives that break none (`candidate_spells`), so a plan the load never built is
/// not a reason to refuse a row that breaks another.
fn broken_by(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  index index: Int,
  objective listed_objective: quest_row.Objective,
  elsewhere elsewhere: Set(Int),
  aimed aimed: fn(Int) -> Result(Nil, String),
) -> List(String) {
  case
    tables_broken(
      tables:,
      quest:,
      index:,
      objective: listed_objective,
      elsewhere:,
    )
  {
    [] ->
      aim_broken(
        link: tool_link.link_of(
          tables:,
          quest_id: quest.id,
          index:,
          objective: listed_objective,
        ),
        aimed:,
      )
    broken -> broken
  }
}

/// The rules the client's tables and the other script tables decide: all but the plan of the
/// spell.
fn tables_broken(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  index index: Int,
  objective listed_objective: quest_row.Objective,
  elsewhere elsewhere: Set(Int),
) -> List(String) {
  let link =
    tool_link.link_of(
      tables:,
      quest_id: quest.id,
      index:,
      objective: listed_objective,
    )
  list.flatten([
    objective.visible_script_broken(
      tables:,
      quest_id: quest.id,
      index:,
      objective: listed_objective,
    ),
    objective_row.marker_broken(
      tables:,
      objective_id: listed_objective.objective_id,
    ),
    case set.contains(elsewhere, listed_objective.objective_id) {
      True -> ["another script table holds it, so two rules would finish it"]
      False -> []
    },
    link_broken(link:),
    objective_row.pane_broken(
      tables:,
      objective: listed_objective,
      action: "use the tool",
      wanted: in_cast_group(tables:, link:, creature_id: _),
      missing: "no creature a press of the tool is let through at (the pane and the cast group share no creature, or the spell has no cast group and every creature listed has Creature2.flags bit 0 set and no activate spell named it), so a press at a pane unit is refused 89",
    ),
    case objective_action.named(tables:, quest_id: quest.id, index:) {
      True -> [
        "a spell effect or an item names it, so a cast advances it, not a press of the tool",
      ]
      False -> []
    },
  ])
}

/// Why the link is no tool: none, or the words of why no one spell is it.
fn link_broken(
  link link: Result(tool_link.Link, tool_link.Why),
) -> List(String) {
  case link {
    Error(tool_link.NoSpellNames) -> [
      "no spell's description names the quest, so no spell is its tool",
    ]
    Error(tool_link.SeveralNameNoneMatches) -> [
      "several spells' descriptions name the quest and none has the reward pane as its cast group, so no one spell is its tool",
    ]
    Error(tool_link.SeveralMatch) -> [
      "more than one spell has the reward pane as its cast group, so no one spell is its tool",
    ]
    Error(tool_link.SeveralAdvance) -> [
      "more than one spell advances it, so no one spell is its tool",
    ]
    Ok(_) -> []
  }
}

/// Why the plan of the link's spell cannot take a unit the press names: none, or its words.
fn aim_broken(
  link link: Result(tool_link.Link, tool_link.Why),
  aimed aimed: fn(Int) -> Result(Nil, String),
) -> List(String) {
  case link {
    Error(tool_link.NoSpellNames)
    | Error(tool_link.SeveralNameNoneMatches)
    | Error(tool_link.SeveralMatch)
    | Error(tool_link.SeveralAdvance) -> []
    Ok(tool_link.Link(spell4_id:, ..)) ->
      case aimed(spell4_id) {
        Ok(Nil) -> []
        Error(why) -> [
          "spell "
          <> int.to_string(spell4_id)
          <> " is not one a press can aim at a unit: "
          <> why,
        ]
      }
  }
}

/// Whether a press of the linked spell at the creature can pass the client's cast-group test
/// (`activate.passes_cast_group`): a member of the cast group, or any creature whose
/// Creature2.flags bit 0 is clear when the spell has no cast group, or a creature one of whose
/// activate columns names the spell (its pick depends on the player, so the load takes it as
/// unread and lets it through). A pane with no link is asked nothing here: the link's own
/// reason says what is wrong.
fn in_cast_group(
  tables tables: table_store.Tables,
  link link: Result(tool_link.Link, tool_link.Why),
  creature_id creature_id: Int,
) -> Bool {
  case link {
    Error(tool_link.NoSpellNames)
    | Error(tool_link.SeveralNameNoneMatches)
    | Error(tool_link.SeveralMatch)
    | Error(tool_link.SeveralAdvance) -> True
    Ok(tool_link.Link(spell4_id:, ..)) ->
      case
        tool_link.cast_group_of(tables:, spell4_id:),
        creature2.get(tables:, id: Creature2Id(creature_id))
      {
        Ok(cast_group_id), Ok(row) ->
          activate.passes_cast_group(
            spell4_id:,
            cast_group_id:,
            creature: activate.creature_of(row:),
            picked: activate.Unread(prerequisite_type: 0),
            in_cast_group: fn(group) {
              list.contains(
                target_group.listed_creatures(tables:, group:),
                creature_id,
              )
            },
          )
          != activate.OutsideCastGroup
        _, _ -> False
      }
  }
}

/// What the load of tool objectives does not check, and what its rows guess.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Tool objectives",
      missing: "that the link of a tool objective to its spell and one count for each press at a new unit are what the quest's own script does: no client table or rule gives either, so the link is the one spell whose Spell4 description names the quest (the one whose cast group is the reward pane when several do) and the count is a choice of the server",
    ),
    gap.Entry(
      area: "Tool objectives",
      missing: "a tool objective that has no row in the table: one aimed at the caster, one with no spawned unit, one no press could count, and one whose quest several spells or none name keep finishing when the quest is accepted",
    ),
    gap.Entry(
      area: "Tool objectives",
      missing: "that a pane creature of a tool objective starts in its marker's world: the load has no spawn table to check it, so a row for a marker in a world with no stored spawn loads and keeps the quest from completing",
    ),
  ]
}
