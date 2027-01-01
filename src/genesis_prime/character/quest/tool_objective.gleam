//// The goals a press of a tool button counts: the rows of the `tool_objective` content table
//// the load checks. Each is a visible scripted objective (type 5) that asks the player to use a
//// tool at the units of the reward pane, or to cast it on themself when the goal has no pane,
//// or a type 14 checklist of units the client never offers. A type 5 objective is done only by the server's 0x361 (`QuestObjective.type.5`), and
//// the client counts a unit of the reward pane for an objective of any type (`0x140550c50`), so
//// the server counts the press (`objective.counts`) and puts the button on the tracker
//// (`objective.buttons`, `0x176`, which the tracker draws for a type 5 and for a type 14
//// objective: `QuestObjective.type.5.button`). No client table or code says which goals ask for
//// a tool: each is a row the table states as a server choice, and the spell is the one
//// `tool_link` names.
////
//// ```
//// content.load: ids ─▶ select(ids, tables, elsewhere, press_target) ─▶ Set(id) | refusals
//// press 0x9d ─▶ cast_state.ShortcutCast ─▶ Cast(spell, unit or none) ─▶ objective.counts ─▶ one count
//// ```
////
//// - **A row must be a press the server can see done.** The objective is visible and required,
////   no creature links it, no other script table holds it (`elsewhere`), it has a marker whose
////   WorldLocation2 row exists and no item that casts a spell names it
////   (`objective_action.by_casting_item`). A spell
////   effect may name a type 5 one only when its link is `ByAdvance`: the press then counts and
////   the spell's row adds nothing (`quest_advance`).
//// - **The link is one spell** (`tool_link.link_of`), and its plan agrees with the pane
////   (`press_target`): a goal with a pane takes a spell aimed at a unit the press names, and a
////   goal with none takes a spell cast on the caster, whose press names no unit. The plans are
////   built for the spells `candidate_spells` gives, the goals that break no other rule, so
////   `press_target` is asked of a row only when it breaks none.
//// - **A type 5 pane holds a creature the spell can be pressed at.** The press is refused 89 at a
////   creature outside the cast group, or, with no cast group, at one whose Creature2.flags bit 0
////   is set (`activate.passes_cast_group`). Objective 8366 (quest 5594) is such a row, so it has
////   no tool row; it is a click on that creature (genesis_prime/character/quest/click_objective).
//// - **A checklist's group** lists only creatures the client offers no use of
////   (`place_count.never_offers`), no visit counts it, and it is the spell's cast group.
////
//// The failure points are those of `objective_row`.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_row
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, QuestObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/tool_link
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/target_mechanic
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The table's name in the log and in a refusal.
pub const table = "tool_objective"

/// The QuestObjective ids the table's rows hold, or every row the load refuses. `elsewhere`
/// holds the objectives of the other script tables; `press_target` says whom a press of the
/// spell is cast at by its plan, or why there is none.
pub fn select(
  ids ids: List(Int),
  tables tables: table_store.Tables,
  elsewhere elsewhere: Set(Int),
  press_target press_target: fn(Int) ->
    Result(target_mechanic.PressTarget, String),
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
        press_target:,
      )
    },
  )
}

