//// The coverage measure's row for loot: how many of the fighting creatures have a drop list
//// and how many have none, how many of the lists are a rank guess, with the gaps the lists leave (`creature_drop.gaps`).
////
//// - **The population** is each creature with a `spawn` row of a unit type the server
////   fights with (0 and 13, `creature_unit_type`), a Creature2 row, and a Creature2Difficulty
////   row of groupValue 0 (the solo ranks Fodder to Prime).
//// - **A creature has a list** when an unretired `creature_drop_list` row names it, of any
////   source; a list of a creature outside the population counts nowhere.
//// - **The list counts** cover every fighting creature with a list, of any rank: the lists
////   that agree with the client's rank, apart from the lists marked `rank_guess` (the page's
////   rank differs and no creature of the name fits it).
//// - **No reason is given per creature:** why a creature has no list is the import run's
////   `--list` report.
////
//// The play database's spawns and lists are read (`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`
//// and `PGDATABASE`); when they cannot be read the row says so.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/platform/store/worker
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_unit_type
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import pog
import tools/coverage/gaps
import tools/coverage/sql
import tools/dev_database

/// The row of the measure for the play database, or why it cannot be measured.
pub fn report(tables tables: Tables) -> String {
  case dev_database.connect() {
    Error(failure) ->
      "The loot coverage needs the play database: "
      <> dev_database.describe(failure, "read the spawns and the drop lists")
    Ok(db) ->
      case row(db:, tables:) {
        Ok(text) -> text
        Error(error) ->
          "The loot coverage needs the spawn and drop list tables (run the migrations and the imports on the play database): "
          <> worker.describe_query_error(error)
      }
  }
}

/// The row of the measure from the database's spawns and lists over the client's tables.
pub fn row(
  db db: pog.Connection,
  tables tables: Tables,
) -> Result(String, pog.QueryError) {
  use returned <- result.map(sql.loot_creatures(db))
  let fighting =
    list.filter(returned.rows, fn(row) {
      result.is_ok(creature_unit_type.of_entity_type(
        entity_type: row.entity_type,
      ))
    })
    |> list.map(fn(row) { #(row.creature_id, #(row.has_list, row.has_guess)) })
    |> dict.from_list
    |> dict.to_list
  let solo_ids = solo_difficulties(tables:)
  let solo =
    list.filter(fighting, fn(entry) {
      is_solo(tables:, solo_ids:, creature_id: entry.0)
    })
  let with_list = list.count(solo, fn(entry) { entry.1.0 })
  let without_list = list.length(solo) - with_list
  let listed = list.filter(fighting, fn(entry) { entry.1.0 })
  let guessed = list.count(listed, fn(entry) { entry.1.1 })
  "Loot: "
  <> int.to_string(with_list)
  <> " of "
  <> int.to_string(list.length(solo))
  <> " fighting creatures have a drop list, "
  <> int.to_string(without_list)
  <> " have none\n"
  <> "Drop lists: agree "
  <> int.to_string(list.length(listed) - guessed)
  <> ", rank guess "
  <> int.to_string(guessed)
  <> "\n"
  <> gaps.render(entries: creature_drop.gaps())
}

/// The Creature2Difficulty ids of the solo ranks: the rows with groupValue 0.
fn solo_difficulties(tables tables: Tables) -> List(Int) {
  creature2_difficulty.all(tables)
  |> list.filter(fn(row) { row.group_value == 0 })
  |> list.map(fn(row) { row.id })
}

fn is_solo(
  tables tables: Tables,
  solo_ids solo_ids: List(Int),
  creature_id creature_id: Int,
) -> Bool {
  case creature2.get(tables:, id: Creature2Id(creature_id)) {
    Ok(creature) -> list.contains(solo_ids, creature.creature2_difficulty_id)
    Error(Nil) -> False
  }
}
