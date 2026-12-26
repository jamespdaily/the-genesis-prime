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
import genesis_prime/data/message/public_event_unit_mark.{
  type PublicEventUnitMark, PublicEventUnitMark,
}
import genesis_prime/data/message/public_event_unit_mark_kind.{
  type PublicEventUnitMarkKind,
}
import genesis_prime/data/message/unit_public_events.{UnitPublicEvents}
import genesis_prime/data/table/id.{type WorldLocation2Id}
import genesis_prime/data/world/dungeon_event
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/public_event/news.{type News, type ObjectiveNews}
import gleam/int
import gleam/list
import gleam/option

/// The PublicEventObjective's resource pool 3: the objective shows none.
const no_resource_pool = 3

/// 0x0D6's end reasons for an event that succeeded and one that failed: guesses from 0x113's
/// leave reasons, where 1 is a complete success and 2 a failure, since the client's names for
/// this field are not proved (`opcode.0xd6`).
const succeeded = 1

const failed = 2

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
    news.Joined(snapshot:) -> {
      let medals = dungeon_event.medals(snapshot.event_id)
      Frame(
        message_id: public_event_join.message_id,
        body: bit_stream.must(
          PublicEventJoin(
            event_id: snapshot.event_id.value,
            team_id: snapshot.team_id,
            elapsed_ms: snapshot.elapsed_ms,
            busy: 0,
            objectives: list.map(snapshot.objectives, update),
            world_location_ids: ids(snapshot.places),
            reward_type: 0,
            bronze_threshold: medals.bronze,
            silver_threshold: medals.silver,
            gold_threshold: medals.gold,
            world_socket_id: 0,
          ),
          public_event_join.encode,
        ),
      )
    }
    news.ObjectiveChanged(objective:) ->
      Frame(
        message_id: public_event_objective.message_id,
        body: bit_stream.must(
          PublicEventObjective(objective: update(objective)),
          public_event_objective.encode,
        ),
      )
    news.Ended(end:) -> {
      let medals = dungeon_event.medals(end.event_id)
      Frame(
        message_id: public_event_end.message_id,
        body: bit_stream.must(
          PublicEventEnd(
            event_id: end.event_id.value,
            end_reason: case end.won {
              True -> succeeded
              False -> failed
            },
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
            bronze_threshold: medals.bronze,
            silver_threshold: medals.silver,
            gold_threshold: medals.gold,
          ),
          public_event_end.encode,
        ),
      )
    }
    news.Marked(unit_id:, event_id:, objectives:) ->
      Frame(
        message_id: unit_public_events.message_id,
        body: bit_stream.must(
          UnitPublicEvents(unit_id:, marks: [
            mark(event_id.value, public_event_unit_mark_kind.PublicEventMark),
            ..list.map(objectives, fn(objective) {
              mark(
                objective.value,
                public_event_unit_mark_kind.PublicEventObjectiveMark,
              )
            })
          ]),
          unit_public_events.encode,
        ),
      )
  }
}

fn mark(id: Int, kind: PublicEventUnitMarkKind) -> PublicEventUnitMark {
  PublicEventUnitMark(id:, kind:)
}

/// The client shows `ratio` as the percentage done, so it is the count over the count needed.
fn update(objective: ObjectiveNews) -> PublicEventObjectiveUpdate {
  PublicEventObjectiveUpdate(
    objective_id: objective.id.value,
    status: objective.status,
    count: objective.count,
    dynamic_required: objective.dynamic_required,
    ratio: float32.to_bits(
      value: int.to_float(objective.count) /. int.to_float(objective.needed),
    ),
    resource_pool: no_resource_pool,
    value: 0,
    busy: 0,
    elapsed_ms: objective.elapsed_ms,
    notification_mode: 0,
    world_location_ids: ids(option.values([objective.place])),
    sockets: [],
  )
}

fn ids(places: List(WorldLocation2Id)) -> List(Int) {
  list.map(places, fn(place) { place.value })
}
