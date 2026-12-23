//// The frame each piece of public event news is written as, each field as the client's
//// reader takes it (`data/message/schema.toml`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/public_event_end.{PublicEventEnd}
import genesis_prime/data/message/public_event_join.{PublicEventJoin}
import genesis_prime/data/message/public_event_leave.{PublicEventLeave}
import genesis_prime/data/message/public_event_objective.{PublicEventObjective}
import genesis_prime/data/message/public_event_objective_outcome.{
  PublicEventObjectiveOutcome,
}
import genesis_prime/data/message/public_event_objective_update.{
  type PublicEventObjectiveUpdate, PublicEventObjectiveUpdate,
}
import genesis_prime/data/message/public_event_stats.{PublicEventStats}
import genesis_prime/data/table/id.{type WorldLocation2Id}
import genesis_prime/data/world/public_event.{public_team}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/public_event/news.{type News, type ObjectiveNews}
import gleam/int
import gleam/list

/// The PublicEventObjective's resource pool 3: the objective shows none.
const no_resource_pool = 3

/// 0x0D6's end reason for an event that ran to its end.
const ran_to_its_end = 1

/// The frame that tells `news`.
pub fn of(news: News) -> Frame {
  case news {
    news.Left(event_id:, reason:) ->
      Frame(
        message_id: public_event_leave.message_id,
        body: bit_stream.must(
          PublicEventLeave(event_id: event_id.value, reason:),
          public_event_leave.encode,
        ),
      )
    news.Joined(snapshot:) ->
      Frame(
        message_id: public_event_join.message_id,
        body: bit_stream.must(
          PublicEventJoin(
            event_id: snapshot.event_id.value,
            team_id: public_team,
            elapsed_ms: snapshot.elapsed_ms,
            busy: 0,
            objectives: list.map(snapshot.objectives, update),
            world_location_ids: places(snapshot.places),
            reward_type: 0,
            bronze_threshold: 0,
            silver_threshold: 0,
            gold_threshold: 0,
            world_socket_id: 0,
          ),
          public_event_join.encode,
        ),
      )
    news.ObjectiveChanged(objective:) ->
      Frame(
        message_id: public_event_objective.message_id,
        body: bit_stream.must(
          PublicEventObjective(objective: update(objective)),
          public_event_objective.encode,
        ),
      )
    news.Ended(end:) ->
      Frame(
        message_id: public_event_end.message_id,
        body: bit_stream.must(
          PublicEventEnd(
            event_id: end.event_id.value,
            end_reason: ran_to_its_end,
            elapsed_ms: end.elapsed_ms,
            own_stats: PublicEventStats(mask: 0, values: []),
            teams: [],
            participants: [],
            objectives: list.map(end.objectives, fn(outcome) {
              PublicEventObjectiveOutcome(
                objective_id: { outcome.0 }.value,
                status: outcome.1,
              )
            }),
            reward_tier: 0,
            reward_type: 0,
            bronze_threshold: 0,
            silver_threshold: 0,
            gold_threshold: 0,
          ),
          public_event_end.encode,
        ),
      )
  }
}

/// The client shows `ratio` as the percentage done, so it is the count over the count needed.
fn update(objective: ObjectiveNews) -> PublicEventObjectiveUpdate {
  PublicEventObjectiveUpdate(
    objective_id: objective.id.value,
    status: objective.status,
    count: objective.count,
    dynamic_required: 0,
    ratio: float32.to_bits(
      value: int.to_float(objective.count) /. int.to_float(objective.needed),
    ),
    resource_pool: no_resource_pool,
    value: 0,
    busy: 0,
    elapsed_ms: objective.elapsed_ms,
    notification_mode: 0,
    world_location_ids: places([objective.place]),
    sockets: [],
  )
}

/// The ids of the places named: 0 names none.
fn places(places: List(WorldLocation2Id)) -> List(Int) {
  list.filter_map(places, fn(place) {
    case place.value {
      0 -> Error(Nil)
      id -> Ok(id)
    }
  })
}
