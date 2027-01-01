//// The cave_entrance, teleporter_pad and step_on_spell tables as the server reads them at
//// start: one query for every row of each (a cave's with its two pads' spawns), the rows
//// handed to the pure checks (genesis_prime/unit/movement/pad `select`, `select_teleporters`,
//// `select_step_ons`), and what they make put into one persistent term under the load's key,
//// as the other content tables are (genesis_prime/root/content/content).

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/cave_pads.{type Pads}
import genesis_prime/root/content/sql
import genesis_prime/unit/movement/pad.{
  type Row, type StepOnRow, type TeleporterRow, Row, StepOnRow, TeleporterRow,
}
import gleam/list
import gleam/option.{None}
import gleam/result
import pog

/// The table's name in the log and in a term.
pub const table = pad.table

/// Every row of the cave_entrance table, in event order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  sql.load_cave_entrances(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      Row(
        public_event_id: row.public_event_id,
        arrival_world_location2_id: row.arrival_world_location2_id,
        surface_spawn_id: row.surface_spawn_id,
        surface_world_id: row.surface_world_id,
        surface_zone_id: row.surface_zone_id,
        surface_x: row.surface_x,
        surface_y: row.surface_y,
        surface_z: row.surface_z,
        cave_spawn_id: row.cave_spawn_id,
        cave_world_id: row.cave_world_id,
      )
    })
  })
}

/// Every row of the teleporter_pad table, in the order of the pad's marker, or why the
/// query failed.
pub fn teleporter_rows(
  db db: pog.Connection,
) -> Result(List(TeleporterRow), pog.QueryError) {
  sql.load_teleporter_pads(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      TeleporterRow(
        from_world_location2_id: row.from_world_location2_id,
        to_world_location2_id: row.to_world_location2_id,
        faction_id: None,
      )
    })
  })
}

/// Every row of the step_on_spell table, in the order of the creature, or why the query
/// failed.
pub fn step_on_rows(
  db db: pog.Connection,
) -> Result(List(StepOnRow), pog.QueryError) {
  sql.load_step_on_spells(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      StepOnRow(
        creature_id: row.creature_id,
        spell4_id: row.spell4_id,
        height: row.height,
        radius: row.radius,
      )
    })
  })
}

/// Writes the pads under the key, once.
pub fn put(key key: Key, pads pads: Pads) -> Nil {
  store.put_content(key:, table:, id: 0, value: pads)
}

/// The pads the load put under the key. The load puts the term before the tree starts, so a
/// reader that finds none is a bug and crashes.
pub fn pads(key key: Key) -> Pads {
  store.content(key:, table:, id: 0)
}
