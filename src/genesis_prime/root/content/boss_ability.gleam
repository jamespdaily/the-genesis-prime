//// The boss_ability table as the server reads it at start: one query for every row, the rows
//// handed to the pure check beside the creature_kind rows
//// (genesis_prime/shared/creature/creature_kind `select`), which puts each boss's kit into its
//// kind.
////
//// ```
//// content.load ─▶ rows(db) ─▶ creature_kind.select(.., boss_rows, ..) ─▶ the boss's Kind
//// ```
////
//// - **The query** is `sql/load_boss_abilities.sql`, run by the load's own pool before the
////   tree starts; nothing queries the table during play.
//// - **No term of its own**: the kits live in the kinds
////   (genesis_prime/root/content/creature_kind `put`).

import genesis_prime/root/content/sql
import genesis_prime/shared/creature/boss_ability.{type Row, Auto, Row, Special}
import gleam/list
import gleam/result
import pog

/// The table's name in the log.
pub const table = boss_ability.table

/// Every row of the boss_ability table, in creature id, slot and list order, or why the query
/// failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_boss_abilities(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        creature_id: row.creature_id,
        spell4_id: row.spell4_id,
        slot: case row.slot {
          "auto" -> Auto
          "special" ->
            Special(
              first_ms: row.first_ms,
              every_ms: row.every_ms,
              health_above: row.health_above,
              health_at_most: row.health_at_most,
            )
          other -> panic as { "boss_ability_slot_is_known holds, not " <> other }
        },
        order_index: row.order_index,
      )
    })
  })
}
