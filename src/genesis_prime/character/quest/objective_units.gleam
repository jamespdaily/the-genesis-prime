//// Which creatures an objective counts a use or a cast at, and from that the objectives
//// whose units the world holds too few of: the objectives whose unit may count again.
////
//// ```
//// the client's tables ─▶ units_of(quest, index, objective) ─▶ Listed(creatures) | Unlisted | NoUnitEvent
//// the spawn table     ─▶ counts(rows) ─┐
//// every quest's objectives ─▶ reused ──┴▶ the objective ids whose unit counts again
//// ```
////
//// - **The rule** (`objective.advance`): a unit counts once for an objective, per map run,
////   unless the world holds fewer units that objective counts than its count. The client
////   keeps no record of a unit used for any objective that is not a checklist
////   (`0x1405517a0`) and offers a linked creature again until its objective is done
////   (`QuestObjective.type.32.repeat_use`), so the once and the exception are the server's
////   choice.
//// - **Which creatures a kind counts** (`units_of`): type 12 the creature of its data
////   (`0x140550c50`), or, where the data is 0, the creatures that link it and those of its
////   reward pane, types 5 and 32 the creatures whose rows link the objective
////   (`Creature2.objective_link`), a type 5 no creature links those its reward pane lists,
////   through the groups it names (a tool goal, counted by a press at one of them), type 23 the creatures of its TargetGroup (`0x140550c50`;
////   a departures choice objective only its own terminal, as `objective.counts` holds it),
////   and type 11 the creatures of its reward pane, which the client tests for any type
////   (`0x140550c50`). A group or pane that names no creature (a faction, a race, nested
////   groups) and a cast with no pane count any unit, so the world is taken to hold enough
////   of them: a guess, as no client column says how many units such an objective needs.
//// - **The supply** (`reused`): the spawn rows of the creatures `units_of` lists, each
////   creature once, summed over every world, since a unit is remembered across maps. An
////   objective whose count is above 1 and whose supply is below it is reused; a supply of
////   none counts as below. A count of 1 is finished by any unit.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/world/target_group
import genesis_prime/data/world/touch_goal.{type TouchGoal}
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}

/// The creatures an objective counts a use or a cast at.
pub type Units {
  /// These creatures, each once, and no other.
  Listed(creatures: List(Creature2Id))
  /// A unit the server cannot list: a cast with no reward pane, or a TargetGroup that names
  /// no creature.
  Unlisted
  /// The objective counts no use of a unit and no cast at one: a kill, a talk, a
  /// checklist (counted by bits), an item, a visit and the rest. A place goal with no marker
  /// that an exit's row names (`zone_exit.goal`) counts the yes at that exit, once, so its
  /// units never run short.
  NoUnitEvent
}

/// The units the objective at `index` of the quest counts.
pub fn units_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Units {
  case objective.kind {
    objective_kind.UseCreature(creature2_id:) ->
      case objective_kind.is_use_of_no_creature(objective.kind) {
        False -> Listed([creature2_id])
        True -> linked_and_pane(tables:, quest_id:, index:, objective:)
      }
    objective_kind.Scripted ->
      case objective_link.creatures_linked(tables:, quest_id:, index:) {
        [] -> listed_in_pane(tables:, objective:)
        linked -> Listed(linked)
      }
    objective_kind.CollectVirtualItem(_) ->
      Listed(objective_link.creatures_linked(tables:, quest_id:, index:))
    objective_kind.UseGroup(target_group_id:) ->
      case target_group.creatures_of(tables:, group: target_group_id.value) {
        [] -> Unlisted
        creatures ->
          Listed(only_the_terminals_choice(
            objective_id: objective.objective_id,
            creatures:,
          ))
      }
    objective_kind.CastSpell(_) ->
      case objective.reward_pane {
        0 -> Unlisted
        pane ->
          case target_group.creatures_of(tables:, group: pane) {
            [] -> Unlisted
            creatures -> Listed(list.unique(creatures))
          }
      }
    objective_kind.ChecklistUse(_)
    | objective_kind.ChecklistActivate(_)
    | objective_kind.ChecklistTalk(_)
    | objective_kind.ServerChecklist
    | objective_kind.ServerGroupChecklist(_)
    | objective_kind.TalkTo(_)
    | objective_kind.KillCreature(_)
    | objective_kind.KillGroup(_)
    | objective_kind.KillByCluster(_)
    | objective_kind.KillByDifficulty(_)
    | objective_kind.CollectItem(_)
    | objective_kind.CraftItem(_)
    | objective_kind.ObtainSchematic(_)
    | objective_kind.VisitZone(_)
    | objective_kind.ReachPlace
    | objective_kind.FinishQuest(_)
    | objective_kind.SoldierEvent(_)
    | objective_kind.Placeholder
    | objective_kind.Unconditional
    | objective_kind.LearnTradeskills
    | objective_kind.Unread(_) -> NoUnitEvent
  }
}

