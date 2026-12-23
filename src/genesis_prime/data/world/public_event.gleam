//// The public events of a world as the client's tables hold them: each PublicEvent row of
//// the world with its objectives, the place and radius it stands at, how many each objective
//// needs and the TargetGroup of each kill objective. An objective that names an event with
//// no row belongs to no event and is not read.

import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, type WorldLocation2Id,
  WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event as event_table
import genesis_prime/data/table/public_event_objective as objective_table
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/target_group
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The PublicEventTeam row 1, "Public Team": the team every player of an open-world event
/// is on.
pub const public_team = 1

/// What kind of event a row is, by its `publicEventTypeEnum`.
pub type EventType {
  /// Type 0: an event of the open world.
  WorldEvent
  /// Type 11: a sub-event, of the open world too.
  SubEvent
  /// Any other type, by its number.
  OtherEventType(type_number: Int)
}

/// What an objective counts, by its `publicEventObjectiveTypeEnum`.
pub type ObjectiveType {
  /// Type 0: the kills of the units a TargetGroup holds.
  KillTargetGroup(targets: target_group.Tree)
  /// Type 13: nothing; it succeeds when its failure time has passed.
  TimedWin
  /// Any other type, by its number.
  OtherObjective(type_number: Int)
}

/// Where an event stands: a WorldLocation2 row, its place on the ground (x and z) and its
/// radius.
pub type Anchor {
  Anchor(world_location: WorldLocation2Id, x: Float, z: Float, radius: Float)
}

/// One PublicEventObjective row of an event.
pub type Objective {
  Objective(
    id: PublicEventObjectiveId,
    objective_type: ObjectiveType,
    /// `publicEventObjectiveFlags`.
    flags: Int,
    /// `publicEventTeamId`.
    team: Int,
    /// `publicEventObjectiveIdParent`, 0 for none.
    parent: Int,
    /// `liveEventIdCounter`, 0 for none.
    live_event: Int,
    /// The row's `count`: how many it needs.
    needed: Int,
    /// `failureTimeMs`, 0 for none.
    failure_time_ms: Int,
    /// `worldLocation2Id`; `None` for a row that names none.
    world_location: Option(WorldLocation2Id),
  )
}

/// One PublicEvent row of a world with its objectives, in the order of their ids.
pub type Event {
  Event(
    id: PublicEventId,
    event_type: EventType,
    /// `publicEventIdParent`, 0 for none.
    parent: Int,
    /// `liveEventIdLifetime`, 0 for none.
    live_event: Int,
    /// `minPlayerLevel`, 0 for none.
    min_level: Int,
    /// `failureTimeMs`, 0 for none.
    failure_time_ms: Int,
    /// The event's own `worldLocation2Id`, or else its first objective's; `None` when
    /// neither names one.
    anchor: Option(Anchor),
    objectives: List(Objective),
  )
}

/// The events of the world `world_id`, in the order of their rows. A WorldLocation2 row or a
/// TargetGroup row an event names that the tables lack crashes the load.
pub fn of_world(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> List(Event) {
  case
    list.filter(event_table.all(tables), fn(row) { row.world_id == world_id })
  {
    [] -> []
    rows -> {
      let objectives =
        list.group(objective_table.all(tables), fn(row) { row.public_event_id })
      list.map(rows, fn(row) {
        event(
          tables:,
          row:,
          objectives: dict.get(objectives, row.id)
            |> result.unwrap([])
            |> list.sort(fn(left, right) { int.compare(left.id, right.id) }),
        )
      })
    }
  }
}

fn event(
  tables tables: table_store.Tables,
  row row: event_table.PublicEvent,
  objectives objectives: List(objective_table.PublicEventObjective),
) -> Event {
  let place = case row.world_location2_id, objectives {
    0, [first, ..] -> first.world_location2_id
    own, _ -> own
  }
  Event(
    id: event_table.id(row),
    event_type: event_type(row.public_event_type_enum),
    parent: row.public_event_id_parent,
    live_event: row.live_event_id_lifetime,
    min_level: row.min_player_level,
    failure_time_ms: row.failure_time_ms,
    anchor: case place {
      0 -> None
      _ -> Some(anchor(tables:, place: WorldLocation2Id(place)))
    },
    objectives: list.map(objectives, fn(row) { objective(tables:, row:) }),
  )
}

fn event_type(number: Int) -> EventType {
  case number {
    0 -> WorldEvent
    11 -> SubEvent
    other -> OtherEventType(type_number: other)
  }
}

/// position0 and position2 are the ground's two axes; position1 is the height.
fn anchor(
  tables tables: table_store.Tables,
  place place: WorldLocation2Id,
) -> Anchor {
  case world_location2.get(tables:, id: place) {
    Ok(row) ->
      Anchor(
        world_location: place,
        x: row.position0,
        z: row.position2,
        radius: row.radius,
      )
    Error(Nil) -> panic as "the WorldLocation2 row an event names is there"
  }
}

fn objective(
  tables tables: table_store.Tables,
  row row: objective_table.PublicEventObjective,
) -> Objective {
  Objective(
    id: objective_table.id(row),
    objective_type: objective_type(tables:, row:),
    flags: row.public_event_objective_flags,
    team: row.public_event_team_id,
    parent: row.public_event_objective_id_parent,
    live_event: row.live_event_id_counter,
    needed: row.count,
    failure_time_ms: row.failure_time_ms,
    world_location: case row.world_location2_id {
      0 -> None
      _ -> Some(objective_table.world_location2_id(row))
    },
  )
}

/// A kill objective that names no group (objectId 0) gets a tree that holds no unit. The client
/// marks every unit for one (`PublicEventObjective.objectId.type_0`), which the server does not
/// run (genesis_prime/map/public_event).
fn objective_type(
  tables tables: table_store.Tables,
  row row: objective_table.PublicEventObjective,
) -> ObjectiveType {
  case row.public_event_objective_type_enum {
    0 -> {
      let rows = target_group.rows_of(tables:)
      case row.object_id == 0 || result.is_ok(rows(row.object_id)) {
        True ->
          KillTargetGroup(targets: target_group.load(
            group: row.object_id,
            rows:,
          ))
        False -> panic as "the TargetGroup a kill objective names has a row"
      }
    }
    13 -> TimedWin
    other -> OtherObjective(type_number: other)
  }
}
