//// The talk, use, choice and checklist objectives of the client's quests (QuestObjective types
//// 3, 12, 23, 14, 18 and 10) against what the placement does for each objective's creature
//// (`genesis_prime/map/objective_spawn` `step_outcomes`) and the coverage measure's step line
//// (`tools/coverage/step_class`). Expected values come from these places.
//// - The real QuestObjective table, its types and markers (WorldLocation2 rows), and Quest2's
////   objective slots: the count of step objectives and the quests whose every talk, use or
////   choice objective names a circle the client has a row of.
//// - The placement itself (`objective_spawn.place`) over the world database's stored rows: each
////   objective the measure says has a stand has a row of its creature in a circle's world.
//// Skipped where `GENESIS_NO_CLIENT=1` or the world data is not present.

import envoy
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/target_group
import genesis_prime/map/objective_spawn
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/client_tables
import support/collect_placement_support as collect
import tools/coverage/step_class
import tools/owned_test
import unitest

/// The types of the objectives the measure counts: talk, use and choice, and the checklists.
const step_types = [3, 12, 23, 14, 18, 10]

pub fn the_coverage_step_creature_line_drops_by_the_closed_quests_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let tables = client_tables.with_content_tables()
  let stored = collect.stored_by_the_world_database()
  let placement = step_class.placement(tables:, stored:)
  let in_group = fn(group) { step_class.placement_ids(placement:, group:) }
  let closed_groups = [objective_spawn.StepPlaced, objective_spawn.StepServed]
  let closed = list.flat_map(closed_groups, in_group)
  // Each step objective of the table is in exactly one group.
  let step_objectives =
    quest_objective.all(tables)
    |> list.filter(fn(objective) {
      list.contains(step_types, objective.type_)
      && case objective_kind.of_row(objective) {
        objective_kind.ServerChecklist -> False
        _ -> True
      }
    })
  let counted = list.flat_map(placement.groups, fn(entry) { entry.1 })
  assert list.length(counted) == list.length(step_objectives)
    as "every talk, use, choice and checklist objective is in one group"
  assert set.size(set.from_list(counted)) == list.length(counted)
    as "no objective is in two groups"
  // A closed objective has a creature standing in a circle's world, or a stored row there.
  let placed =
    objective_spawn.place(
      tables:,
      stored:,
      factions: spawn_support.the_boss_is_given_233(tables:),
      kinds: spawn_support.turret_kinds(),
      kills: set.new(),
      clicks: set.new(),
      grounds: dict.new(),
    )
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  let standing =
    list.map(objective_spawn.rows_of(placed), fn(row: Row) {
      #(row.world_id, row.creature_id)
    })
    |> set.from_list
  list.each(in_group(objective_spawn.StepPlaced), fn(objective_id) {
    let assert Ok(objective) =
      quest_objective.get(tables:, id: id.QuestObjectiveId(objective_id))
      as "the objective is in the table"
    let kind = objective_kind.of_row(objective)
    let creatures = case
      objective_kind.used_group(kind)
      |> result.or(objective_kind.used_checklist_group(kind))
      |> result.or(objective_kind.talked_checklist_group(kind))
    {
      Ok(group) -> target_group.listed_creatures(tables:, group: group.value)
      Error(Nil) -> [objective.data]
    }
    let worlds = case quest_row.marker_ids(objective:) {
      // A checklist short of stored units that names no circle (7793) is filled at its
      // QuestDirection places, in the world its stored units stand in.
      [] ->
        list.filter(stored, fn(row: Row) {
          list.contains(creatures, row.creature_id)
        })
        |> list.map(fn(row: Row) { row.world_id })
      markers ->
        list.filter_map(markers, fn(marker_id) {
          world_location2.get(tables:, id: WorldLocation2Id(marker_id))
          |> result.map(fn(circle) { circle.world_id })
        })
    }
    assert list.any(worlds, fn(world_id) {
      list.any(creatures, fn(creature_id) {
        set.contains(standing, #(world_id, creature_id))
        || set.contains(held, #(world_id, creature_id))
      })
    })
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " is counted placed and no creature of it stands in a circle's world"
      }
  })
  // The quests whose every talk, use or choice objective names a circle the client has a row
  // of: the closed quests are among them, and each of the others has an objective the placement
  // leaves open.
  let steps_of = fn(quest) {
    quest_row.objective_ids(quest:)
    |> list.filter_map(fn(objective_id) {
      quest_objective.get(tables:, id: id.QuestObjectiveId(objective_id))
    })
    |> list.filter(fn(objective) { list.contains([3, 12, 23], objective.type_) })
  }
  let circled = fn(objective) {
    list.any(quest_row.marker_ids(objective:), fn(marker_id) {
      result.is_ok(world_location2.get(tables:, id: WorldLocation2Id(marker_id)))
    })
  }
  let quests_with_steps =
    quest2.all(tables) |> list.filter(fn(quest) { steps_of(quest) != [] })
  let all_circled =
    list.filter(quests_with_steps, fn(quest) {
      list.all(steps_of(quest), circled)
    })
  assert placement.quests == list.length(quests_with_steps)
    as "the measure counts the quests that have a talk, use or choice objective"
  assert placement.quests_closed <= list.length(all_circled)
    as "a closed quest names a circle on every talk, use and choice objective"
  assert placement.quests_closed > 0 as "the placement closes quests"
  // The printed line holds the closed count and the open count, as relations to these counts.
  let rendered = step_class.render_placement(placement:)
  assert string.contains(
    rendered,
    int.to_string(list.length(closed)) <> " objectives",
  )
    as "the printed measure names the closed objectives with their count"
  assert string.contains(
    rendered,
    int.to_string(list.length(step_objectives) - list.length(closed))
      <> " objectives",
  )
    as "the printed measure names the open objectives with their count"
}
