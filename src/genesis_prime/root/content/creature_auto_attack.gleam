//// The creature_auto_attack table as the server reads it at start: one query for every row no import has retired,
//// the rows handed to the pure check beside the creature_kind rows
//// (genesis_prime/shared/creature/creature_kind `select`), which puts each creature's
//// auto-attacks into its kind.
////
//// ```
//// content.load ─▶ rows(db) ─▶ creature_kind.select(kind_rows, special_rows, auto_attack_rows, tables) ─▶ Kind.attack_spell4_id, Kind.alternate_spell4_ids
//// ```
////
//// - **The queries** are `sql/load_creature_auto_attacks.sql` and, for the rows of one source
////   alone, `sql/load_creature_auto_attacks_of_source.sql`: the retail record's, which the look
////   share of genesis_prime/shared/creature/creature_attack_guess reads, and the retail page by
////   name's, which the coverage run counts. The load's own pool runs them before the tree
////   starts; nothing queries the table during play.
//// - **No term of its own**: the auto-attacks live in the kinds
////   (genesis_prime/root/content/creature_kind `put`).

import genesis_prime/root/content/sql
import genesis_prime/shared/creature/creature_auto_attack.{type Row, Row}
import gleam/list
import gleam/result
import pog

/// The table's name in the log.
pub const table = creature_auto_attack.table

/// Every row of the creature_auto_attack table that no import has retired, in creature id and turn order, or why the
/// query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_creature_auto_attacks(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        creature_id: row.creature_id,
        spell4_id: row.spell4_id,
        order_index: row.order_index,
      )
    })
  })
}

/// The rows of the table that came from the retail record and no import has retired, in
/// creature id and turn order, or why the query failed: the rows the look share reads.
pub fn retail_rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  rows_of(db:, source: "retail_record")
}

/// The rows of the table that came from a creature's retail page by name and no import has
/// retired, in creature id and turn order, or why the query failed.
pub fn by_name_rows(
  db db: pog.Connection,
) -> Result(List(Row), pog.QueryError) {
  rows_of(db:, source: "retail_page_by_name")
}

fn rows_of(
  db db: pog.Connection,
  source source: String,
) -> Result(List(Row), pog.QueryError) {
  sql.load_creature_auto_attacks_of_source(db, source)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        creature_id: row.creature_id,
        spell4_id: row.spell4_id,
        order_index: row.order_index,
      )
    })
  })
}
