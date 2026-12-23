//// The harvest_yield, harvest_node_step and harvest_tool_grant tables as the server reads them
//// at start: a query each, the rows handed to the pure check
//// (genesis_prime/shared/tradeskill/harvest_yield `select`), and the content put into one
//// persistent term under the load's key.
////
//// - **The queries** are `sql/load_harvest_*.sql`, run by the load's own pool before the tree
////   starts; nothing queries the tables during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/root/content/sql
import genesis_prime/shared/tradeskill/harvest_yield.{
  type GrantRow, type Harvest, type StepRow, type YieldRow, GrantRow, StepRow,
  YieldRow,
}
import gleam/list
import gleam/result
import pog

/// Every yield row, in tier and item order, or why the query failed.
pub fn yields(db db: pog.Connection) -> Result(List(YieldRow), pog.QueryError) {
  sql.load_harvest_yields(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      YieldRow(
        tradeskill_tier_id: row.tradeskill_tier_id,
        item2_id: row.item2_id,
        role: row.role,
        drops: row.drops,
        of: row.of_count,
      )
    })
  })
}

/// Every node step, in creature and level order, or why the query failed.
pub fn steps(db db: pog.Connection) -> Result(List(StepRow), pog.QueryError) {
  sql.load_harvest_node_steps(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      StepRow(
        creature_id: row.creature_id,
        level: row.level,
        health_step: row.health_step,
      )
    })
  })
}

/// Every tool grant, in objective order, or why the query failed.
pub fn grants(db db: pog.Connection) -> Result(List(GrantRow), pog.QueryError) {
  sql.load_harvest_tool_grants(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      GrantRow(
        quest_objective_id: row.quest_objective_id,
        item2_id: row.item2_id,
      )
    })
  })
}

/// Writes the content under the key, once.
pub fn put(key key: Key, harvest harvest: Harvest) -> Nil {
  store.put_content(
    key:,
    table: harvest_yield.yield_table,
    id: 0,
    value: harvest,
  )
}

/// The content the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn content(key key: Key) -> Harvest {
  store.content(key:, table: harvest_yield.yield_table, id: 0)
}
