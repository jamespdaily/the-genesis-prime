//// The coverage measure's row for loot: how many of the fighting creatures have a drop list
//// and how many have none, with the gaps the lists leave (`creature_drop.gaps`).
////
//// - **The population** is each creature with a `spawn` row of a unit type the server
////   fights with (0 and 13, `creature_unit_type`), a Creature2 row, and a Creature2Difficulty
////   id from 1 to 6 (the solo ranks Fodder to Prime).
//// - **A creature has a list** when an unretired `creature_drop_list` row names it, of any
////   source; a list of a creature outside the population counts nowhere.
//// - **No reason is given per creature:** why a creature has no list is the import run's
////   `--list` report.
////
//// The play database's spawns and lists are read (`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`
//// and `PGDATABASE`); when they cannot be read the row says so.

import genesis_prime/data/table/creature2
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

/// The solo ranks' Creature2Difficulty ids: the first six rows of the table, rankValue -3
/// to 2 with groupValue 0.
const solo_difficulties = [1, 2, 3, 4, 5, 6]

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
  let has_list =
    list.filter(returned.rows, fn(row) {
      result.is_ok(creature_unit_type.of_entity_type(
        entity_type: row.entity_type,
      ))
    })
    |> list.map(fn(row) { #(row.creature_id, row.has_list) })
    |> dict.from_list
    |> dict.to_list
    |> list.filter(fn(entry) { is_solo(tables:, creature_id: entry.0) })
  let with_list = list.count(has_list, fn(entry) { entry.1 })
  let without_list = list.length(has_list) - with_list
  "Loot: "
  <> int.to_string(with_list)
  <> " of "
  <> int.to_string(list.length(has_list))
  <> " fighting creatures have a drop list, "
  <> int.to_string(without_list)
  <> " have none\n"
  <> gaps.render(entries: creature_drop.gaps())
}

fn is_solo(tables tables: Tables, creature_id creature_id: Int) -> Bool {
  case creature2.get(tables:, id: Creature2Id(creature_id)) {
    Ok(creature) ->
      list.contains(solo_difficulties, creature.creature2_difficulty_id)
    Error(Nil) -> False
  }
}
