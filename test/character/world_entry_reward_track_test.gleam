//// What world entry sends of the reward tracks 0x07D3 and the Good contracts 0x0252
//// (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `opcode.0x7d3` and `opcode.0x252`: a login 0x7D3 holding PvP track 4 and PvE track 5 with the
////   active bit lets the Contracts window draw its bars, and 0x252 gives the Good contract of each
////   side; the client's manager of both lives in the game object, which a play makes new and the
////   Holocrypt's join keeps (`opcode.0x25e.entry_order`), so the join sends neither.
//// - The place within the burst is the server's: after the quest log 0x35F, whose periodic reset
////   decides the day's Good contracts, and before the item frames.
//// - `RewardTrack` rows 38 (Loyalty, type 2) and 36 (Challenge, type 3) are in the committed
////   rows; the server sends only the tracks of types 0 and 1. Track 4 has three milestones, so
////   claimed bit 3 is past them.

import character/world_entry_support as support
import genesis_prime/character/reward/contract_track
import genesis_prime/character/world_entry
import genesis_prime/data/message/good_contracts
import genesis_prime/data/message/item_added
import genesis_prime/data/message/reward_tracks_reload
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldRewardTrack}
import gleam/list
import gleam/string
import support/character_tables
import tools/owned_test
import unit/cast/cast_support

/// The quest log's frame: the first frame of the entry after the player's own state.
const quest_log = 0x035F

pub fn a_play_sends_tracks_and_good_contracts_after_the_quest_log_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = support.character(class: 4, faction: 166, level: 1)
  let #(effects, _) = support.entry(tables:, character:)
  let play = support.frames_of(effects:)
  let join = support.rejoining(class_id: 4, entered_at: 1, risen_to: 1)
  // The frames, the ids that follow the quest log and why.
  let rows = [
    #(
      "a play",
      play,
      [
        reward_tracks_reload.message_id,
        good_contracts.message_id,
        item_added.message_id,
      ],
      "0x7D3 then 0x252 after the quest log and before the item frames",
    ),
    #(
      "the Holocrypt's join",
      join,
      [],
      "the game object keeps both, so none is sent again",
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, frames, expected, why) = row
    let ids = cast_support.ids(frames:)
    case expected {
      [] -> {
        assert !list.contains(ids, reward_tracks_reload.message_id)
          && !list.contains(ids, good_contracts.message_id)
          as { name <> ": " <> why }
        Nil
      }
      _ -> {
        assert list.drop_while(ids, fn(id) { id != quest_log })
          |> list.drop(1)
          |> list.take(3)
          == expected
          as { name <> ": " <> why }
        Nil
      }
    }
  })
  let assert Ok(tracks) =
    reward_tracks_reload.decode(
      support.only_frame(
        frames: play,
        message_id: reward_tracks_reload.message_id,
      ).body,
    )
    as "the play's 0x7D3 decodes"
  assert list.map(tracks.tracks, fn(entry) { entry.reward_track_id }) == [4, 5]
    as "tracks 4 and 5, the PvP one first (RewardTrack rows of type 0 and 1)"
  assert list.all(tracks.tracks, fn(entry) { entry.active == 1 })
    as "each kind's one track is the active one"
  Nil
}

pub fn a_held_row_the_tables_do_not_know_is_dropped_with_one_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character = support.character(class: 4, faction: 166, level: 1)
  let kept = HeldRewardTrack(reward_track_id: 5, points: 9, claimed_mask: 31)
  // The held rows, what is kept and what is dropped, and why.
  let rows = [
    #([kept], [kept], [], "a row of a contract track whose mask fits is kept"),
    #(
      [HeldRewardTrack(reward_track_id: 999, points: 1, claimed_mask: 0), kept],
      [kept],
      [contract_track.UnknownTrack(reward_track_id: 999)],
      "a track the table has no row for is dropped",
    ),
    #(
      [HeldRewardTrack(reward_track_id: 38, points: 1, claimed_mask: 0)],
      [],
      [contract_track.NotAContractTrack(reward_track_id: 38)],
      "RewardTrack 38 is a Loyalty track (type 2): the server sends no such track",
    ),
    #(
      [HeldRewardTrack(reward_track_id: 36, points: 1, claimed_mask: 0)],
      [],
      [contract_track.NotAContractTrack(reward_track_id: 36)],
      "RewardTrack 36 is a Challenge track (type 3): the server sends no such track",
    ),
    #(
      [HeldRewardTrack(reward_track_id: 4, points: 1, claimed_mask: 8)],
      [],
      [contract_track.ClaimsPastMilestones(reward_track_id: 4, claimed_mask: 8)],
      "bit 3 is claimed on a track with three milestones (bits 0 to 2)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(held, expected_kept, expected_dropped, why) = row
    assert contract_track.judged(tables:, held:)
      == contract_track.Judged(kept: expected_kept, dropped: expected_dropped)
      as why
  })
  // A play over rows of all three kinds of fault: one warning for the whole entry, and the
  // 0x7D3 holds the tracks without the dropped rows.
  let held = [
    HeldRewardTrack(reward_track_id: 999, points: 1, claimed_mask: 0),
    HeldRewardTrack(reward_track_id: 38, points: 1, claimed_mask: 0),
    HeldRewardTrack(reward_track_id: 4, points: 1, claimed_mask: 8),
    kept,
  ]
  let effects =
    support.entry_with_reward_tracks(tables:, character:, reward_tracks: held)
  let warnings =
    list.filter(world_entry.warnings_of(effects:), string.contains(
      _,
      "reward track",
    ))
  let assert [text] = warnings
    as "one warning names every dropped row, not one for each"
  list.each(["999", "38", "claimed"], fn(word) {
    assert string.contains(text, word)
      as { "the warning names " <> word <> ": " <> text }
  })
  let frames: List(Frame) = support.frames_of(effects:)
  let assert Ok(sent) =
    reward_tracks_reload.decode(
      support.only_frame(frames:, message_id: reward_tracks_reload.message_id).body,
    )
    as "the play's 0x7D3 decodes"
  assert list.map(sent.tracks, fn(entry) {
      #(entry.reward_track_id, entry.points)
    })
    == [#(4, 0), #(5, 9)]
    as "the dropped rows show as nothing held: PvP 0 points, and the kept PvE row's 9"
}