/// The spells of the goals the client's tables alone leave a tool row for, in Spell4 id
/// order: each objective every place of which breaks no rule of the load but the two that
/// need the content tables (`elsewhere`) and the shortcut plans (`press_target`). The
/// shortcut plans are built for these spells, so a row of the table finds its spell planned.
pub fn candidate_spells(tables tables: table_store.Tables) -> List(Int) {
  dict.to_list(quest_log.listed_objectives(tables:))
  |> list.filter_map(fn(entry) {
    let #(_, places) = entry
    case
      list.all(places, fn(place) {
        let #(quest, index, objective) = place
        {
          objective.kind == objective_kind.Scripted
          || result.is_ok(objective_kind.used_each_group(objective.kind))
        }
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
  press_target press_target: fn(Int) ->
    Result(target_mechanic.PressTarget, String),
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
        objective: listed_objective,
        press_target:,
      )
    broken -> broken
  }
}

/// The rules the client's tables and the other script tables decide: all but the plan of the
/// spell. A type 14 checklist breaks its own in place of those of a scripted objective.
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
  let kind_broken = case objective_kind.used_each_group(listed_objective.kind) {
    Ok(group) ->
      list.flatten([
        objective.unplayed_broken(
          tables:,
          quest_id: quest.id,
          index:,
          objective: listed_objective,
        ),
        checklist_broken(
          tables:,
          link:,
          objective_id: listed_objective.objective_id,
          group: group.value,
        ),
      ])
    Error(Nil) ->
      list.flatten([
        objective.visible_script_broken(
          tables:,
          quest_id: quest.id,
          index:,
          objective: listed_objective,
        ),
        // A goal with no pane takes a spell cast on the caster, which needs no creature.
        case
          listed_objective.reward_pane == 0
          && casts_link_on_caster(tables:, link:)
        {
          True -> []
          False ->
            objective_row.pane_broken(
              tables:,
              objective: listed_objective,
              action: "use the tool",
              wanted: in_cast_group(tables:, link:, creature_id: _),
              missing: "no creature a press of the tool is let through at (the pane and the cast group share no creature, or the spell has no cast group and every creature listed has Creature2.flags bit 0 set and no activate spell named it), so a press at a pane unit is refused 89",
            )
        },
        effect_broken(tables:, link:, quest_id: quest.id, index:),
      ])
  }
  list.flatten([
    kind_broken,
    objective_row.marker_broken(
      tables:,
      objective_id: listed_objective.objective_id,
    ),
    case set.contains(elsewhere, listed_objective.objective_id) {
      True -> ["another script table holds it, so two rules would finish it"]
      False -> []
    },
    link_broken(link:),
    case objective_action.by_casting_item(tables:, quest_id: quest.id, index:) {
      True -> [
        "an item names it, so a cast of the item advances it, not a press of the tool",
      ]
      False -> []
    },
  ])
}

/// What is wrong with a spell effect that names a scripted objective: nothing when the link is
/// the spell whose own row advances it, which the press replaces.
fn effect_broken(
  tables tables: table_store.Tables,
  link link: Result(tool_link.Link, tool_link.Why),
  quest_id quest_id: Int,
  index index: Int,
) -> List(String) {
  let replaced =
    result.map(link, fn(link) { link.rule }) == Ok(tool_link.ByAdvance)
  case !replaced && objective_action.by_effect(tables:, quest_id:, index:) {
    True -> [
      "a spell effect names it and the press of the tool is not that spell's, so a cast advances it",
    ]
    False -> []
  }
}

/// What is wrong with a checklist's group and the link's cast group: a creature of the group
/// the client offers a use of would count by that use, a goal with a place counts by a visit
/// (`place_count`), and a spell whose cast group is another would not be let through at the
/// group's units.
fn checklist_broken(
  tables tables: table_store.Tables,
  link link: Result(tool_link.Link, tool_link.Why),
  objective_id objective_id: Int,
  group group: Int,
) -> List(String) {
  let visited =
    quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
    |> result.map(fn(row) {
      place_count.is_place_counted(tables:, objective: row)
    })
    |> result.unwrap(or: False)
  let name = "TargetGroup " <> int.to_string(group)
  list.flatten([
    case place_count.never_offers(tables:, group:) {
      True -> []
      False -> [
        name
        <> " lists no creature, or one the client offers a use of, so no press of a tool is what counts it",
      ]
    },
    case visited {
      True -> [
        "a unit that stands in a place of its QuestDirection counts it, so a press would count it a second way",
      ]
      False -> []
    },
    // A row with no link is `link_broken`'s to report.
    result.map(link, fn(link) {
      case
        tool_link.cast_group_of(tables:, spell4_id: link.spell4_id) == Ok(group)
      {
        True -> []
        False -> [
          "the cast group of spell "
          <> int.to_string(link.spell4_id)
          <> " is not the group the goal counts, "
          <> name,
        ]
      }
    })
      |> result.unwrap([]),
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

/// Why the plan of the link's spell does not agree with the objective's pane: none, or its
/// words. A goal with a pane takes a spell aimed at a unit, and one with none a spell cast on
/// the caster.
fn aim_broken(
  link link: Result(tool_link.Link, tool_link.Why),
  objective listed_objective: quest_row.Objective,
  press_target press_target: fn(Int) ->
    Result(target_mechanic.PressTarget, String),
) -> List(String) {
  case link {
    Error(tool_link.NoSpellNames)
    | Error(tool_link.SeveralNameNoneMatches)
    | Error(tool_link.SeveralMatch)
    | Error(tool_link.SeveralAdvance) -> []
    Ok(tool_link.Link(spell4_id:, ..)) ->
      case
        press_target(spell4_id),
        tool_link.counted_group(objective: listed_objective)
      {
        Ok(target_mechanic.OnTheCaster), 0 -> []
        Ok(target_mechanic.TakesAUnit), _ -> []
        Ok(target_mechanic.OnTheCaster), _ -> [
          not_aimed(
            spell4_id:,
            why: "it is aimed at the caster, not at a unit the press names",
          ),
        ]
        Error(why), _ -> [not_aimed(spell4_id:, why:)]
      }
  }
}

/// The rule a spell breaks that a press cannot aim at a unit.
fn not_aimed(spell4_id spell4_id: Int, why why: String) -> String {
  "spell "
  <> int.to_string(spell4_id)
  <> " is not one a press can aim at a unit: "
  <> why
}

/// Whether the link's one spell is cast on the caster.
fn casts_link_on_caster(
  tables tables: table_store.Tables,
  link link: Result(tool_link.Link, tool_link.Why),
) -> Bool {
  link
  |> result.map(fn(link) {
    target_mechanic.casts_on_caster(tables:, spell4_id: link.spell4_id)
  })
  |> result.unwrap(False)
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
  list.map(
    [
      "that the link of a tool goal to its spell and one count for each press at a new unit, or for each cast on the caster, are what the quest's own script does: no client table or rule gives either, so the link is the spell whose row advances the goal, else the one spell whose Spell4 description names the quest (the one whose cast group is the goal's group when several do), and the count is a choice of the server",
      "that the server gave a tracker button for a tool goal: no recording shows the 0x176 of one, so the button is a choice of the server",
      "a type 5 tool goal that has no row in the table: one aimed at the caster, one with no spawned unit, one no press could count, and one whose quest several spells or none name finishes when the quest is accepted, or stays open when a spell effect or an item names it",
      "the quests 6916, 4951, 7652, 7668 and 8058, whose tool goals cannot be finished: 6916's button spell advances nothing itself, 4951's spell cannot be planned, and 7652's and 7668's and 8058's spells belong to a unit the player is caught by or builds",
      "the extractor robot of quests 5887 and 5888: the press counts, and no robot comes and no sample is dug up, since the script its spell signals is not in the client",
      "the quests 5825 and 6650, whose rows free nothing while their givers do not stand",
      "the delay of a spell's effect after its go: a press of Spell4 41170 counts at the go, and its Activate comes 1.9 s later, a choice of the server",
      "the zone a spell requires (Spell4Base 23934: zone 1928; 24003: zone 79): the client asks for it at the press and the server does not",
      "a respawned unit, which is the same stand and does not count again",
      "that a pane creature of a tool goal starts in its marker's world: the load has no spawn table to check it, so a row for a marker in a world with no stored spawn loads and keeps the quest from completing",
    ],
    fn(missing) { gap.Entry(area: "Tool objectives", missing:) },
  )
}
