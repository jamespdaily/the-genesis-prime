//// What the quests ask of creatures: each objective that names some, with its
//// markers, and the people who give, receive or are talked to. The kill and click
//// tables' rows say which type 5 objectives are kills and clicks (`content`).

import genesis_prime/character/quest/objective_units
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, QuestObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/pane_checklist
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// How an objective counts its creatures.
pub type Ask {
  /// A kill: any one of its creatures, attackable by the quest's side.
  Kill
  /// A checklist of this many different units.
  Checklist(count: Int)
  /// A talk with one creature (type 3).
  Talk
  /// Any other: one of its creatures.
  Use
}

/// One objective of a quest that names creatures.
pub type Asked {
  Asked(
    quest_id: Int,
    objective_id: Int,
    ask: Ask,
    creatures: List(Int),
    /// The WorldLocation2 rows of its markers.
    markers: List(Int),
  )
}

/// Every objective of every quest that names creatures. `kills` and `clicks` are the
/// rows of the kill and click tables.
pub fn asked(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
  clicks clicks: Set(Int),
) -> List(Asked) {
  list.filter_map(quest2.all(tables), fn(row) {
    quest_row.quest_of(tables:, id: row.id)
  })
  |> list.flat_map(fn(quest) {
    list.index_map(quest.objectives, fn(objective, index) {
      #(objective, index)
    })
    |> list.filter_map(fn(entry) {
      let #(objective, index) = entry
      use #(ask, creatures) <- result.try(
        wanted(tables, kills, clicks, quest.id, index, objective)
        |> option.to_result(Nil),
      )
      use found <- result.map(quest_objective.get(
        tables:,
        id: QuestObjectiveId(objective.objective_id),
      ))
      Asked(
        quest_id: quest.id,
        objective_id: objective.objective_id,
        ask:,
        creatures: list.unique(creatures),
        markers: quest_row.marker_ids(objective: found),
      )
    })
  })
}

/// The creatures an objective names and how it counts them, `None` for one that
/// names none.
fn wanted(
  tables: table_store.Tables,
  kills: Set(Int),
  clicks: Set(Int),
  quest_id: Int,
  index: Int,
  objective: quest_row.Objective,
) -> Option(#(Ask, List(Int))) {
  let listed = fn(group) { target_group.listed_creatures(tables:, group:) }
  let linked = fn() {
    objective_link.creatures_linked(tables:, quest_id:, index:)
    |> list.map(fn(creature) { creature.value })
  }
  let counted = fn() {
    case objective_units.units_of(tables:, quest_id:, index:, objective:) {
      objective_units.Listed(creatures:) ->
        list.map(creatures, fn(creature) { creature.value })
      objective_units.Unlisted | objective_units.NoUnitEvent -> []
    }
  }
  let found = case objective.kind {
    objective_kind.KillCreature(creature2_id:) ->
      Some(#(Kill, [creature2_id.value]))
    objective_kind.KillGroup(target_group_id:) ->
      Some(#(Kill, listed(target_group_id.value)))
    objective_kind.TalkTo(creature2_id:) -> Some(#(Talk, [creature2_id.value]))
    objective_kind.ChecklistUse(target_group_id:)
    | objective_kind.ChecklistTalk(target_group_id:)
    | objective_kind.ServerGroupChecklist(target_group_id:) ->
      Some(#(
        Checklist(objective.count),
        list.append(
          listed(target_group_id.value),
          pane_checklist.added(tables:, objective_id: objective.objective_id)
            |> list.map(fn(creature) { creature.value }),
        ),
      ))
    objective_kind.Scripted ->
      case set.contains(kills, objective.objective_id) {
        True -> Some(#(Kill, listed(objective.reward_pane)))
        False -> {
          let pane = case set.contains(clicks, objective.objective_id) {
            True ->
              list.filter(listed(objective.reward_pane), fn(creature) {
                creature2.get(tables, Creature2Id(creature))
                |> result.map(fn(row) { activate.offers_click(row:) })
                |> result.unwrap(False)
              })
            False -> []
          }
          Some(#(Use, list.append(linked(), pane)))
        }
      }
    objective_kind.CollectItem(_) -> Some(#(Use, linked()))
    objective_kind.UseCreature(_)
    | objective_kind.UseGroup(_)
    | objective_kind.CollectVirtualItem(_) -> Some(#(Use, counted()))
    _ -> None
  }
  case found {
    Some(#(_, [])) -> None
    other -> other
  }
}

/// Each creature that gives, receives or is talked to in a quest, with the markers
/// that are its own: a received quest's receiver marker and a talk's.
pub fn people(
  tables tables: table_store.Tables,
  asked asked: List(Asked),
) -> Dict(Int, List(Int)) {
  let receiver_marker = fn(quest_id) {
    quest2.get(tables:, id: id.Quest2Id(quest_id))
    |> result.map(fn(quest) { quest.world_location2_id_receiver })
  }
  let from_quests =
    list.fold(creature2.all(tables), dict.new(), fn(found, row) {
      case creature_quest.gives_or_receives_quest(row) {
        False -> found
        True ->
          dict.insert(
            found,
            row.id,
            creature_quest.distinct_received_quest_ids(row)
              |> list.filter_map(receiver_marker),
          )
      }
    })
  list.fold(asked, from_quests, fn(found, one) {
    case one.ask {
      Talk ->
        list.fold(one.creatures, found, fn(found, creature) {
          dict.upsert(found, creature, fn(before) {
            list.append(option.unwrap(before, []), one.markers)
          })
        })
      Kill | Checklist(_) | Use -> found
    }
  })
}
