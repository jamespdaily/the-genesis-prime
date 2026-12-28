//// The goals of the public events a player's unit is told of, held as its client holds them,
//// which the prerequisite types 118 and 119 read (`Prerequisite.prerequisiteTypeId.118`,
//// `.119`).
////
//// ```
//// news ─▶ told ─▶ event ─▶ goal ─▶ status, count word
//// ```
////
//// - A join takes the goals it names; one of an event already held changes nothing
////   (`0x1405f2ae0`).
//// - A changed goal is set when its event is held (0x132).
//// - A leave and an end forget the event (`0x1405f2e90`, `opcode.0xd6`).
//// - The client forgets every event at a map change (`0x1405f4df0`): a unit's state lasts
////   one stay on a map, so the next unit holds none.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Inactive,
}
import genesis_prime/data/table/id.{
  type PublicEventId, type PublicEventObjectiveId, PublicEventObjectiveId,
}
import genesis_prime/shared/public_event/news.{type News, type ObjectiveNews}
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// Each event held, with its goals.
pub opaque type Goals {
  Goals(events: Dict(PublicEventId, Dict(PublicEventObjectiveId, Goal)))
}

/// A goal as last told: the count is the word as sent.
type Goal {
  Goal(status: PublicEventObjectiveStatus, count: Int)
}

/// No event is held.
pub fn none() -> Goals {
  Goals(events: dict.new())
}

/// The goals after the news. `event_of` names the event of a changed goal, the one its
/// PublicEventObjective row names; a goal with no row changes nothing.
pub fn told(
  goals goals: Goals,
  news news: News,
  event_of event_of: fn(PublicEventObjectiveId) -> Result(PublicEventId, Nil),
) -> Goals {
  case news {
    news.Joined(snapshot:) ->
      case dict.has_key(goals.events, snapshot.event_id) {
        True -> goals
        False ->
          Goals(events: dict.insert(
            goals.events,
            snapshot.event_id,
            list.fold(snapshot.objectives, dict.new(), with_goal),
          ))
      }
    news.ObjectiveChanged(objective:) ->
      {
        use event_id <- result.try(event_of(objective.id))
        use held <- result.map(dict.get(goals.events, event_id))
        Goals(events: dict.insert(
          goals.events,
          event_id,
          with_goal(held, objective),
        ))
      }
      |> result.unwrap(goals)
    news.Left(event_id:, ..) -> forgotten(goals:, event_id:)
    news.Ended(end:) -> forgotten(goals:, event_id: end.event_id)
    news.PointsChanged(event_id:, ..) -> forgotten(goals:, event_id:)
    news.Marked(..) -> goals
  }
}

fn with_goal(
  held: Dict(PublicEventObjectiveId, Goal),
  objective: ObjectiveNews,
) -> Dict(PublicEventObjectiveId, Goal) {
  dict.insert(
    held,
    objective.id,
    Goal(status: objective.status, count: objective.count),
  )
}

/// The goals held that are open.
pub fn open(goals goals: Goals) -> List(PublicEventObjectiveId) {
  dict.values(goals.events)
  |> list.flat_map(fn(held) {
    dict.filter(held, fn(_, goal) { goal.status == Active }) |> dict.keys
  })
}

fn forgotten(goals goals: Goals, event_id event_id: PublicEventId) -> Goals {
  Goals(events: dict.delete(goals.events, event_id))
}

fn held_goal(
  goals goals: Goals,
  objective objective: Int,
) -> Result(Goal, Nil) {
  dict.values(goals.events)
  |> list.find_map(dict.get(_, PublicEventObjectiveId(objective)))
}

/// The status of the goal: a goal not held is inactive.
pub fn status(
  goals goals: Goals,
  objective objective: Int,
) -> PublicEventObjectiveStatus {
  held_goal(goals:, objective:)
  |> result.map(fn(goal) { goal.status })
  |> result.unwrap(Inactive)
}

/// Whether the goal is held and its count word, read as bits for a goal of any type, holds
/// the bit of the checklist index: none for an index below 0, and bit (index and 31)
/// otherwise (`0x1404a0650`, `0x1405f6b70`).
pub fn counted(
  goals goals: Goals,
  objective objective: Int,
  index index: Int,
) -> Bool {
  index >= 0
  && held_goal(goals:, objective:)
  |> result.map(fn(goal) {
    quest_row.has_flag(
      flags: goal.count,
      flag: int.bitwise_shift_left(1, int.bitwise_and(index, 31)),
    )
  })
  |> result.unwrap(False)
}
