//// What the unit does with the map's public event news (`genesis_prime/unit/sight/viewers`,
//// `map_sent` of `PublicEvent`): it keeps the goals the news tells it of, as its client does
//// (`genesis_prime/shared/public_event/goals`), changes nothing else about itself and writes
//// the news' frame (`genesis_prime/shared/public_event/frame`, whose own test fixes the
//// bytes) to its own connection. A unit's mark (0x8BB) is written only for a unit the client
//// holds.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Inactive, Succeeded,
}
import genesis_prime/data/table/id.{
  PublicEventId, PublicEventObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/world/event_medal
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step
import genesis_prime/shared/public_event/frame as public_event_frame
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news.{
  End, Ended, Joined, Left, Marked, ObjectiveChanged, ObjectiveNews,
  PointsChanged, Snapshot, Standing,
}
import genesis_prime/unit/out
import genesis_prime/unit/sight/shown.{ShownPlayer}
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import support/player_state_support
import tools/owned_test

pub fn the_viewer_writes_public_event_news_to_its_own_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = world_entry_support.entered_after(clock_origin_ms: 600)
  let unit_settings = world_entry_support.unit_settings()
  let now = step.Now(monotonic_ms: 4000, filetime: 0)
  let event_id = PublicEventId(401)
  let objective =
    ObjectiveNews(
      id: PublicEventObjectiveId(1665),
      status: Succeeded,
      count: 25,
      needed: 25,
      counted: 25,
      dynamic_required: 0,
      elapsed_ms: 5000,
      place: Some(WorldLocation2Id(18_766)),
    )
  let joined =
    Joined(
      Snapshot(
        event_id:,
        team_id: 1,
        elapsed_ms: 5000,
        objectives: [ObjectiveNews(..objective, status: Active)],
        places: [WorldLocation2Id(18_766)],
      ),
    )
  let told = fn(unit, news) {
    viewers.map_sent(
      entered: unit,
      unit_settings:,
      now:,
      notice: map_message.PublicEvent(news:),
    )
  }
  let holding_the_event = told(entered, joined).0
  // Each row: the news, the unit it comes to, and the status of goal 1665 after it.
  [
    #(
      "left",
      Left(event_id:, reason: LeftArea, done: []),
      holding_the_event,
      Inactive,
    ),
    #("joined", joined, entered, Active),
    // The event of a changed goal is the one its PublicEventObjective row names (401).
    #("changed", ObjectiveChanged(objective), holding_the_event, Succeeded),
    #("changed, event not held", ObjectiveChanged(objective), entered, Inactive),
    #(
      "ended",
      Ended(End(
        event_id:,
        won: True,
        elapsed_ms: 5000,
        objectives: [
          #(PublicEventObjectiveId(1665), Succeeded),
        ],
        standing: None,
      )),
      holding_the_event,
      Inactive,
    ),
  ]
  |> list.each(fn(row) {
    let #(kind, news, before, status) = row
    let #(after, outs) = told(before, news)
    assert goals.status(goals: after.goals, objective: 1665) == status
      as { kind <> ": the goal the unit holds" }
    assert after == unit_state.State(..before, goals: after.goals)
      as { kind <> ": nothing else of the unit changes" }
    // What a dungeon's end tells the character is
    // `a_dungeons_end_reaches_its_character_test`'s.
    let frames =
      list.filter(outs, fn(sent) {
        case sent {
          out.ToCharacter(..) -> False
          _ -> True
        }
      })
    assert frames
      == [out.Write(public_event_frame.of(fixture_tables.shared(), news))]
      as { kind <> ": its one frame" }
  })
  // The client ignores the mark of a unit it does not know (opcode.0x8bb).
  let mark = Marked(unit_id: 7, event_id:, objectives: [objective.id])
  let holding =
    unit_state.State(
      ..entered,
      shown: dict.from_list([
        #(7, ShownPlayer(state: player_state_support.a_player())),
      ]),
    )
  let sent = fn(unit) {
    viewers.map_sent(
      entered: unit,
      unit_settings:,
      now:,
      notice: map_message.PublicEvent(news: mark),
    ).1
  }
  assert sent(holding)
    == [out.Write(public_event_frame.of(fixture_tables.shared(), mark))]
  assert sent(entered) == []
}

/// What reaches the unit's character of the news.
fn told_character(outs: List(out.Out)) -> List(character_message.Event) {
  list.filter_map(outs, fn(sent) {
    case sent {
      out.ToCharacter(message: character_message.Event(event:, ..)) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}

pub fn a_dungeons_end_reaches_its_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = world_entry_support.entered_after(clock_origin_ms: 600)
  let unit_settings = world_entry_support.unit_settings()
  let now = step.Now(monotonic_ms: 4000, filetime: 0)
  let event_id = PublicEventId(161)
  let goal = PublicEventObjectiveId(1665)
  let reward =
    event_medal.Reward(kind: event_medal.Unranked, tier: event_medal.NoMedal)
  let medal =
    event_medal.Reward(kind: event_medal.Script, tier: event_medal.Gold)
  let ended = fn(standing) {
    Ended(End(event_id:, won: True, elapsed_ms: 5000, objectives: [], standing:))
  }
  // A dungeon's end holds no standing. A player arriving in a finished run is told to drop the
  // event, with the goals done.
  [
    #("a dungeon's end", ended(None), [character_message.DungeonEnded]),
    #(
      "an arrival in a finished run",
      Left(event_id:, reason: LeftArea, done: [goal]),
      [
        character_message.DungeonEnded,
      ],
    ),
    #("a run left", Left(event_id:, reason: LeftArea, done: []), []),
    #(
      "a dungeon's end with a medal, which pays and finishes the finder's match",
      ended(Some(Standing(reward: medal, own_points: 4500, participants: []))),
      [
        character_message.EventEnded(event_id:, won: True, reward: medal),
        character_message.DungeonEnded,
      ],
    ),
    #("points", PointsChanged(event_id:, points: 500), []),
    #(
      "a world event's end",
      ended(Some(Standing(reward:, own_points: 0, participants: []))),
      [character_message.EventEnded(event_id:, won: True, reward:)],
    ),
  ]
  |> list.each(fn(row) {
    let #(why, news, reaches) = row
    let #(_, outs) =
      viewers.map_sent(
        entered:,
        unit_settings:,
        now:,
        notice: map_message.PublicEvent(news:),
      )
    assert #(why, told_character(outs)) == #(why, reaches)
    let assert [first, ..] = outs
    assert first
      == out.Write(public_event_frame.of(fixture_tables.shared(), news))
      as "the frame comes first"
  })
}
