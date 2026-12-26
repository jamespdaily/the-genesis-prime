//// What the unit does with the map's public event news (`genesis_prime/unit/sight/viewers`,
//// `map_sent` of `PublicEvent`): it changes nothing about itself and writes the news' frame
//// (`genesis_prime/shared/public_event/frame`, whose own test fixes the bytes) to its own
//// connection. A unit's mark (0x8BB) is written only for a unit the client holds.

import character/world_entry_support
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{Succeeded}
import genesis_prime/data/table/id.{
  PublicEventId, PublicEventObjectiveId, WorldLocation2Id,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step
import genesis_prime/shared/public_event/frame as public_event_frame
import genesis_prime/shared/public_event/news.{
  End, Ended, Joined, Left, Marked, ObjectiveChanged, ObjectiveNews, Snapshot,
}
import genesis_prime/unit/out
import genesis_prime/unit/sight/shown.{ShownPlayer}
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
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
      dynamic_required: 0,
      elapsed_ms: 5000,
      place: Some(WorldLocation2Id(18_766)),
    )
  [
    #("left", Left(event_id:, reason: LeftArea, done: [])),
    #(
      "joined",
      Joined(
        Snapshot(
          event_id:,
          team_id: 1,
          elapsed_ms: 5000,
          objectives: [objective],
          places: [WorldLocation2Id(18_766)],
        ),
      ),
    ),
    #("changed", ObjectiveChanged(objective)),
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
    ),
  ]
  |> list.each(fn(row) {
    let #(kind, news) = row
    let #(after, outs) =
      viewers.map_sent(
        entered:,
        unit_settings:,
        now:,
        notice: map_message.PublicEvent(news:),
      )
    assert after == entered as { kind <> ": the unit itself is unchanged" }
    assert outs == [out.Write(public_event_frame.of(news))]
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
  assert sent(holding) == [out.Write(public_event_frame.of(mark))]
  assert sent(entered) == []
}
