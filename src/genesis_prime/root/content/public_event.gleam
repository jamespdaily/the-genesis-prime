//// The public_event_run, public_event_goal and public_event_unit tables as the server reads
//// them at start: a query each, the rows handed to the pure check
//// (genesis_prime/shared/public_event/records `select`), and the records put into one
//// persistent term under the load's key.
////
//// - **The queries** are `sql/load_public_event_*.sql`, run by the load's own pool before the
////   tree starts; nothing queries the tables during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/public_event.{type Record}
import genesis_prime/root/content/sql
import genesis_prime/shared/public_event/records.{
  type GoalRow, type RunRow, type UnitRow, GoalRow, RunRow, UnitRow,
}
import gleam/list
import gleam/result
import pog

/// Every run row, in event order, or why the query failed.
pub fn runs(db db: pog.Connection) -> Result(List(RunRow), pog.QueryError) {
  sql.load_public_event_runs(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      RunRow(
        public_event_id: row.public_event_id,
        start_kind: row.start_kind,
        world_zone_id: row.world_zone_id,
        x: row.x,
        z: row.z,
        radius: row.radius,
        first_after_ms: row.first_after_ms,
        every_ms: row.every_ms,
        rest_ms: row.rest_ms,
        reward_type: row.reward_type,
      )
    })
  })
}

/// Every goal row, in event and objective order, or why the query failed.
pub fn goals(db db: pog.Connection) -> Result(List(GoalRow), pog.QueryError) {
  sql.load_public_event_goals(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      GoalRow(
        public_event_id: row.public_event_id,
        objective_id: row.objective_id,
        step: row.step,
        needed: row.needed,
        may_fail: row.may_fail,
      )
    })
  })
}

/// Every unit row, in event and unit order, or why the query failed.
pub fn units(db db: pog.Connection) -> Result(List(UnitRow), pog.QueryError) {
  sql.load_public_event_units(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      UnitRow(
        public_event_id: row.public_event_id,
        unit_number: row.unit_number,
        objective_id: row.objective_id,
        creature2_id: row.creature2_id,
        origin: row.origin,
        x: row.x,
        y: row.y,
        z: row.z,
        facing: row.facing,
        level: row.level,
      )
    })
  })
}

/// Writes the records under the key, once.
pub fn put(key key: Key, records records: List(Record)) -> Nil {
  store.put_content(key:, table: public_event.run_table, id: 0, value: records)
}

/// The records the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn records(key key: Key) -> List(Record) {
  store.content(key:, table: public_event.run_table, id: 0)
}
