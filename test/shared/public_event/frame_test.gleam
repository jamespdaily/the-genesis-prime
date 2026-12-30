//// The frames of the public event news. No captured vector holds these messages, so each
//// field and its order are the client's readers' as `data/message/schema.toml` records
//// them: the join is written here bit by bit, and the others are read back with the
//// generated decoders. The values no news carries are those the server sends: team 1, an
//// objective's resource pool 3 and no dynamic count, an end reason of 1, and no stats,
//// team, participant, reward or socket. A dungeon's event carries the points of its
//// medals, the server's choice, and every other event 0.

import genesis_prime/data/message/bit_stream.{type Writer}
import genesis_prime/data/message/public_event_end
import genesis_prime/data/message/public_event_join
import genesis_prime/data/message/public_event_leave
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective
import genesis_prime/data/message/public_event_objective_outcome.{
  PublicEventObjectiveOutcome,
}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/message/public_event_objective_update.{
  PublicEventObjectiveUpdate,
}
import genesis_prime/data/message/public_event_participant_stats.{
  PublicEventParticipantStats,
}
import genesis_prime/data/message/public_event_stats.{PublicEventStats}
import genesis_prime/data/table/id.{
  PublicEventId, PublicEventObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/event_medal.{Gold, Reward, Script, Silver, Speed}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/public_event/frame as public_event_frame
import genesis_prime/shared/public_event/news.{
  End, Ended, Joined, Left, Marked, ObjectiveChanged, ObjectiveNews, Participant,
  Snapshot, Standing, Who,
}
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import tools/owned_test

/// 1 of 25 as a 32-bit float's bits.
const one_of_25 = 0x3D23D70A

/// One objective update of the join, field by field in the reader's order.
fn update(
  writer: Writer,
  id id: Int,
  count count: Int,
  ratio ratio: Int,
  locations locations: List(Int),
) -> Writer {
  let writer =
    writer
    |> bit_stream.write_unsigned("objective_id", id, 15)
    |> bit_stream.write_unsigned("status", 1, 32)
    |> bit_stream.write_unsigned("count", count, 32)
    |> bit_stream.write_unsigned("dynamic_required", 0, 32)
    |> bit_stream.write_unsigned("ratio", ratio, 32)
    |> bit_stream.write_unsigned("resource_pool", 3, 32)
    |> bit_stream.write_unsigned("value_kind", 0, 3)
    |> bit_stream.write_unsigned("value", 0, 8)
    |> bit_stream.write_unsigned("busy", 0, 1)
    |> bit_stream.write_unsigned("elapsed_ms", 5000, 32)
    |> bit_stream.write_unsigned("notification_mode", 0, 32)
    |> bit_stream.write_unsigned("locations", list.length(locations), 32)
  list.fold(locations, writer, fn(writer, location) {
    bit_stream.write_unsigned(writer, "location", location, 32)
  })
  |> bit_stream.write_unsigned("sockets", 0, 32)
}

/// The points of Kel Voreth's three medals as its stored row holds them: three different
/// numbers, so a frame that swapped two would be seen. They follow the goals that run
/// (`the_medal_limits_follow_the_goals_that_run_test`).
fn kel_voreths_limits() -> #(Int, Int, Int) {
  let medals =
    dungeon_event.medals(
      tables: fixture_tables.shared(),
      event_id: PublicEventId(161),
    )
  assert 0 < medals.bronze
    && medals.bronze < medals.silver
    && medals.silver < medals.gold
  #(medals.bronze, medals.silver, medals.gold)
}

