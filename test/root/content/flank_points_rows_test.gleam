//// The twelve Flank Points of "Gates of Fire" (quests 7664 and 8054) over the client's whole
//// tables and the stored rows of a server: the world database's spawns and every place's.
////
//// - QuestObjective 14042 and 14573 are type 10 with data 0, whose reward pane lists the
////   unit (TargetGroup 7797: Creature2 38456; 7796: 40419) and whose QuestDirection 352 and
////   406 name six places each.
//// - `priv/places/grimvault.sql` stores six units of each creature in World 1061, one on
////   each place.
//// - Each point needs a bit of its own: Prerequisites 14858 and 15998 read the unit's own bit
////   in the goal.

import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/spawn_id
import genesis_prime/map/objective_spawn
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/quest_support
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

const flank_points = [38_456, 40_419]

fn needs() -> List(whole_data.Need) {
  [whole_data.client_tables(), whole_data.world_database()]
}

/// The client's tables and every stored row of a server.
type Stored {
  Stored(tables: table_store.Tables, rows: List(Row))
}

fn stored() -> Stored {
  database_support.once("flank_points_stored", fn() {
    // Every place's stored rows stand too, as on a server.
    let database =
      world_content_support.with_world_database(
        database_support.new_database_with_places(on: database_support.shared()),
      )
    Stored(
      tables: client_tables.with_content_tables(),
      rows: content_support.stored_spawns(database:),
    )
  })
}

fn is_flank_point(row: Row) -> Bool {
  list.contains(flank_points, row.creature_id)
}

pub fn the_type_10_goals_counted_by_place_are_these_two_test() -> Nil {
  // deadline: the client's tables are read once for the run
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  assert place_count.place_counted(tables:)
    |> list.filter(fn(row) { row.type_ == 10 })
    |> list.map(fn(row) { row.id })
    == [14_042, 14_573]
    as "of the client's type 10 objectives with data 0, these two have a pane of units never offered and a direction"
}

pub fn every_quest_a_place_counts_has_its_units_read_test() -> Nil {
  // deadline: the client's tables are read once for the run
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let counted = place_count.counted_groups(tables:)
  let quests =
    list.filter_map(quest2.all(tables), fn(row) {
      use quest <- result.try(
        quest_row.quest_of(tables:, id: row.id) |> result.replace_error(Nil),
      )
      case
        list.any(quest.objectives, fn(objective) {
          dict.has_key(counted, objective.objective_id)
        })
      {
        True -> Ok(quest)
        False -> Error(Nil)
      }
    })
  assert list.filter([7664, 8054], fn(id) {
      list.any(quests, fn(quest) { quest.id == id })
    })
    == [7664, 8054]
    as "the setup: Gates of Fire has a goal a place counts"
  assert list.filter_map(quests, fn(quest) {
      let row =
        quest_support.accepted(
          quest_id: quest.id,
          progress: list.map(quest.objectives, fn(_) { 0 }),
        )
      let log = quest_support.log_of_on(rows: [row], tables:)
      case quest_view.reads_units(view: quest_log.view(log:), tables:) {
        True -> Error(Nil)
        False -> Ok(quest.id)
      }
    })
    == []
    as "the move of a player with such a quest carries the units a place counts"
}

pub fn the_six_flank_points_of_a_side_hold_six_bits_test() -> Nil {
  // deadline: the import and the judging of World 1061
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let Stored(tables:, rows:) = stored()
  let formulas = rating.formulas(tables:)
  // Both passes of the load give the indexes: the server's plan, and the selection of every
  // row at once.
  let judged =
    spawn.judge_world(
      plan: spawn.plan_routed(
        rows:,
        tables:,
        kills: set.new(),
        formulas:,
        kinds: spawn_support.kinds(),
        factions: creature_faction.none(),
        sets: creature_set.none(),
        standing_creatures: set.new(),
        vendor_creatures: set.new(),
        bound_of: spawn.no_bound,
        grounds: dict.new(),
      ),
      world_id: 1061,
    )
  let selection =
    spawn.select(
      kills: set.new(),
      rows:,
      tables:,
      formulas:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  let assert Ok(selected) = dict.get(selection.worlds, 1061)
    as "the selection holds World 1061"
  let assert Some(planned) = judged.spawns as "the plan judges World 1061"
  list.each([planned, selected], fn(spawns) {
    let standings = place_objective.standings(tables:, spawns:)
    list.each(flank_points, fn(creature) {
      assert standings
        |> list.filter(fn(stand) {
          stand.unit.creature_id == Creature2Id(creature)
        })
        |> list.map(fn(stand) { stand.checklist_index })
        |> list.sort(int.compare)
        == [0, 1, 2, 3, 4, 5]
        as {
          "the six points of creature "
          <> int.to_string(creature)
          <> " hold six bits"
        }
    })
  })
}

pub fn no_flank_point_is_added_to_the_stored_twelve_test() -> Nil {
  // deadline: the import and the placement over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let Stored(tables:, rows:) = stored()
  assert list.map(flank_points, fn(creature) {
      list.length(collect.of_creature(rows:, creature:))
    })
    == [6, 6]
    as "the places store six points of each side"
  let placed =
    objective_spawn.rows_of(collect.placed_over(tables:, stored: rows))
  assert placed != [] as "the setup: the placement stands units"
  assert list.filter(placed, is_flank_point) == []
    as "the placement adds no Flank Point"
}

pub fn no_unit_but_the_flank_points_changes_its_checklist_index_test() -> Nil {
  // deadline: the import, the placement and two index runs over every row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let Stored(tables:, rows:) = stored()
  let all =
    list.append(
      rows,
      objective_spawn.rows_of(collect.placed_over(tables:, stored: rows)),
    )
    |> list.filter(fn(row) {
      creature2.get(tables, Creature2Id(row.creature_id)) != Error(Nil)
    })
    |> list.sort(fn(one, other) {
      int.compare(collect.number_of(one), collect.number_of(other))
    })
  let candidates =
    collect.candidates_of(tables:, rows: all, sets: creature_set.none())
  let creature_of =
    dict.from_list(list.map(all, fn(row) { #(row.id, row.creature_id) }))
  let indexes = fn(counted) {
    checklist_index.assign(tables:, candidates:, counted:)
  }
  let before = indexes(dict.new())
  let moved =
    indexes(place_count.counted_groups(tables:))
    |> dict.to_list
    |> list.filter(fn(entry) { dict.get(before, entry.0) != Ok(entry.1) })
  // One point of each side keeps the index 0 it had.
  assert list.length(moved) == 10 as "five points of each side move off 0"
  assert list.filter(moved, fn(entry) {
      let assert Ok(creature) = dict.get(creature_of, entry.0)
      !list.contains(flank_points, creature)
    })
    |> list.map(fn(entry) {
      let spawn_id.SpawnId(number) = entry.0
      number
    })
    == []
    as "no other unit's checklist index changes"
}
