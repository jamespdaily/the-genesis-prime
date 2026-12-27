//// The goals of the public events a player's unit is told of, held as its client holds them,
//// which the prerequisite types 118 and 119 read (`Prerequisite.prerequisiteTypeId.118`,
//// `.119`).

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Inactive,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId,
}
import genesis_prime/shared/public_event/news.{type News}

/// Each event's goals.
pub opaque type Goals {
  Goals
}

/// No event is held.
pub fn none() -> Goals {
  Goals
}

/// The goals after the news.
pub fn told(
  goals goals: Goals,
  news _news: News,
  event_of _event_of: fn(PublicEventObjectiveId) -> Result(PublicEventId, Nil),
) -> Goals {
  goals
}

/// The status of the goal.
pub fn status(
  goals _goals: Goals,
  objective _objective: Int,
) -> PublicEventObjectiveStatus {
  Inactive
}

/// Whether the goal counts the bit of the checklist index.
pub fn counted(
  goals _goals: Goals,
  objective _objective: Int,
  index _index: Int,
) -> Bool {
  False
}
