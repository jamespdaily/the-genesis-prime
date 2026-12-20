//// The Contracts window's reward tracks on the whole server: a real connection, database and
//// listener play a character that holds a reward track row. Expected values come from these places.
//// - `opcode.0x7d3` and `opcode.0x252`: a login 0x7D3 holding PvP track 4 and PvE track 5, each
////   with the active bit, is enough for the window's bars; 0x252 follows it with the Good
////   contract of each side.
//// - The planted row: the PvE track 5 with 2500 points and the claimed bits 0 and 1 (mask 3),
////   as `priv/migrations/0059_character_reward_track.sql` stores them; the 0x7D3 carries them.
//// - The rows: the committed fixture holds all 446 RewardTrackRewards rows, so the reward ids
////   the 0x7D3 names are rows of that table (the client drops a track with an unknown id,
////   0x1404d1230).
//// - `opcode.0x7ce.answer` and `RewardTrackCanClaim`: the client sends 0x7CE for the final
////   milestone (cost 5,000) when its points reach the cost and its bit is clear; the answer is the
////   item (0x0111), the credits (0x0919, 0x00DD), then 0x7D5 with the same points and the bit set.
//// - RewardTrackRewards row 69, the PvE final reward: choice 0 is Item2 90844 and its 2,500,000
////   credits stop at the cap of 500,000 (GameFormula 1115).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/good_contracts
import genesis_prime/data/message/reward_track_claim_request.{
  RewardTrackClaimRequest,
}
import genesis_prime/data/message/reward_track_progress.{RewardTrackProgress}
import genesis_prime/data/message/reward_tracks_reload
import genesis_prime/data/table/id.{RewardTrackRewardsId}
import genesis_prime/data/table/reward_track_rewards
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_tables
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import tools/owned_test

// Whole server: the Contracts window's reward tracks at a play: the 0x7D3 and 0x252 after the quest log, read from a character's stored rows, need the store and the connection together under a listener
pub fn the_whole_server_sends_the_contract_tracks_at_a_play_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  let assert Ok(_) =
    pog.query(
      "insert into character_reward_track (character_id, reward_track_id, points, claimed_mask) values ($1, 5, 2500, 3)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "a held row of the PvE track was stored"
  send_play(game:, character_id: character)
  let #(frames, _) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != 0x035F })
    |> list.drop(1)
    |> list.take(2)
    == [reward_tracks_reload.message_id, good_contracts.message_id]
    as "a play sends 0x7D3 then 0x252 right after the quest log 0x35F"
  let assert Ok(tracks_frame) =
    list.find(frames, fn(frame) {
      frame.message_id == reward_tracks_reload.message_id
    })
    as "the play sent a 0x7D3"
  let assert Ok(tracks) = reward_tracks_reload.decode(tracks_frame.body)
    as "the 0x7D3 decodes"
  assert list.map(tracks.tracks, fn(entry) {
      #(
        entry.reward_track_id,
        entry.points,
        entry.claimed_milestones,
        entry.active,
      )
    })
    == [#(4, 0, 0, 1), #(5, 2500, 3, 1)]
    as "tracks 4 and 5 are active, and the planted row shows in the PvE track's points and mask"
  let tables = character_tables.shared()
  list.each(tracks.tracks, fn(entry) {
    list.each(entry.reward_ids, fn(reward_id) {
      assert list.any(reward_track_rewards.all(tables), fn(row) {
        row.id == reward_id
      })
        as "each reward id is a RewardTrackRewards row"
      let assert Ok(_) =
        reward_track_rewards.get(tables:, id: RewardTrackRewardsId(reward_id))
        as "the client finds each reward id in its table"
      Nil
    })
  })
  let assert Ok(good_frame) =
    list.find(frames, fn(frame) {
      frame.message_id == good_contracts.message_id
    })
    as "the play sent a 0x252"
  let assert Ok(good) = good_contracts.decode(good_frame.body)
    as "the 0x252 decodes"
  assert good.pvp_quest_id != 0 && good.pve_quest_id != 0
    as "both sides have a Good contract, so the window has one to list"
  login_support.stop(started)
}