pub fn a_join_frame_carries_each_field_in_the_readers_order_test() -> Nil {
  use <- owned_test.run(5000)
  let objective = fn(id, count, counted, needed, place) {
    ObjectiveNews(
      id: PublicEventObjectiveId(id),
      status: Active,
      count:,
      needed:,
      counted:,
      dynamic_required: 0,
      elapsed_ms: 5000,
      place:,
    )
  }
  let sent =
    public_event_frame.of(
      fixture_tables.shared(),
      Joined(Snapshot(
        event_id: PublicEventId(401),
        team_id: 1,
        elapsed_ms: 5000,
        objectives: [
          // The number left, 24, is sent as the count, and the ratio is of the 1 counted.
          objective(1665, 24, 1, 25, Some(WorldLocation2Id(18_766))),
          // An objective with no place names none.
          objective(1666, 0, 0, 1, None),
        ],
        places: [WorldLocation2Id(18_766)],
      )),
    )
  let assert Ok(body) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("event_id", 401, 14)
    |> bit_stream.write_unsigned("team_id", 1, 14)
    |> bit_stream.write_unsigned("elapsed_ms", 5000, 32)
    |> bit_stream.write_unsigned("busy", 0, 1)
    |> bit_stream.write_unsigned("objectives", 2, 32)
    |> update(id: 1665, count: 24, ratio: one_of_25, locations: [18_766])
    |> update(id: 1666, count: 0, ratio: 0, locations: [])
    |> bit_stream.write_unsigned("locations", 1, 32)
    |> bit_stream.write_unsigned("location", 18_766, 32)
    |> bit_stream.write_unsigned("reward_type", 0, 32)
    |> bit_stream.write_unsigned("bronze_threshold", 0, 32)
    |> bit_stream.write_unsigned("silver_threshold", 0, 32)
    |> bit_stream.write_unsigned("gold_threshold", 0, 32)
    |> bit_stream.write_unsigned("world_socket_id", 0, 14)
    |> bit_stream.finish
  assert sent == Frame(message_id: public_event_join.message_id, body:)

  // Kel Voreth's event carries its medals' points.
  let limits = kel_voreths_limits()
  let sent =
    public_event_frame.of(
      fixture_tables.shared(),
      Joined(
        Snapshot(
          event_id: PublicEventId(161),
          team_id: 1,
          elapsed_ms: 5000,
          objectives: [],
          places: [],
        ),
      ),
    )
  let assert Ok(body) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("event_id", 161, 14)
    |> bit_stream.write_unsigned("team_id", 1, 14)
    |> bit_stream.write_unsigned("elapsed_ms", 5000, 32)
    |> bit_stream.write_unsigned("busy", 0, 1)
    |> bit_stream.write_unsigned("objectives", 0, 32)
    |> bit_stream.write_unsigned("locations", 0, 32)
    |> bit_stream.write_unsigned("reward_type", 0, 32)
    |> bit_stream.write_unsigned("bronze_threshold", limits.0, 32)
    |> bit_stream.write_unsigned("silver_threshold", limits.1, 32)
    |> bit_stream.write_unsigned("gold_threshold", limits.2, 32)
    |> bit_stream.write_unsigned("world_socket_id", 0, 14)
    |> bit_stream.finish
  assert sent == Frame(message_id: public_event_join.message_id, body:)
  let ended =
    public_event_frame.of(
      fixture_tables.shared(),
      Ended(End(
        event_id: PublicEventId(161),
        won: True,
        elapsed_ms: 5000,
        objectives: [],
        standing: None,
      )),
    )
  let assert Ok(end) = public_event_end.decode(ended.body)
    as "the body is a 0x00D6"
  assert #(end.bronze_threshold, end.silver_threshold, end.gold_threshold)
    == kel_voreths_limits()
}

pub fn an_objective_update_carries_the_ratio_pool_three_and_no_dynamic_count_test() -> Nil {
  use <- owned_test.run(5000)
  let sent =
    public_event_frame.of(
      fixture_tables.shared(),
      ObjectiveChanged(ObjectiveNews(
        id: PublicEventObjectiveId(1665),
        status: Succeeded,
        count: 25,
        needed: 25,
        counted: 25,
        dynamic_required: 0,
        elapsed_ms: 5000,
        place: Some(WorldLocation2Id(18_766)),
      )),
    )
  assert sent.message_id == public_event_objective.message_id
  let assert Ok(message) = public_event_objective.decode(sent.body)
    as "the body is a 0x0132"
  assert message.objective
    == PublicEventObjectiveUpdate(
      objective_id: 1665,
      status: Succeeded,
      count: 25,
      dynamic_required: 0,
      ratio: 0x3F800000,
      resource_pool: 3,
      value: 0,
      busy: 0,
      elapsed_ms: 5000,
      notification_mode: 0,
      world_location_ids: [18_766],
      sockets: [],
    )
}

pub fn an_end_frame_and_a_leave_frame_carry_their_reasons_test() -> Nil {
  use <- owned_test.run(5000)
  let ended =
    public_event_frame.of(
      fixture_tables.shared(),
      Ended(End(
        event_id: PublicEventId(401),
        won: True,
        elapsed_ms: 5000,
        objectives: [
          #(PublicEventObjectiveId(1665), Succeeded),
          #(PublicEventObjectiveId(1666), Active),
        ],
        standing: None,
      )),
    )
  assert ended.message_id == public_event_end.message_id
  let assert Ok(end) = public_event_end.decode(ended.body)
    as "the body is a 0x00D6"
  assert end
    == public_event_end.PublicEventEnd(
      event_id: 401,
      end_reason: 1,
      elapsed_ms: 5000,
      own_stats: PublicEventStats(mask: 0, values: []),
      teams: [],
      participants: [],
      objectives: [
        PublicEventObjectiveOutcome(objective_id: 1665, status: Succeeded),
        PublicEventObjectiveOutcome(objective_id: 1666, status: Active),
      ],
      reward_tier: 0,
      reward_type: 0,
      bronze_threshold: 0,
      silver_threshold: 0,
      gold_threshold: 0,
    )
  let left =
    public_event_frame.of(
      fixture_tables.shared(),
      Left(event_id: PublicEventId(401), reason: LeftArea, done: []),
    )
  assert left.message_id == public_event_leave.message_id
  let assert Ok(leave) = public_event_leave.decode(left.body)
    as "the body is a 0x0113"
  assert leave
    == public_event_leave.PublicEventLeave(event_id: 401, reason: LeftArea)
  // A failed event's end has the other reason.
  let failed =
    public_event_frame.of(
      fixture_tables.shared(),
      Ended(End(
        event_id: PublicEventId(401),
        won: False,
        elapsed_ms: 5000,
        objectives: [],
        standing: None,
      )),
    )
  let assert Ok(end) = public_event_end.decode(failed.body)
    as "the body is a 0x00D6"
  assert end.end_reason == 2
}

