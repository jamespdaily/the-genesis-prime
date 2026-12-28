//// A viewer's delivery of another player's shown title (`unit_news.TitleChanged`,
//// `genesis_prime/unit/sight/viewers`, `unit_sent.taken`). Expected values come from these
//// places.
//// - `opcode.0x189`: the message names a unit and a title; the client sets the title of the unit
////   it knows and ignores an unknown one (`IsOwnedTitleHeld` is the owner's side, not the
////   viewer's), so a viewer writes the message only for a unit it shows, and a news before the
////   unit's 0x262 finds none shown.
//// - The server's choices, as `LookChanged`'s: a news for a unit that was removed writes
////   nothing, a news addressed to an earlier stay of the viewer changes nothing
////   (`unit_sent.taken`), and a viewer that ended writes nothing.
//// - The unit's own create carries its title (`opcode.0x262.player_fields`), so a viewer that
////   first sees the unit later needs no 0x189 (`player_unit_test`).

import character/world_entry_support
import genesis_prime/data/message/unit_title.{UnitTitle}
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/unit_address
import genesis_prime/shared/unit/unit_news.{Appeared, Removed, TitleChanged}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/out
import genesis_prime/unit/sight/unit_sent
import gleam/list
import gleam/option.{None}
import root/unit_take_support
import support/game_connection_support as support
import tools/owned_test
import unit/life/player_life_support

pub fn a_viewer_writes_0x189_only_for_a_shown_unit_in_its_current_stay_test() -> Nil {
  use <- owned_test.run(30_000)
  // A viewer that shows the unit 9 writes 0x189 {9, title}, once.
  let shown = support.viewer_showing_unit_9()
  let #(_, taken) =
    support.feed(
      shown,
      support.news_sent_by_a_peer(unit_id: 9, news: TitleChanged(title_id: 3)),
    )
  let assert [frame] = support.heard(taken, support.keyed())
    as "one frame is written"
  assert frame.message_id == 0x0189
  assert unit_title.decode(frame.body) == Ok(UnitTitle(unit_id: 9, title_id: 3))
    as "opcode.0x189: the viewer writes the title under the unit it shows"
  // A clear is written as id 0.
  let #(_, cleared) =
    support.feed(
      shown,
      support.news_sent_by_a_peer(unit_id: 9, news: TitleChanged(title_id: 0)),
    )
  let assert [clear] = support.heard(cleared, support.keyed())
  assert unit_title.decode(clear.body) == Ok(UnitTitle(unit_id: 9, title_id: 0))
    as "a clear is written as title 0"
  // A news before the unit's 0x262 finds no unit shown: nothing is written.
  let #(_, early) =
    support.feed(
      support.in_world(),
      support.news_sent_by_a_peer(unit_id: 9, news: TitleChanged(title_id: 3)),
    )
  assert support.heard(early, support.keyed()) == []
    as "a news for an unshown unit writes nothing: the client would ignore an unknown unit (opcode.0x189)"
  // A news after the unit was removed writes nothing.
  let #(gone, _) =
    support.feed(shown, support.news_sent_by_a_peer(unit_id: 9, news: Removed))
  let #(_, late) =
    support.feed(
      gone,
      support.news_sent_by_a_peer(unit_id: 9, news: TitleChanged(title_id: 3)),
    )
  assert support.heard(late, support.keyed()) == []
    as "a news for a unit that was removed writes nothing"
  // The address guard, on the unit state: news addressed to the viewer's current address is
  // taken, news addressed to an earlier stay's address changes nothing.
  let unit_settings = unit_take_support.the_unit_settings()
  let now = world_entry_support.now()
  let viewer =
    unit_take_support.with_news(
      state: unit_take_support.entered(),
      news: [
        support.news_of(
          unit_id: 9,
          news: Appeared(
            unit: support.another_unit(),
            generation: generation.first(),
            ride: None,
            place: player_life_support.place(),
          ),
        ),
      ],
      monotonic_ms: 0,
    )
  let sent =
    exchange.SentByPeer(news: support.news_of(
      unit_id: 9,
      news: TitleChanged(title_id: 3),
    ))
  let #(after, outs) =
    unit_sent.taken(
      entered: viewer,
      unit_settings:,
      now:,
      address: viewer.address,
      sent:,
    )
  assert after == viewer as "a news changes none of the viewer's own state"
  assert list.map(out.frames(outs:), fn(frame) { frame.message_id }) == [0x0189]
    as "the news addressed to the current address is taken: one 0x189"
  let next_stay =
    unit_address.issue(
      map: viewer.map,
      incarnation: viewer.incarnation,
      number: unit_address.number(address: viewer.address) + 1,
      rank: unit_address.rank(address: viewer.address),
    )
  assert unit_sent.taken(
      entered: viewer,
      unit_settings:,
      now:,
      address: next_stay,
      sent:,
    )
    == #(viewer, [])
    as "a news addressed to the next unit number, another stay's address, is dropped, though it names a unit the viewer shows"
  // A viewer that has ended writes nothing.
  let ended = unit_entry.ended(state: viewer)
  let #(_, ended_outs) =
    unit_take_support.take(
      state: ended,
      input: unit_input.Sent(address: ended.address, sent:),
    )
  assert out.frames(outs: ended_outs) == [] as "an ended viewer writes no frame"
}
