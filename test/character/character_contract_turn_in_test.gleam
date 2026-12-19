//// The character's rule for a contract turn-in at the Protostar Contract Dispenser
//// (`character_rule`: `ask_turn_in`, `turn_in_answered`) and the quest turn-in's answer
//// (`quest_turn_in.answered`). Expected values come from these places.
//// - The turn-in of a contract adds the points of its quality to the held reward track of its
////   type (client 0x1406a3340 and 0x1406a31e0); the PvP contracts of the fixture tables are
////   quests 9884 (Good, 50 points) and 9886 (Excellent, 150), on track 4.
//// - The answer is the track's 0x7D5 right after the quest-state frame (0x35C): the track id,
////   the new points, the claimed mask the turn-in kept and the active bit (the builder of the
////   claim step, `contract_track.progress_frame`). The reader of 0x7D5 replaces the track's
////   entry, so the frame holds the whole row.
//// - A turn-in the store did not save changes no held row and sends no 0x7D5.

import character/quest/dorian_support
import character/quest/quest_turn_in_support
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/reward_track_progress
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldRewardTrack, RewardTrackPoints}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{Some}
import support/character_rule_driver_support.{type Player, Player}
import support/facts_support
import support/fixture_tables
import support/quest_support
import support/quest_walker_support
import tools/owned_test

const pvp_track = 4

/// The quest-state frame (`opcode.0x35c`) that closes a turn-in's frames.
const message_0x035c = 0x035C

/// The player at the Dorian scene, holding these contracts Achieved, with the dispenser beside
/// them in place of Dorian Walker.
fn at_the_dispenser(
  tables tables: table_store.Tables,
  contracts contracts: List(Int),
  tracks tracks: List(store.HeldRewardTrack),
) -> #(Player, Rules, unit_facts.Facts) {
  let assert [first, ..] = contracts
  let #(entered, rules, _) =
    dorian_support.a_player_at_dorian_holding(
      tables:,
      quest_id: first,
      tradeskills: [],
    )
  let log =
    quest_support.log_of(
      rows: list.map(contracts, fn(quest_id) {
        quest_turn_in_support.achieved(quest_id:)
      }),
    )
  let state =
    State(
      ..entered.character,
      quests: log,
      sent_quests: copy.Quests(
        ..entered.character.sent_quests,
        view: quest_log.view(log:),
      ),
      reward_tracks: tracks,
    )
  let facts =
    facts_support.at(
      picture: quest_walker_support.creature(
        creature_id: 69_721,
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    )
  #(Player(..entered, character: state), rules, facts)
}

/// The points the ask of the store carries, and the turn-in it waits on.
fn asked_points(
  outs outs: List(Out),
) -> #(store.RewardTrackPoints, quest_turn_in.TurnIn) {
  let assert [
    Ask(
      request: store.Items(store.TurnInQuest(track_points: Some(points), ..)),
      kind: character_ask.TurningIn(turn_in:, ..),
    ),
  ] = outs
    as "an accepted contract turn-in asks the store once, with points"
  #(points, turn_in)
}

/// The 0x7D5 frames among the frames as (track, points, claimed mask, active), in order.
fn progress_of(frames frames: List(Frame)) -> List(#(Int, Int, Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == reward_track_progress.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(progress) = reward_track_progress.decode(frame.body)
          as "the frame is a body the codec reads"
        Ok(#(
          progress.reward_track_id,
          progress.points,
          progress.claimed_milestones,
          progress.active,
        ))
      }
    }
  })
}

pub fn the_turn_in_answer_sends_the_new_track_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held =
    HeldRewardTrack(reward_track_id: pvp_track, points: 200, claimed_mask: 5)
  let #(entered, rules, facts) =
    at_the_dispenser(tables:, contracts: [9884], tracks: [held])
  let #(state, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id: 9884)
  let #(points, turn_in) = asked_points(outs:)
  assert points == RewardTrackPoints(held:, after: 250)
    as "the ask holds the held row and the points after: a Good contract adds 50"
  assert state.reward_tracks == [held]
    as "the held row is not changed before the store answers"
  let #(state, frames) =
    dorian_support.after(
      state:,
      rules:,
      message: dorian_support.saved(turn_in:),
    )
  assert progress_of(frames:) == [#(pvp_track, 250, 5, 1)]
    as "one 0x7D5 holds the track, the new points, the claimed mask kept and the active bit"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  let positions = list.index_map(ids, fn(found, index) { #(found, index) })
  let at = fn(id) {
    list.filter_map(positions, fn(pair) {
      case pair.0 == id {
        True -> Ok(pair.1)
        False -> Error(Nil)
      }
    })
  }
  let assert [closing] = at(message_0x035c)
    as "the turn-in sends one quest-state frame"
  assert at(reward_track_progress.message_id) == [closing + 1]
    as "the 0x7D5 comes right after the quest-state frame"
  assert state.reward_tracks
    == [
      HeldRewardTrack(reward_track_id: pvp_track, points: 250, claimed_mask: 5),
    ]
    as "the answer replaces the held row with the new points and the mask"
}

pub fn a_turn_in_the_store_did_not_save_adds_no_points_to_the_held_track_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held =
    HeldRewardTrack(reward_track_id: pvp_track, points: 200, claimed_mask: 5)
  let #(entered, rules, facts) =
    at_the_dispenser(tables:, contracts: [9884], tracks: [held])
  let #(asked, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id: 9884)
  let #(points, _) = asked_points(outs:)
  assert points == RewardTrackPoints(held:, after: 250)
    as "the ask carries the points the answer would hold"
  let refused = [
    #("the store did not save it", store.ItemsNotSaved),
    #("the database refused the row", store.SaveRefused(constraint: "c")),
  ]
  list.each(refused, fn(row) {
    let #(why, answer) = row
    let #(state, frames) =
      dorian_support.after(
        state: asked,
        rules:,
        message: dorian_support.answered_with(answer:),
      )
    assert state.reward_tracks == [held]
      as { why <> ": the held row is as it was" }
    assert progress_of(frames:) == [] as { why <> ": no 0x7D5 is sent" }
  })
}

pub fn a_second_contract_in_one_stay_adds_to_the_points_the_first_left_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // No row is held: the first contract starts the track from 0 points.
  let #(entered, rules, facts) =
    at_the_dispenser(tables:, contracts: [9884, 9886], tracks: [])
  let #(state, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id: 9884)
  let #(first, turn_in) = asked_points(outs:)
  assert first
    == RewardTrackPoints(
      held: HeldRewardTrack(
        reward_track_id: pvp_track,
        points: 0,
        claimed_mask: 0,
      ),
      after: 50,
    )
    as "the first contract adds its 50 points to 0 points when the track has no row"
  let #(state, _) =
    dorian_support.after(
      state:,
      rules:,
      message: dorian_support.saved(turn_in:),
    )
  assert state.reward_tracks
    == [
      HeldRewardTrack(reward_track_id: pvp_track, points: 50, claimed_mask: 0),
    ]
    as "the answer made the held row"
  // The second contract, Excellent (150 points), reads the row the first left.
  let #(_, outs) =
    dorian_support.turn_in_of_asked(
      entered: Player(..entered, character: state),
      rules:,
      facts:,
      quest_id: 9886,
    )
  let #(second, _) = asked_points(outs:)
  assert second
    == RewardTrackPoints(
      held: HeldRewardTrack(
        reward_track_id: pvp_track,
        points: 50,
        claimed_mask: 0,
      ),
      after: 200,
    )
    as "the second contract adds to the 50 the first left"
}
