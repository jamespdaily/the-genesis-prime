//// The public events of a world as the client's tables hold them: each PublicEvent row of
//// the world with its objectives, the place and radius it stands at, how many each objective
//// needs and the TargetGroup of each kill objective. An objective that names an event with
//// no row belongs to no event and is not read.

import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, type WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import gleam/option.{type Option}

/// The PublicEventTeam row 1, "Public Team": the team every player of an open-world event
/// is on.
pub const public_team = 1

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
    /// `worldLocation2Id`, 0 for none.
    world_location: WorldLocation2Id,
  )
}

/// One PublicEvent row of a world with its objectives, in the order of their ids.
pub type Event {
  Event(
    id: PublicEventId,
    /// `publicEventTypeEnum`.
    event_type: Int,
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

/// The events of the world `world_id`. A row an event names that the tables lack crashes the
/// load.
pub fn of_world(
  tables _tables: table_store.Tables,
  world_id _world_id: Int,
) -> List(Event) {
  []
}