/// The creatures the reward pane lists, through the groups it names, none without a pane.
fn listed_in_pane(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
) -> Units {
  case
    objective.reward_pane,
    target_group.listed_creatures(tables:, group: objective.reward_pane)
  {
    0, _ -> Listed([])
    _, [] -> Unlisted
    _, creatures -> Listed(list.map(creatures, Creature2Id))
  }
}

/// The creatures that link the objective and then those of its reward pane, each once.
/// A pane that names no creature (`Unlisted`) counts units the server cannot list.
fn linked_and_pane(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Units {
  let linked = objective_link.creatures_linked(tables:, quest_id:, index:)
  case
    objective.reward_pane,
    target_group.creatures_of(tables:, group: objective.reward_pane)
  {
    0, _ -> Listed(linked)
    _, [] -> Unlisted
    _, pane -> Listed(list.unique(list.append(linked, pane)))
  }
}

/// The creatures of a type 23 group, each once, as `objective.counts` takes them: a
/// departures choice objective counts only its own terminal.
fn only_the_terminals_choice(
  objective_id objective_id: Int,
  creatures creatures: List(Creature2Id),
) -> List(Creature2Id) {
  let unique = list.unique(creatures)
  case departures.choice_terminal(objective_id:) {
    None -> unique
    Some(terminal) -> list.filter(unique, fn(creature) { creature == terminal })
  }
}

/// The QuestObjective ids of the objectives whose count is above 1 and whose listed units
/// have fewer spawn rows in `spawn_counts` (the rows of each Creature2 id) than the count,
/// across every quest of the tables. An objective that two quests share is in the set when
/// it is short in either. A spawn import that adds units takes an objective out of the
/// set. The supply of a touch goal is the creatures the player moves through for it
/// (`touches`), and that of a goal a press counts the creatures pressed for it (`presses`,
/// by QuestObjective id), which no link or cast names.
pub fn reused(
  tables tables: table_store.Tables,
  spawn_counts spawn_counts: Dict(Int, Int),
  placed_counts placed_counts: Dict(Int, Int),
  touches touches: List(TouchGoal),
  presses presses: Dict(Int, List(Creature2Id)),
) -> Set(Int) {
  list.fold(quest2.all(tables), set.new(), fn(reused, row) {
    let quest_id = quest2.id(row).value
    case quest_row.quest_of(tables:, id: quest_id) {
      Ok(quest) ->
        list.index_fold(quest.objectives, reused, fn(reused, objective, index) {
          case
            is_short(
              tables:,
              spawn_counts:,
              placed_counts:,
              touches:,
              presses:,
              quest_id:,
              index:,
              objective:,
            )
          {
            True -> set.insert(reused, objective.objective_id)
            False -> reused
          }
        })
      Error(quest_row.NoQuestRow) | Error(quest_row.NoObjectiveRow(_)) -> reused
    }
  })
}

/// Whether the objective takes more than one unit and the world holds fewer units of the
/// creatures it counts than that. A collect objective (type 4) counts no unit, but a use of
/// a creature a row links gives its item, so its supply is the stored rows of those creatures
/// and the rows the server places for them (`placed_counts`), none when no creature is linked.
fn is_short(
  tables tables: table_store.Tables,
  spawn_counts spawn_counts: Dict(Int, Int),
  placed_counts placed_counts: Dict(Int, Int),
  touches touches: List(TouchGoal),
  presses presses: Dict(Int, List(Creature2Id)),
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Bool {
  case objective.count > 1, objective.kind {
    False, _ -> False
    True, objective_kind.CollectItem(_) ->
      case objective_link.creatures_linked(tables:, quest_id:, index:) {
        [] -> False
        creatures ->
          supply(spawn_counts:, creatures:)
          + supply(spawn_counts: placed_counts, creatures:)
          < objective.count
      }
    True, _ -> {
      let named = case
        touch_goal.creatures_of(
          goals: touches,
          objective_id: objective.objective_id,
        )
      {
        [] -> dict.get(presses, objective.objective_id)
        touched -> Ok(touched)
      }
      case named {
        Ok(creatures) -> supply(spawn_counts:, creatures:) < objective.count
        Error(Nil) ->
          case units_of(tables:, quest_id:, index:, objective:) {
            Listed(creatures) ->
              supply(spawn_counts:, creatures:) < objective.count
            Unlisted | NoUnitEvent -> False
          }
      }
    }
  }
}

/// The spawn rows of the creatures, each creature once.
fn supply(
  spawn_counts spawn_counts: Dict(Int, Int),
  creatures creatures: List(Creature2Id),
) -> Int {
  list.unique(creatures)
  |> list.map(fn(creature) {
    result.unwrap(dict.get(spawn_counts, creature.value), 0)
  })
  |> int.sum
}
