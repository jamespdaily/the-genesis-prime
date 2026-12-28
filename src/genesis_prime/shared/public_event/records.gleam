//// The public_event_run, public_event_goal and public_event_unit rows made into the records
//// the map's event rule runs (`data/world/public_event.Record`), and held to the client's rows.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/public_event.{
  type Record, type Start, type UnitRecord, Area, Brought, Circle, Clock,
  GoalRecord, Record, Stored, StoredElseBrought, UnitRecord, Zone,
}
import genesis_prime/shared/player/top_zone
import gleam/dict
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/set

/// A row of public_event_run.
pub type RunRow {
  RunRow(
    public_event_id: Int,
    start_kind: String,
    world_zone_id: Option(Int),
    x: Option(Float),
    z: Option(Float),
    radius: Option(Float),
    first_after_ms: Option(Int),
    every_ms: Option(Int),
    rest_ms: Int,
    reward_type: Int,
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
    level: Option(Int),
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
        // `list.group` holds each group last row first.
        dict.get(rows, run.public_event_id)
        |> result.unwrap([])
        |> list.reverse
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
        reward: reward(run.reward_type),
      )
    })
  case public_event.refusals(tables:, records:) {
    [] -> Ok(records)
    refusals -> Error(refusals)
  }
}

/// Where a player in the WorldZone, or in a zone inside it, takes part.
pub fn zone_start(
  tables tables: table_store.Tables,
  world_zone_id world_zone_id: Int,
) -> Start {
  Zone(
    world_zone_id:,
    zones: set.from_list(top_zone.zones_under(tables:, world_zone_id:)),
  )
}

/// The table's checks give each kind of start its columns, so a row without them is a bug.
fn start(tables: table_store.Tables, run: RunRow) -> Start {
  case run {
    RunRow(start_kind: "zone", world_zone_id: Some(zone), ..) ->
      zone_start(tables:, world_zone_id: zone)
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
    RunRow(..) -> panic as "a public_event_run row breaks its table's checks"
  }
}

/// The reward type of the client's number (`0x140687d40`).
fn reward(number: Int) -> event_medal.Kind {
  case number {
    0 -> event_medal.Unranked
    1 -> event_medal.Individual
    2 -> event_medal.Speed
    3 -> event_medal.Completion
    _ -> panic as "a public_event_run row breaks its table's checks"
  }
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
    level: row.level,
  )
}
