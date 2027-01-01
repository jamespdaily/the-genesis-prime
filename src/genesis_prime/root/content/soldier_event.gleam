//// The Soldier events' tables as the server reads them at start: one query for each. The rows
//// go to the pure check (genesis_prime/data/world/soldier_event `select`), and the events are
//// put under the load's key, where tables that name the key read them.
////
//// ```
//// content.load ─▶ rows(db) ─▶ soldier_event.select ─▶ put(key, events)
//// ```
////
//// The queries are `sql/load_soldier_events.sql`, `sql/load_soldier_event_attackers.sql` and
//// `sql/load_soldier_event_defended.sql`.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/soldier_event.{
  type AttackerRow, type DefendedRow, type EventRow, type Events, AttackerRow,
  DefendedRow, EventRow,
}
import genesis_prime/root/content/sql
import gleam/list
import gleam/result
import pog

/// Every row of the three tables, in key order, or why a query failed.
pub fn rows(
  db db: pog.Connection,
) -> Result(
  #(List(EventRow), List(AttackerRow), List(DefendedRow)),
  pog.QueryError,
) {
  use events <- result.try(sql.load_soldier_events(db))
  use attackers <- result.try(sql.load_soldier_event_attackers(db))
  use defended <- result.map(sql.load_soldier_event_defended(db))
  #(
    list.map(events.rows, fn(row) {
      EventRow(
        event_id: row.event_id,
        starter_creature_id: row.starter_creature_id,
        pause_ms: row.pause_ms,
        attacks: row.attacks,
      )
    }),
    list.map(attackers.rows, fn(row) {
      AttackerRow(
        event_id: row.event_id,
        wave_index: row.wave_index,
        creature_id: row.creature_id,
        level: row.level,
        world_id: row.world_id,
        world_zone_id: row.world_zone_id,
        x: row.x,
        y: row.y,
        z: row.z,
        boss: row.boss,
      )
    }),
    list.map(defended.rows, fn(row) {
      DefendedRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        level: row.level,
        world_id: row.world_id,
        world_zone_id: row.world_zone_id,
        x: row.x,
        y: row.y,
        z: row.z,
        health_share: row.health_share,
      )
    }),
  )
}

/// Puts the events under the key, once.
pub fn put(key key: Key, events events: Events) -> Nil {
  store.put_content(
    key:,
    table: soldier_event.content_table,
    id: 0,
    value: events,
  )
}
