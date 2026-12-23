//// What the unit does with the map's public event news (`genesis_prime/unit/sight/viewers`,
//// `map_sent` of `PublicEvent`): it changes nothing about itself and writes the news' frame
//// (`genesis_prime/shared/public_event/frame`, whose own test fixes the bytes) to its own
//// connection.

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
  End, Ended, Joined, Left, ObjectiveChanged, ObjectiveNews, Snapshot,
}
import genesis_prime/unit/out
import genesis_prime/unit/sight/viewers
import gleam/list
import gleam/option.{Some}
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
      elapsed_ms: 5000,
      place: Some(WorldLocation2Id(18_766)),
    )
  [
    #("left", Left(event_id:, reason: LeftArea)),
    #(
      "joined",
      Joined(
        Snapshot(event_id:, elapsed_ms: 5000, objectives: [objective], places: [
          WorldLocation2Id(18_766),
        ]),
      ),
    ),
    #("changed", ObjectiveChanged(objective)),
    #(
      "ended",
      Ended(
        End(event_id:, elapsed_ms: 5000, objectives: [
          #(PublicEventObjectiveId(1665), Succeeded),
        ]),
      ),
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
}
