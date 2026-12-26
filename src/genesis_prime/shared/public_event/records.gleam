//// The public_event_run, public_event_goal and public_event_unit rows made into the records
//// the map's event rule runs (`data/world/public_event.Record`), and held to the client's rows.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/public_event.{
  type Record, type Start, type UnitRecord, Area, Brought, Circle, Clock,
  GoalRecord, Record, Stored, StoredElseBrought, UnitRecord, Zone,
}
import genesis_prime/shared/player/top_zone
import gleam/dict
import gleam/list
import gleam/option.{type Option, Some}
import gleam/set

/// A row of public_event_run.
pub type RunRow {
  RunRow(
    public_event_id: Int,
    start_kind: String,
    world_zone_id: Option(Int),
    x: Option(Float),
    y: Option(Float),
    z: Option(Float),
    radius: Option(Float),
    first_after_ms: Option(Int),
    every_ms: Option(Int),
    rest_ms: Int,
  )
}

/// A row of public_event_goal.
pub type GoalRow {
  GoalRow(
    public_event_id: Int,
    objective_id: Int,
    step: Int,
    needed: Bool,
    may_fail: Bool,
  )
}

/// A row of public_event_unit.
pub type UnitRow {
  UnitRow(
    public_event_id: Int,
    unit_number: Int,
    objective_id: Int,
    creature2_id: Int,
    origin: String,
    x: Float,
    y: Float,
    z: Float,
    facing: Float,
    faction_id: Option(Int),
  )
}

/// The records the rows make, in the runs' order, or why the client's rows refuse them.
pub fn select(
  runs runs: List(RunRow),
  goals goals: List(GoalRow),
  units units: List(UnitRow),
  tables tables: table_store.Tables,
) -> Result(List(Record), List(Refusal)) {
  let goals = list.group(goals, fn(row) { row.public_event_id })
  let units = list.group(units, fn(row) { row.public_event_id })
  let records =
    list.map(runs, fn(run) {
      let of = fn(rows: dict.Dict(Int, List(row))) {
        case dict.get(rows, run.public_event_id) {
          // `list.group` holds each group last row first.
          Ok(rows) -> list.reverse(rows)
          Error(Nil) -> []
        }
      }
      Record(
        event_id: PublicEventId(run.public_event_id),
        start: start(tables, run),
        rest_ms: run.rest_ms,
        goals: list.map(of(goals), fn(row: GoalRow) {
          GoalRecord(
            objective_id: PublicEventObjectiveId(row.objective_id),
            step: row.step,
            needed: row.needed,
            may_fail: row.may_fail,
          )
        }),
        units: list.map(of(units), unit),
      )
    })
  case public_event.refusals(tables:, records:) {
    [] -> Ok(records)
    refusals -> Error(refusals)
  }
}

/// The table's checks give each kind of start its columns, so a row without them is a bug.
fn start(tables: table_store.Tables, run: RunRow) -> Start {
  case run {
    RunRow(start_kind: "zone", world_zone_id: Some(zone), ..) ->
      Zone(world_zone_id: zone, zones: within(tables, zone))
    RunRow(start_kind: "area", x: Some(x), z: Some(z), radius: Some(radius), ..) ->
      Area(Circle(x:, z:, radius:))
    RunRow(
      start_kind: "clock",
      x: Some(x),
      z: Some(z),
      radius: Some(radius),
      first_after_ms: Some(first_after_ms),
      every_ms: Some(every_ms),
      ..,
    ) -> Clock(Circle(x:, z:, radius:), first_after_ms:, every_ms:)
    _ -> panic as "a public_event_run row breaks its table's checks"
  }
}

/// The zone and every zone inside it, as the WorldZone table's parents give them.
fn within(tables: table_store.Tables, zone: Int) -> set.Set(Int) {
  world_zone.all(tables)
  |> list.filter_map(fn(row) {
    case list.contains(top_zone.chain(tables:, world_zone_id: row.id), zone) {
      True -> Ok(row.id)
      False -> Error(Nil)
    }
  })
  |> set.from_list
}

fn unit(row: UnitRow) -> UnitRecord {
  UnitRecord(
    number: row.unit_number,
    objective_id: PublicEventObjectiveId(row.objective_id),
    creature_id: Creature2Id(row.creature2_id),
    origin: case row.origin {
      "spawned" -> Brought
      "stored" -> Stored
      "stored_or_spawned" -> StoredElseBrought
      _ -> panic as "a public_event_unit row breaks its table's checks"
    },
    x: row.x,
    y: row.y,
    z: row.z,
    facing: row.facing,
    faction_id: option.map(row.faction_id, Faction2Id),
  )
}
