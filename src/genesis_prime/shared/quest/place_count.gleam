//// The objectives of the place-counted checklists and their places: a type 14 objective
//// whose units the client never offers is counted by presence, at the places of its
//// QuestDirection. The character counts a unit standing in a place the player reached
//// (`place_objective.indexes_counted`), and the map stands the units it places at those
//// places (`objective_spawn`).
////
//// ```
//// the tables, an objective ─▶ is_place_counted ─▶ places ─▶ the WorldLocation2 rows
//// ```
////
//// - A type 14 objective whose TargetGroup holds only creatures the client never
////   offers (no activate spell, no prerequisite on one, no questAnimStateId and no
////   prerequisiteIdAnimState on their Creature2 row) and whose questDirectionId is not 0
////   is counted by presence: the places of its QuestDirection are the rows its
////   QuestDirectionEntry rows name, and the unit that stands in a place the player
////   reached is the one counted (`QuestObjective.21294.places`).

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type TargetGroupId, QuestDirectionEntryId, QuestDirectionId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_direction
import genesis_prime/data/table/quest_direction_entry
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/world_location2.{type WorldLocation2}
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/spell/activate
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list

/// The objectives a unit standing in a place counts: type 14, with a questDirectionId,
/// over a TargetGroup of creature ids that the client never offers.
pub fn place_counted(
  tables tables: table_store.Tables,
) -> List(QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(fn(row) { is_place_counted(tables:, objective: row) })
}

/// The group of each objective `place_counted` lists, by the objective's id.
pub fn counted_groups(
  tables _tables: table_store.Tables,
) -> Dict(Int, TargetGroupId) {
  dict.new()
}

/// Whether the objective is one `place_counted` lists.
pub fn is_place_counted(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
) -> Bool {
  use <- bool.guard(objective.quest_direction_id == 0, False)
  // A type 10 objective with a group is a use-each checklist too, but only the server's
  // guess counts it (a use or a kill), and no place does.
  case objective_kind.used_each_group(objective_kind.of_row(objective)) {
    Ok(group) -> never_offers(tables:, group: group.value)
    Error(Nil) -> False
  }
}

/// Whether the TargetGroup lists creatures by id and the client offers a use of none of them.
pub fn never_offers(
  tables tables: table_store.Tables,
  group group: Int,
) -> Bool {
  case target_group.creatures_of(tables:, group:) {
    [] -> False
    creatures ->
      list.all(creatures, fn(creature_id) {
        case creature2.get(tables:, id: creature_id) {
          Ok(row) -> never_offered(row:)
          Error(Nil) -> False
        }
      })
  }
}

/// Whether nothing of the creature's row makes the client offer a use of it: no
/// activate spell, no prerequisite on one, no quest animation state and no prerequisite
/// on an animation state.
pub fn never_offered(row row: creature2.Creature2) -> Bool {
  list.all(activate.creature_of(row).columns, fn(column) {
    column.spell4_id == 0 && column.prerequisite_id == 0
  })
  && !objective_link.has_link(row:)
}

/// The places of a place-counted objective: the WorldLocation2 rows of its
/// QuestDirection's entries (the entries' inactive rows are not places).
pub fn places(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
) -> List(WorldLocation2) {
  case
    quest_direction.get(
      tables:,
      id: QuestDirectionId(objective.quest_direction_id),
    )
  {
    Ok(direction) ->
      [
        direction.quest_direction_entry_id00,
        direction.quest_direction_entry_id01,
        direction.quest_direction_entry_id02,
        direction.quest_direction_entry_id03,
        direction.quest_direction_entry_id04,
        direction.quest_direction_entry_id05,
        direction.quest_direction_entry_id06,
        direction.quest_direction_entry_id07,
        direction.quest_direction_entry_id08,
        direction.quest_direction_entry_id09,
        direction.quest_direction_entry_id10,
        direction.quest_direction_entry_id11,
        direction.quest_direction_entry_id12,
        direction.quest_direction_entry_id13,
        direction.quest_direction_entry_id14,
        direction.quest_direction_entry_id15,
      ]
      |> list.filter_map(fn(entry_id) {
        quest_direction_entry.get(tables:, id: QuestDirectionEntryId(entry_id))
      })
      |> list.map(fn(entry) { entry.world_location2_id })
      |> locations(tables:)
    Error(Nil) -> []
  }
}

/// The WorldLocation2 rows the ids name that the table holds, an id of 0 naming none.
pub fn locations(
  ids ids: List(Int),
  tables tables: table_store.Tables,
) -> List(WorldLocation2) {
  list.filter(ids, fn(location_id) { location_id != 0 })
  |> list.filter_map(fn(location_id) {
    world_location2.get(tables:, id: WorldLocation2Id(location_id))
  })
}
