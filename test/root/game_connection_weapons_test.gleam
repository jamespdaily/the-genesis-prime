//// A shown unit's weapons news on the viewer's game connection (`genesis_prime/unit/sight/viewers`
//// and `frames`). Expected values come from these places.
//// - `ApplyUnitStat` (`0x1403d9a60`) case 15 calls SetUnitSheathed (`0x140470650`): a 0x938 of stat
////   15 sheathes the unit it names when the integer is not 0 and draws it when it is 0
////   (`unit.weapon_sheathed`, `opcode.0x938`), so the news is written as that integer, 1 and 0.
//// - A unit the client does not show is never named to it: its 0x938 would name no unit.

import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_sheathed.{UnitStatSheathed}
import genesis_prime/shared/unit/unit_news.{Sheathed}
import gleam/list
import support/connection_rule_support
import support/game_connection_support as support
import tools/owned_test

pub fn a_viewer_that_shows_the_unit_gets_stat_15_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [#(True, 1), #(False, 0)]
  let shown = support.viewer_showing_unit_9()
  list.each(rows, fn(row) {
    let #(sheathed, integer) = row
    let #(_, taken) =
      support.feed(
        shown,
        support.news_sent_by_a_peer(unit_id: 9, news: Sheathed(sheathed:)),
      )
    let assert [frame] = support.heard(taken, support.keyed())
      as "one frame: the stat change, nothing else"
    assert frame.message_id == 0x0938 as "the stat change is 0x938"
    assert unit_stat_changed.decode(frame.body)
      == Ok(UnitStatChanged(
        unit_id: 9,
        change: unit_stat_change.Sheathed(UnitStatSheathed(value: integer)),
      ))
      as "stat 15 holds the integer the client's SetUnitSheathed takes"
  })
  let #(_, other) =
    support.feed(
      support.viewer_showing_unit_9(),
      support.news_sent_by_a_peer(unit_id: 77, news: Sheathed(sheathed: True)),
    )
  assert connection_rule_support.writes(other) == []
    as "the client holds no unit 77"
  let #(_, early) =
    support.feed(
      support.in_world(),
      support.news_sent_by_a_peer(unit_id: 9, news: Sheathed(sheathed: True)),
    )
  assert connection_rule_support.writes(early) == []
    as "a news before the unit's 0x262 finds no unit shown"
}