pub fn an_end_frame_carries_the_results_test() -> Nil {
  use <- owned_test.run(5000)
  let who = fn(number) {
    Who(
      unit_id: number,
      realm_id: 7,
      character_id: 100 + number,
      class_id: 4,
      path_id: 2,
    )
  }
  let ended =
    public_event_frame.of(
      fixture_tables.shared(),
      Ended(End(
        event_id: PublicEventId(262),
        won: True,
        elapsed_ms: 5000,
        objectives: [],
        standing: Some(
          Standing(
            reward: Reward(kind: Speed, tier: Silver),
            own_points: 30,
            participants: [
              Participant(who: who(1), team_id: 1, points: 30),
              Participant(who: who(2), team_id: 2, points: 0),
            ],
          ),
        ),
      )),
    )
  let assert Ok(end) = public_event_end.decode(ended.body)
    as "the body is a 0x00D6"
  // A stats block is a mask of the stats it holds and their values: Contributions is stat 6,
  // bit 6 (the record 0x14007b930). No other stat is sent.
  let contributions = fn(points) {
    PublicEventStats(mask: 64, values: [points])
  }
  let participant = fn(number, team_id, points) {
    PublicEventParticipantStats(
      team_id:,
      unit_id: number,
      realm_id: 7,
      character_id: 100 + number,
      class_id: 4,
      path_id: 2,
      stats: contributions(points),
    )
  }
  assert end.own_stats == contributions(30)
  assert end.participants == [participant(1, 1, 30), participant(2, 2, 0)]
  // The tier Silver is 2 and the type Speed is 2 (`0x140687d40`).
  assert #(end.reward_tier, end.reward_type) == #(2, 2)
  assert end.teams == []
}

/// A dungeon's end names the medal of reward type 5, Script, and tier 3, Gold
/// (`0x140687d40`), and the player's own stat 13, MedalPoints, alone (`0x14007b930`); it
/// lists no participant. An expedition's end holds none of it.
pub fn a_dungeons_end_carries_its_medal_and_its_points_test() -> Nil {
  use <- owned_test.run(5000)
  let end_of = fn(event_id, standing) {
    let sent =
      public_event_frame.of(
        fixture_tables.shared(),
        Ended(End(
          event_id: PublicEventId(event_id),
          won: True,
          elapsed_ms: 5000,
          objectives: [],
          standing:,
        )),
      )
    let assert Ok(end) = public_event_end.decode(sent.body)
      as "the body is a 0x00D6"
    end
  }
  let end =
    end_of(
      161,
      Some(
        Standing(
          reward: Reward(kind: Script, tier: Gold),
          own_points: 4500,
          participants: [],
        ),
      ),
    )
  assert end.own_stats == PublicEventStats(mask: 8192, values: [4500])
  assert end.participants == []
  assert #(end.reward_tier, end.reward_type) == #(3, 5)
  assert #(end.bronze_threshold, end.silver_threshold, end.gold_threshold)
    == kel_voreths_limits()
  // Infestation's event, which has no medals.
  let expedition = end_of(95, None)
  assert expedition.own_stats == PublicEventStats(mask: 0, values: [])
  assert #(expedition.reward_tier, expedition.reward_type) == #(0, 0)
}

pub fn unit_marks_match_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  let sent =
    public_event_frame.of(
      fixture_tables.shared(),
      Marked(unit_id: 77, event_id: PublicEventId(262), objectives: [
        PublicEventObjectiveId(1020),
      ]),
    )
  // The reader at 0x14007bfb0: the unit's id, a count, then each entry's id and 3 bits of
  // kind, 0 for an event and 2 for an objective.
  let assert Ok(body) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("unit_id", 77, 32)
    |> bit_stream.write_unsigned("count", 2, 32)
    |> bit_stream.write_unsigned("id", 262, 32)
    |> bit_stream.write_unsigned("kind", 0, 3)
    |> bit_stream.write_unsigned("id", 1020, 32)
    |> bit_stream.write_unsigned("kind", 2, 3)
    |> bit_stream.finish
  assert sent == Frame(message_id: 0x08BB, body:)
}