// Whole server: a milestone claim: the client's 0x7CE, the store's claim transaction (the bit, the item and the credits) and the 0x7D5 answer need the real socket, connection and database together
pub fn the_whole_server_answers_a_claim_with_the_track_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  // The PvE track with 5,000 points (the cost of the final milestone) and the other four bits
  // claimed: only the final milestone is left.
  let assert Ok(_) =
    pog.query(
      "insert into character_reward_track (character_id, reward_track_id, points, claimed_mask) values ($1, 5, 5000, 15)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "a held row of the PvE track was stored"
  send_play(game:, character_id: character)
  let #(frames, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let assert Ok(tracks_frame) =
    list.find(frames, fn(frame) {
      frame.message_id == reward_tracks_reload.message_id
    })
    as "the play sent a 0x7D3"
  let assert Ok(tracks) = reward_tracks_reload.decode(tracks_frame.body)
    as "the 0x7D3 decodes"
  let assert Ok(pve) =
    list.find(tracks.tracks, fn(entry) { entry.reward_track_id == 5 })
    as "the PvE track is sent"
  let assert Ok(final_reward) = list.last(pve.reward_ids)
    as "the track names a reward for each milestone"
  // The client's claim: the final milestone's reward, choice 0.
  game_client.send_world(
    game:,
    message_id: reward_track_claim_request.message_id,
    body: bit_stream.must(
      RewardTrackClaimRequest(reward_id: final_reward, choice_index: 0),
      reward_track_claim_request.encode,
    ),
  )
  let #(claimed, _) = read_settled(time:, game:, have:)
  assert list.map(claimed, fn(frame) { frame.message_id })
    |> list.filter(fn(id) {
      id == 0x0111 || id == 0x0919 || id == 0x00DD || id == 0x07D5
    })
    == [0x0111, 0x0919, 0x00DD, 0x07D5]
    as "the claim is answered by the item, the credits, then the track's state"
  let assert Ok(progress_frame) =
    list.find(claimed, fn(frame) {
      frame.message_id == reward_track_progress.message_id
    })
    as "the claim was answered with a 0x7D5"
  let assert Ok(progress) = reward_track_progress.decode(progress_frame.body)
    as "the 0x7D5 decodes"
  assert progress
    == RewardTrackProgress(
      reward_track_id: 5,
      points: 5000,
      claimed_milestones: 31,
      field_4: 0,
      active: 1,
    )
    as "the track keeps its points and holds all five bits"
  let assert [added] = entry_support.items_added(frames: claimed)
    as "one item is given"
  assert added.held_item.item.item_id == 90_844
    as "choice 0 of the final reward gives Item2 90844"
  // What the store holds.
  let assert Ok(stored) =
    pog.query(
      "select points, claimed_mask from character_reward_track where character_id = $1 and reward_track_id = 5",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use points <- decode.field(0, decode.int)
      use claimed_mask <- decode.field(1, decode.int)
      decode.success(#(points, claimed_mask))
    })
    |> pog.execute(pool)
    as "the track row was read"
  assert stored.rows == [#(5000, 31)] as "the bit is stored with the points"
  let assert Ok(items) =
    pog.query(
      "select count(*) from character_item where character_id = $1 and item2_id = 90844",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use count <- decode.field(0, decode.int)
      decode.success(count)
    })
    |> pog.execute(pool)
    as "the items were read"
  assert items.rows == [1] as "the reward item is stored"
  let assert Ok(credits) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use amount <- decode.field(0, decode.int)
      decode.success(amount)
    })
    |> pog.execute(pool)
    as "the credits were read"
  assert credits.rows == [500_000]
    as "the 2,500,000 credits of the reward stop at the cap of 500,000"
  login_support.stop(started)
}
