//// The public events of a world as the client's tables hold them: each PublicEvent row of
//// the world with its objectives, the place and radius it stands at, how many each objective
//// needs and the TargetGroup of each kill objective. An objective that names an event with
//// no row belongs to no event and is not read.
////
//// What no client row gives of how an open-world event runs is a **record** of the server's
//// own (content tables, migration 0116): what starts it, its rest, the order of its goals
//// and the creatures it brings or uses. `refusals` holds each record to the client's rows.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type PublicEventId, type PublicEventObjectiveId,
  type WorldLocation2Id, Faction2Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event as event_table
import genesis_prime/data/table/public_event_objective as objective_table
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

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
  /// Types 0 and 14: the kills of the units a TargetGroup holds.
  KillTargetGroup(targets: target_group.Tree)
  /// Types 1, 8 and 15: the kills of the event's own units of the goal.
  KillOwnUnits
  /// Type 20: the same, and the client shows how many are left.
  Exterminate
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
    /// `publicEventObjectiveTypeSpecificFlags`.
    type_flags: Int,
    /// `publicEventTeamId`.
    team: Int,
    /// `publicEventObjectiveIdParent`, 0 for none.
    parent: Int,
    /// `liveEventIdCounter`, 0 for none.
    live_event: Int,
    /// The row's `count`: how many it needs.
    needed: Int,
    /// `medalPointValue`: what its success adds to a dungeon's points (`0x140690e80`).
    points: Int,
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
    /// `worldZoneId`, 0 for none.
    world_zone_id: Int,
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
  built(
    tables:,
    rows: list.filter(event_table.all(tables), fn(row) {
      row.world_id == world_id
    }),
  )
}

/// The events of these ids, in their order, each with its objectives; an id with no row is
/// left out.
pub fn of_ids(
  tables tables: table_store.Tables,
  ids ids: List(PublicEventId),
) -> List(Event) {
  built(
    tables:,
    rows: list.filter_map(ids, fn(id) { event_table.get(tables:, id:) }),
  )
}

