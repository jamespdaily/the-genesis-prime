//// The content tables whose rows each name a QuestObjective (`held_objective`,
//// `arrival_objective`, `kill_objective`, `click_objective`, `tool_objective`), as the server
//// reads them at start: one query for every row of them, each table's ids handed to its pure check
//// (each table's `select`), and the set of ids that check accepts put
//// into one persistent term per table under the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ check(rows, tables) ─▶ Checked(sets, refusals) ─▶ put(key, checked)
//// each game connection's start ─▶ read(key, table) ─▶ its settings: no copy, no query
//// ```
////
//// - **The query** is `sql/load_objective_sets.sql`, run by the load's own pool before the
////   tree starts; nothing queries the tables during play.
//// - **The tool table's check** also takes the ids of the other tables (an objective two tables
////   hold would finish two ways) and the shortcut plans (`shortcut_spell`), which only this
////   module, above `unit` and `character`, may join.
//// - **A table of this kind** adds a line to the query, an entry to `checks`, a migration, and
////   a field to the connection's settings that its rule reads (genesis_prime/connection/state
////   and genesis_prime); `content.gleam`, this module's other functions and the test support
////   (`tables` names each table to the sets it puts empty) do not change.
//// - **A set the load derives** (`objective.uncountable_hidden`) is kept the same way, by `put`
////   and `read` under its own name; the query and `checks` do not hold it.

import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/unit/spell/shortcut_spell
import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/set.{type Set}
import pog

/// The name the load gives a failed query of these tables, which one query reads together.
pub const query_name =
  "held_objective, arrival_objective, kill_objective, click_objective and tool_objective"

/// The QuestObjective ids of each table's rows, by the table's name.
pub opaque type Rows {
  Rows(by_table: Dict(String, List(Int)))
}

/// Every row of the tables, in key order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(Rows, pog.QueryError) {
  sql.load_objective_sets(db)
  |> result.map(fn(returned) {
    Rows(
      by_table: list.group(returned.rows, fn(row) { row.table_name })
      |> dict.map_values(fn(_table, rows) {
        list.map(rows, fn(row) { row.objective_id })
      }),
    )
  })
}

/// The QuestObjective ids of the table's rows, in key order; none for a table with no rows.
pub fn ids(rows rows: Rows, table table: String) -> List(Int) {
  result.unwrap(dict.get(rows.by_table, table), or: [])
}

/// Writes the QuestObjective ids a table's check accepted under the key, once.
pub fn put(
  key key: Key,
  table table: String,
  objectives objectives: Set(Int),
) -> Nil {
  store.put_content(key:, table:, id: 0, value: objectives)
}

/// The QuestObjective ids of the table the load put under the key. The load puts the term
/// before the tree starts, so a reader that finds none is a bug and crashes.
pub fn read(key key: Key, table table: String) -> Set(Int) {
  store.content(key:, table:, id: 0)
}

/// A table's name and the pure check of its rows: the table's `select`, given the ids of its
/// rows, the tables and the objectives the other tables hold.
type Check =
  #(
    String,
    fn(List(Int), store.Tables, Set(Int)) -> Result(Set(Int), List(Refusal)),
  )

/// The name of every table of this kind.
pub fn tables() -> List(String) {
  list.map(checks(), fn(entry) { entry.0 })
}

/// Every table of this kind and its check.
fn checks() -> List(Check) {
  [
    #(held_objective.table, fn(ids, tables, _elsewhere) {
      held_objective.select(ids:, tables:)
    }),
    #(arrival_objective.table, fn(ids, tables, _elsewhere) {
      arrival_objective.select(ids:, tables:)
    }),
    #(kill_objective.table, fn(ids, tables, _elsewhere) {
      kill_objective.select(ids:, tables:)
    }),
    #(click_objective.table, fn(ids, tables, _elsewhere) {
      click_objective.select(ids:, tables:)
    }),
    #(tool_objective.table, fn(ids, tables, elsewhere) {
      let shortcuts = shortcut_spell.shortcuts(tables:)
      tool_objective.select(
        ids:,
        tables:,
        elsewhere:,
        press_target: fn(spell4_id) {
          shortcut_spell.press_target(shortcuts:, spell4_id:)
          |> result.map_error(shortcut_spell.not_planned_in_words)
        },
      )
    }),
  ]
}

/// What the checks made of the rows: the set of each table that was accepted, and every row
/// refused.
pub opaque type Checked {
  Checked(accepted: Dict(String, Set(Int)), refusals: List(Refusal))
}

/// Runs each table's check over its rows.
pub fn check(rows rows: Rows, tables tables: store.Tables) -> Checked {
  list.fold(
    checks(),
    Checked(accepted: dict.new(), refusals: []),
    fn(so_far, entry) {
      let #(table, select) = entry
      case select(ids(rows:, table:), tables, held_elsewhere(rows:, table:)) {
        Ok(objectives) ->
          Checked(
            ..so_far,
            accepted: dict.insert(so_far.accepted, table, objectives),
          )
        Error(refusals) ->
          Checked(..so_far, refusals: list.append(so_far.refusals, refusals))
      }
    },
  )
}

/// The objectives the tables other than `table` hold.
pub fn held_elsewhere(rows rows: Rows, table table: String) -> Set(Int) {
  tables()
  |> list.filter(fn(other) { other != table })
  |> list.flat_map(fn(other) { ids(rows:, table: other) })
  |> set.from_list
}

/// The rows the checks refused, in table order.
pub fn refusals(checked checked: Checked) -> List(Refusal) {
  checked.refusals
}

/// The ids of a table the check accepted; none when it refused a row, so the load that places
/// creatures for the table's objectives (and stops on the refusal) places none.
pub fn accepted(checked checked: Checked, table table: String) -> Set(Int) {
  result.unwrap(dict.get(checked.accepted, table), or: set.new())
}

/// The Creature2 ids the accepted kill, click, collect and talk objectives name
/// (`objective_spawn.named_creatures`, with the `stored` spawn rows whose worlds a receiver
/// needs), whether or not a spawn stands them: the creatures the load's attack guess, the
/// importer's by-name plan and the coverage run all judge.
pub fn named_creatures(
  checked checked: Checked,
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Set(Int) {
  objective_spawn.named_creatures(
    tables:,
    kills: accepted(checked:, table: kill_objective.table),
    clicks: accepted(checked:, table: click_objective.table),
    stored:,
  )
}

/// Writes the QuestObjective ids each accepted table holds under the key, once. A table whose
/// check refused a row is not written: the load stops on the refusal.
pub fn put_accepted(key key: Key, checked checked: Checked) -> Nil {
  dict.each(checked.accepted, fn(table, objectives) {
    put(key:, table:, objectives:)
  })
}
