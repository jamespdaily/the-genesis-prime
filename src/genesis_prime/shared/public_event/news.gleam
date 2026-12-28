//// What a map tells one player about a public event: the map's event rule
//// (genesis_prime/map/public_event) makes it and the player's unit writes it as frames
//// (genesis_prime/shared/public_event/frame).

import genesis_prime/data/message/public_event_leave_reason.{
  type PublicEventLeaveReason,
}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Inactive, Succeeded,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, type WorldLocation2Id,
}
import genesis_prime/data/world/event_medal.{type Reward}
import gleam/list
import gleam/option.{type Option}
import gleam/pair

/// One piece of news.
pub type News {
  /// The player takes no part in the event: its tracker entry goes. `done` is the goals of a
  /// run the player finds finished, which no other news tells it.
  Left(
    event_id: PublicEventId,
    reason: PublicEventLeaveReason,
    done: List(PublicEventObjectiveId),
  )
  /// The player takes part in the event, as it stands.
  Joined(snapshot: Snapshot)
  /// An objective of an event the player takes part in changed.
  ObjectiveChanged(objective: ObjectiveNews)
  /// An event the player takes part in ended.
  Ended(end: End)
  /// The player's points in a dungeon's event it takes part in, which its medal bars show
  /// (`0x14068bd60`).
  PointsChanged(event_id: PublicEventId, points: Int)
  /// The unit `unit_id` belongs to the event and counts for these of its objectives.
  Marked(
    unit_id: Int,
    event_id: PublicEventId,
    objectives: List(PublicEventObjectiveId),
  )
}

/// An event as it stands.
pub type Snapshot {
  Snapshot(
    event_id: PublicEventId,
    /// The PublicEventTeam the player takes part for.
    team_id: Int,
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
    /// How many of them the ratio shows as done.
    counted: Int,
    /// The number it needs, sent where its row gives none and for an arrival goal, whose
    /// client shows how many it waits for; 0 sends none.
    dynamic_required: Int,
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
    /// Whether the event was won; else it failed.
    won: Bool,
    elapsed_ms: Int,
    /// Each objective with its status at the end.
    objectives: List(#(PublicEventObjectiveId, PublicEventObjectiveStatus)),
    /// An open-world event's, and a dungeon's that has medals; `None` for every other end.
    standing: Option(Standing),
  )
}

/// Who a player is, as an entry of 0x0D6's participants names it. The client names the row
/// by the realm and character id (`0x1405f1540`).
pub type Who {
  Who(
    unit_id: Int,
    realm_id: Int,
    character_id: Int,
    class_id: Int,
    path_id: Int,
  )
}

/// A player that was in an event when it ended, with its team and the points the kills owed
/// to it made. The client leaves out an entry whose team has no PublicEventTeam row
/// (`0x1405f0f90`), so the team is the one the player joined with.
pub type Participant {
  Participant(who: Who, team_id: Int, points: Int)
}

/// How an event's end stands for the player told. A dungeon's lists no participant.
pub type Standing {
  Standing(reward: Reward, own_points: Int, participants: List(Participant))
}

/// The objectives the news tells the player are done.
pub fn succeeded(news news: News) -> List(PublicEventObjectiveId) {
  told(news)
  |> list.filter(fn(one) { one.1 == Succeeded })
  |> list.map(pair.first)
}

/// The objectives the news tells the player have opened: each open, done or failed.
pub fn opened(news news: News) -> List(PublicEventObjectiveId) {
  told(news)
  |> list.filter(fn(one) { one.1 != Inactive })
  |> list.map(pair.first)
}

/// Each objective the news names, with the status it tells.
fn told(
  news: News,
) -> List(#(PublicEventObjectiveId, PublicEventObjectiveStatus)) {
  case news {
    Joined(snapshot:) ->
      list.map(snapshot.objectives, fn(one) { #(one.id, one.status) })
    ObjectiveChanged(objective:) -> [#(objective.id, objective.status)]
    Ended(end:) -> end.objectives
    Left(done:, ..) -> list.map(done, fn(id) { #(id, Succeeded) })
    PointsChanged(..) | Marked(..) -> []
  }
}
