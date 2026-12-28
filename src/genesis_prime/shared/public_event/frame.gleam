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
import genesis_prime/data/message/public_event_own_stats.{PublicEventOwnStats}
import genesis_prime/data/message/public_event_participant_stats.{
  type PublicEventParticipantStats, PublicEventParticipantStats,
}
import genesis_prime/data/message/public_event_stats.{
  type PublicEventStats, PublicEventStats,
}
import genesis_prime/data/message/public_event_unit_mark.{PublicEventUnitMark}
import genesis_prime/data/message/public_event_unit_mark_kind
import genesis_prime/data/message/unit_public_events.{UnitPublicEvents}
import genesis_prime/data/table/id.{type WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/event_medal
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, type Participant, Standing,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}

/// The PublicEventObjective's resource pool 3: the objective shows none.
const no_resource_pool = 3

/// 0x0D6's end reasons for an event that succeeded and one that failed, the numbers of
/// 0x113's leave reasons (`lua.PublicEventTracker.OnPublicEventEnd`).
const succeeded = 1

const failed = 2

/// The stat ids of a participant's contribution and of the player's medal points, each the
/// bit of the mask that says it is held (`0x14007b930`). The results window shows 0 for each
/// stat left out.
const contributions = 6

const medal_points = 13

/// The frame that tells `news`, an event's medals as the tables' load has them.
pub fn of(tables tables: table_store.Tables, news news: News) -> Frame {
  case news {
    news.Left(event_id:, reason:, ..) ->
      Frame(
        message_id: public_event_leave.message_id,
        body: bit_stream.must(
          PublicEventLeave(event_id: event_id.value, reason:),
          public_event_leave.encode,
        ),
      )
    news.Joined(snapshot:) -> {
      let medals = dungeon_event.medals(tables:, event_id: snapshot.event_id)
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
      let medals = dungeon_event.medals(tables:, event_id: end.event_id)
      // The results window of an open-world event needs a participant
      // (`lua.PublicEventStats.InitializeZombie`). A dungeon's end lists none.
      let #(own_stats, participants, reward_tier, reward_type) = case
        end.standing
      {
        None -> #(PublicEventStats(mask: 0, values: []), [], 0, 0)
        Some(Standing(reward:, own_points:, participants:)) -> #(
          case reward.kind {
            event_medal.Script -> one_stat(medal_points, own_points)
            event_medal.Unranked
            | event_medal.Individual
            | event_medal.Speed
            | event_medal.Completion -> one_stat(contributions, own_points)
          },
          list.map(participants, participant),
          event_medal.tier_number(reward.tier),
          event_medal.kind_number(reward.kind),
        )
      }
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
            own_stats:,
            teams: [],
            participants:,
            objectives: list.map(end.objectives, fn(outcome) {
              PublicEventObjectiveOutcome(
                objective_id: { outcome.0 }.value,
                status: outcome.1,
              )
            }),
            reward_tier:,
            reward_type:,
            bronze_threshold: medals.bronze,
            silver_threshold: medals.silver,
            gold_threshold: medals.gold,
          ),
          public_event_end.encode,
        ),
      )
    }
    news.PointsChanged(event_id:, points:) ->
      Frame(
        message_id: public_event_own_stats.message_id,
        body: bit_stream.must(
          PublicEventOwnStats(
            event_id: event_id.value,
            stats: one_stat(medal_points, points),
          ),
          public_event_own_stats.encode,
        ),
      )
    news.Marked(unit_id:, event_id:, objectives:) ->
      Frame(
        message_id: unit_public_events.message_id,
        body: bit_stream.must(
          UnitPublicEvents(unit_id:, marks: [
            PublicEventUnitMark(
              id: event_id.value,
              kind: public_event_unit_mark_kind.PublicEventMark,
            ),
            ..list.map(objectives, fn(objective) {
              PublicEventUnitMark(
                id: objective.value,
                kind: public_event_unit_mark_kind.PublicEventObjectiveMark,
              )
            })
          ]),
          unit_public_events.encode,
        ),
      )
  }
}

/// The stats block that holds the stat `id` and no other.
fn one_stat(id: Int, value: Int) -> PublicEventStats {
  PublicEventStats(mask: int.bitwise_shift_left(1, id), values: [value])
}

fn participant(taken: Participant) -> PublicEventParticipantStats {
  PublicEventParticipantStats(
    team_id: taken.team_id,
    unit_id: taken.who.unit_id,
    realm_id: taken.who.realm_id,
    character_id: taken.who.character_id,
    class_id: taken.who.class_id,
    path_id: taken.who.path_id,
    stats: one_stat(contributions, taken.points),
  )
}

/// The client shows `ratio` as the percentage done, so it is the number counted over the
/// number needed. The count sent beside it is what the goal's type shows, which may be a
/// mask or the number left.
fn update(objective: ObjectiveNews) -> PublicEventObjectiveUpdate {
  PublicEventObjectiveUpdate(
    objective_id: objective.id.value,
    status: objective.status,
    count: objective.count,
    dynamic_required: objective.dynamic_required,
    ratio: float32.to_bits(
      value: int.to_float(objective.counted) /. int.to_float(objective.needed),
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
