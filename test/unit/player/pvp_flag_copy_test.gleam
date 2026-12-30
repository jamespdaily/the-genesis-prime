//// The unit's side of the player's PvP flag (`copy.applied` with `PvpFlagChanged`) and a
//// viewer's (`unit_news.PvpFlags`, `viewers.viewer_takes`). Expected values come from these
//// places.
//// - `opcode.0x8bd`: a unit's id and its flags; the client stores them for a unit it knows.
//// - `opcode.0x262.player_fields`: a player's create carries its flags, so a viewer that first
////   sees the unit later is given them there.
//// - `0x1403b4560.in_duel`: in a duel both clients hold both players as flagged, so a change
////   of the true flag is held back from the two until the duel ends.

import genesis_prime/data/message/duel_end_reason
import genesis_prime/map/message as map_message
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news.{PvpFlags}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/list
import gleam/option.{Some}
import root/unit_take_support
import support/game_connection_support as support
import support/path_change_support as path_support
import support/unit_driver
import tools/owned_test

fn told_flags(
  unit unit: unit_state.State,
  revision revision: Int,
  pvp_flags pvp_flags: Int,
) {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision:,
    change: copy.PvpFlagChanged(pvp_flags:),
  )
}

pub fn a_viewer_is_told_a_flag_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let #(flagged, outs) = told_flags(unit:, revision: 1, pvp_flags: 1)
  // The owner: its own client first, then the news for every viewer.
  assert path_support.written(outs)
    == [
      connection_frames.unit_pvp_flags_frame(
        unit_id: unit.unit_id,
        pvp_flags: 1,
      ),
    ]
  assert list.contains(
    outs,
    unit_tell.broadcast(entered: flagged, news: PvpFlags(pvp_flags: 1)),
  )
    as "each viewer is told"
  assert path_support.applied_by(outs:) == [#(copy.PvpFlagKind, 1)]
  // The record holds it, so a viewer that comes later is created with it (0x262).
  assert flagged.unit.pvp_flags == 1
  // A viewer that shows the unit writes 0x8bd; one that does not writes nothing.
  let news = support.news_sent_by_a_peer(unit_id: 9, news: PvpFlags(1))
  let #(_, taken) = support.feed(support.viewer_showing_unit_9(), news)
  assert support.heard(taken, support.keyed())
    == [connection_frames.unit_pvp_flags_frame(unit_id: 9, pvp_flags: 1)]
  let #(_, unshown) = support.feed(support.in_world(), news)
  assert support.heard(unshown, support.keyed()) == []
}

pub fn a_duel_holds_a_flag_change_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit =
    unit_state.State(..unit_take_support.entered(), duel_opponent: Some(9))
  let #(flagged, outs) = told_flags(unit:, revision: 1, pvp_flags: 1)
  assert path_support.written(outs) == []
    as "the player's own client shows the duel's flag until the duel ends"
  assert flagged.unit.pvp_flags == 1 as "which then tells the record's flags"
  assert list.contains(
    outs,
    unit_tell.broadcast(entered: flagged, news: PvpFlags(pvp_flags: 1)),
  )
    as "the others are told at once"
  // The opponent's client, which holds unit 9 as flagged while they duel: unit 9's change is
  // held back until the duel ends, and then written.
  let viewer =
    unit_driver.with_unit(
      state: support.viewer_showing_unit_9(),
      change: fn(unit) { unit_state.State(..unit, duel_opponent: Some(9)) },
    )
  let #(viewer, held) =
    support.feed(
      viewer,
      support.news_sent_by_a_peer(unit_id: 9, news: PvpFlags(0)),
    )
  assert support.heard(held, support.keyed()) == []
    as "nothing is written while the duel runs"
  let assert Some(held_unit) = unit_driver.unit_of(viewer)
  let #(_, ended) =
    support.feed(
      viewer,
      support.sent_by_the_map(
        map_message.Duel(news: map_message.DuelEnded(
          winner_unit_id: held_unit.unit_id,
          loser_unit_id: 9,
          reason: duel_end_reason.Forfeit,
        )),
      ),
    )
  assert list.contains(
    support.heard(ended, support.keyed()),
    connection_frames.unit_pvp_flags_frame(unit_id: 9, pvp_flags: 0),
  )
    as "0x8bd with 0 for unit 9 once the duel is over"
}