/// The event of each row with its objectives, the objective table read once.
fn built(
  tables tables: table_store.Tables,
  rows rows: List(event_table.PublicEvent),
) -> List(Event) {
  case rows {
    [] -> []
    _ -> {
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
    world_zone_id: row.world_zone_id,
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

/// Where the WorldLocation2 row `place` lies on the ground; a missing row crashes.
/// position0 and position2 are the ground's two axes; position1 is the height.
pub fn anchor(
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
    type_flags: row.public_event_objective_type_specific_flags,
    team: row.public_event_team_id,
    parent: row.public_event_objective_id_parent,
    live_event: row.live_event_id_counter,
    needed: row.count,
    points: row.medal_point_value,
    failure_time_ms: row.failure_time_ms,
    world_location: case row.world_location2_id {
      0 -> None
      _ -> Some(objective_table.world_location2_id(row))
    },
  )
}

/// The PublicEventObjective type of a goal done by a talk to a unit of its TargetGroup
/// (TalkTo, `0x1405f5860`).
pub const talk_to_type = 17

/// A kill objective that names no group (objectId 0) gets a tree that holds no unit. The client
/// marks every unit for one (`PublicEventObjective.objectId.type_0`), which the server does not
/// run (genesis_prime/map/public_event).
fn objective_type(
  tables tables: table_store.Tables,
  row row: objective_table.PublicEventObjective,
) -> ObjectiveType {
  case row.public_event_objective_type_enum {
    0 | 14 -> {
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
    1 | 8 | 15 -> KillOwnUnits
    13 -> TimedWin
    20 -> Exterminate
    other -> OtherObjective(type_number: other)
  }
}

/// What starts an open-world event, and where a player takes part in it.
pub type Start {
  /// A player comes into the circle; the circle is who takes part.
  Area(circle: Circle)
  /// A player comes into one of these WorldZones, the record's zone and those inside it.
  Zone(world_zone_id: Int, zones: Set(Int))
  /// A clock, while a player is on the map; the circle is who takes part.
  Clock(circle: Circle, first_after_ms: Int, every_ms: Int)
}

/// A place on the ground and how far round it an event reaches.
pub type Circle {
  Circle(x: Float, z: Float, radius: Float)
}

/// Whether the place on the ground is within `radii` radii of the circle's centre.
pub fn inside(
  circle: Circle,
  x x: Float,
  z z: Float,
  radii radii: Float,
) -> Bool {
  let east = x -. circle.x
  let north = z -. circle.z
  let limit = circle.radius *. radii
  east *. east +. north *. north <=. limit *. limit
}

/// Where a unit of a record comes from.
pub type Origin {
  /// The event brings a creature and takes it away.
  Brought
  /// A creature the world stores, which the event uses while it runs.
  Stored
  /// The stored creature while it stands, else one the event brings.
  StoredElseBrought
}

/// How far a stored spawn may lie from a record's stored unit, on each ground axis: the
/// record holds the spawn's own place, which a 32-bit float carries.
const stored_unit_reach = 0.1

/// Whether `place` is the unit's own on the ground. Height is not compared, since a creature
/// is put on the ground at load.
pub fn stands_at(unit unit: UnitRecord, place place: Place) -> Bool {
  float.absolute_value(start_place.x(place) -. unit.x) <. stored_unit_reach
  && float.absolute_value(start_place.z(place) -. unit.z) <. stored_unit_reach
}

/// One creature of an event, at its place.
pub type UnitRecord {
  UnitRecord(
    /// Its number within its event.
    number: Int,
    /// The goal it is asked for with.
    objective_id: PublicEventObjectiveId,
    creature_id: Creature2Id,
    origin: Origin,
    x: Float,
    y: Float,
    z: Float,
    facing: Float,
    /// The level the event's own creature stands at in place of its row's `minLevel`.
    level: Option(Int),
  )
}

/// How the server runs one objective of an event.
pub type GoalRecord {
  GoalRecord(
    objective_id: PublicEventObjectiveId,
    /// It opens once every needed goal of an earlier step has succeeded; from 1.
    step: Int,
    /// Whether the event waits for it.
    needed: Bool,
    /// Whether the event goes on when it fails.
    may_fail: Bool,
  )
}

/// How one open-world event runs.
pub type Record {
  Record(
    event_id: PublicEventId,
    start: Start,
    rest_ms: Int,
    goals: List(GoalRecord),
    units: List(UnitRecord),
    reward: event_medal.Kind,
  )
}

/// The team of a faction in an event that has teams: which of the client's "Red" and "Blue"
/// teams is whose is worked out from the zones of their events, a guess.
pub const exile_team = 3

pub const dominion_team = 2

/// The teams of the PublicEventTeam table a player takes part for: every player of an event
/// with no other, and one of the two faction teams ("Red" and "Blue") of an event whose
/// objectives name them.
pub const faction_teams = [dominion_team, exile_team]

/// The numbers of the units that count for the objective: a kill of a group takes every unit of
/// the group, every other kind the units asked for with it, and a timed win none. A kill of a
/// group with no unit counts the kills of any creature of the group (event 401).
pub fn counting(
  tables tables: table_store.Tables,
  objective objective: Objective,
  units units: List(UnitRecord),
) -> List(Int) {
  list.filter(units, fn(unit) {
    case objective.objective_type {
      KillTargetGroup(targets:) ->
        target_group.holds(targets, creature_unit(tables, unit.creature_id))
      KillOwnUnits | Exterminate -> unit.objective_id == objective.id
      TimedWin | OtherObjective(..) -> False
    }
  })
  |> list.map(fn(unit) { unit.number })
}

/// The unit a creature is to a TargetGroup, as its Creature2 row gives it.
fn creature_unit(
  tables: table_store.Tables,
  creature_id: Creature2Id,
) -> target_group.Unit {
  case creature2.get(tables:, id: creature_id) {
    Ok(row) ->
      target_group.Unit(
        creature_id:,
        faction_id: Faction2Id(row.faction_id),
        unit_race_id: creature2.unit_race_id(row),
        set_id: 0,
      )
    Error(Nil) -> panic as "a record's creature was held to its Creature2 row"
  }
}

/// The records' table as a refusal names it.
pub const run_table = "public_event_run"

/// Each record held to the client's rows: a refusal for each thing the rows refuse.
pub fn refusals(
  tables tables: table_store.Tables,
  records records: List(Record),
) -> List(Refusal) {
  let events =
    of_ids(tables:, ids: list.map(records, fn(record) { record.event_id }))
    |> list.map(fn(event) { #(event.id, event) })
    |> dict.from_list
  list.flat_map(records, fn(record) {
    let named = fn(rule) {
      Refusal(table: run_table, row: RowId(record.event_id.value), rule:)
    }
    case dict.get(events, record.event_id) {
      Error(Nil) -> [named("the client's tables hold no such event")]
      Ok(event) -> list.map(record_refusals(tables:, event:, record:), named)
    }
  })
}

fn record_refusals(
  tables tables: table_store.Tables,
  event event: Event,
  record record: Record,
) -> List(String) {
  let kind = case event.event_type {
    WorldEvent | SubEvent -> []
    OtherEventType(..) -> ["it is no open-world event"]
  }
  let zone = case record.start {
    Zone(world_zone_id:, ..) ->
      case world_zone_id == event.world_zone_id {
        True -> []
        False -> ["its zone is not the event's WorldZone"]
      }
    Area(..) | Clock(..) -> []
  }
  let missing =
    list.filter(record.units, fn(unit) {
      result.is_error(creature2.get(tables:, id: unit.creature_id))
    })
  let creatures =
    list.map(missing, fn(unit) {
      "unit "
      <> int.to_string(unit.number)
      <> " is a creature with no Creature2 row"
    })
  // What counts is asked of the creatures' rows, so only units that have one are looked at.
  let units =
    list.filter(record.units, fn(unit) { !list.contains(missing, unit) })
  let goals =
    list.flat_map(record.goals, fn(goal) {
      goal_refusals(tables:, event:, record:, units:, goal:)
    })
  let unused =
    list.filter_map(units, fn(unit) {
      let counted =
        list.any(record.goals, fn(goal) {
          goal.objective_id == unit.objective_id
        })
        && case objective_of(event, unit.objective_id) {
          Ok(objective) -> counting(tables:, objective:, units: [unit]) != []
          Error(Nil) -> False
        }
      case counted {
        True -> Error(Nil)
        False ->
          Ok(
            "unit "
            <> int.to_string(unit.number)
            <> " does not count for the goal it is asked for with",
          )
      }
    })
  let outside =
    list.filter_map(record.units, fn(unit) {
      case record.start {
        Area(circle:) | Clock(circle:, ..) ->
          case inside(circle, x: unit.x, z: unit.z, radii: 1.0) {
            True -> Error(Nil)
            False ->
              Ok(
                "unit "
                <> int.to_string(unit.number)
                <> " stands outside its circle",
              )
          }
        Zone(..) -> Error(Nil)
      }
    })
  list.flatten([kind, zone, creatures, outside, goals, unused])
}

fn objective_of(
  event: Event,
  id: PublicEventObjectiveId,
) -> Result(Objective, Nil) {
  list.find(event.objectives, fn(objective) { objective.id == id })
}

fn goal_refusals(
  tables tables: table_store.Tables,
  event event: Event,
  record record: Record,
  units units: List(UnitRecord),
  goal goal: GoalRecord,
) -> List(String) {
  let named = fn(text) {
    ["objective " <> int.to_string(goal.objective_id.value) <> " " <> text]
  }
  case objective_of(event, goal.objective_id) {
    Error(Nil) -> named("is not the event's")
    Ok(objective) -> {
      let count = list.length(counting(tables:, objective:, units:))
      // Two teams' goals share their units, so each counts what both count.
      let team_of_record =
        list.contains(faction_teams, objective.team)
        || objective.team == public_team
      use <- bool.guard(
        when: !team_of_record,
        return: named("is of a team no player takes part for"),
      )
      case objective.objective_type {
        OtherObjective(..) -> named("is of a type that is not run")
        TimedWin ->
          case objective.failure_time_ms > 0 {
            True -> []
            False -> named("is a timed win with no time")
          }
        // A record with no unit counts the world's creatures (event 401).
        KillTargetGroup(..) if objective.needed > 0 && record.units == [] -> []
        KillTargetGroup(..) | KillOwnUnits | Exterminate ->
          case count, objective.needed {
            0, _ -> named("has no unit that counts for it")
            _, 0 -> []
            _, needed if count == needed -> []
            _, needed ->
              named(
                "needs "
                <> int.to_string(needed)
                <> " and "
                <> int.to_string(count)
                <> " units count for it",
              )
          }
      }
    }
  }
}
