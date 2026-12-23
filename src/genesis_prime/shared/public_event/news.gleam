//// What a map tells one player about a public event: the map's event rule
//// (genesis_prime/map/public_event) makes it and the player's unit writes it as frames
//// (genesis_prime/shared/public_event/frame).

import genesis_prime/data/message/public_event_leave_reason.{
  type PublicEventLeaveReason,
}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, type WorldLocation2Id,
}
import gleam/option.{type Option}

/// One piece of news.
pub type News {
  /// The player takes no part in the event: its tracker entry goes.
  Left(event_id: PublicEventId, reason: PublicEventLeaveReason)
  /// The player takes part in the event, as it stands.
  Joined(snapshot: Snapshot)
  /// An objective of an event the player takes part in changed.
  ObjectiveChanged(objective: ObjectiveNews)
  /// An event the player takes part in ended.
  Ended(end: End)
}

/// An event as it stands.
pub type Snapshot {
  Snapshot(
    event_id: PublicEventId,
    /// How long the run has gone on.
    elapsed_ms: Int,
    objectives: List(ObjectiveNews),
    /// Where the event is shown.
    places: List(WorldLocation2Id),
  )
}

/// An objective as it stands.
pub type ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId,
    status: PublicEventObjectiveStatus,
    count: Int,
    /// How many it needs.
    needed: Int,
    /// How long it has been open.
    elapsed_ms: Int,
    /// Where it is shown, `None` for nowhere.
    place: Option(WorldLocation2Id),
  )
}

/// How an event ended.
pub type End {
  End(
    event_id: PublicEventId,
    elapsed_ms: Int,
    /// Each objective with its status at the end.
    objectives: List(#(PublicEventObjectiveId, PublicEventObjectiveStatus)),
  )
}
