//// What a player is told of the client's PublicEvent 401 ("Zombie Invasion"), for the tests
//// of its rule and of the map that runs it: objective 1665, a kill, and objective 1666, a
//// timed win of one, both shown at WorldLocation2 18766, where the event is shown too.

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active,
}
import genesis_prime/data/table/id.{
  PublicEventId, PublicEventObjectiveId, WorldLocation2Id,
}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, Left, ObjectiveNews, Snapshot,
}
import gleam/option.{Some}

/// The kill objective as it stands, with `needed` kills to make.
pub fn kill_news(
  status status: PublicEventObjectiveStatus,
  count count: Int,
  needed needed: Int,
  elapsed_ms elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1665),
    status:,
    count:,
    needed:,
    elapsed_ms:,
    place: Some(WorldLocation2Id(18_766)),
  )
}

/// The timed win as it stands.
pub fn timed_news(
  status status: PublicEventObjectiveStatus,
  count count: Int,
  elapsed_ms elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1666),
    status:,
    count:,
    needed: 1,
    elapsed_ms:,
    place: Some(WorldLocation2Id(18_766)),
  )
}

pub fn leave() -> News {
  Left(event_id: PublicEventId(401), reason: LeftArea)
}

/// The leave and the join a player is sent, with the run's progress.
pub fn leave_then_join(
  elapsed_ms elapsed_ms: Int,
  objectives objectives: List(ObjectiveNews),
) -> List(News) {
  [
    leave(),
    Joined(
      Snapshot(event_id: PublicEventId(401), elapsed_ms:, objectives:, places: [
        WorldLocation2Id(18_766),
      ]),
    ),
  ]
}

/// The join of a run that has not counted anything, `elapsed_ms` after it started.
pub fn fresh_join(
  needed needed: Int,
  elapsed_ms elapsed_ms: Int,
) -> List(News) {
  leave_then_join(elapsed_ms:, objectives: [
    kill_news(status: Active, count: 0, needed:, elapsed_ms:),
    timed_news(status: Active, count: 0, elapsed_ms:),
  ])
}
