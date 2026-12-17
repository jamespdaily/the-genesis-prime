//// A Challenge on the whole server: a player enters a zone that lists a challenge, starts it
//// with the client's 0xC5 and kills its target, and the server writes the log, the count, each
//// tier and the result in the order the client reads them (`opcode.0xc7`, `opcode.0xc6`).
//// Every wait is for bytes the server writes. The tree, the logins and the players come from
//// `game_wire_support`.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/challenge_choice.{ChallengeChoice}
import genesis_prime/data/message/challenge_event
import genesis_prime/data/message/challenge_records
import gleam/list
import gleam/option.{None}
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  a_medic_of_a_level_at_the_marker_ring, kills_the_target_at_slot_0,
  read_settled, without_paralytic_surges_recharge,
  world_with_the_markers_creatures,
}
import support/planted_table.{Integer}
import tools/owned_test

/// The marker ring's zone, WorldZone 5967, where the Medic stands, and the Challenge row the
/// test moves into it: row 220, Combat with no flags, with the target TargetGroup 14356 (type 1,
/// Creature2 73492, the ring's creature) in place of 2345, no restriction zone, and one kill for
/// each of its three tiers (ChallengeTier 442, 443 and 444).
const ring_zone = 5967

const challenge = 220

const target_group = 14_356

const records_id = 0x00C7

const event_id = 0x00C6

/// The one reward track entry the completion sends.
const reward_track_id = 0x07CD

// Whole server: a bot's kill credits a challenge from the unit to the character and the frames go to the socket in the order the client reads them; no layer below holds them together
pub fn a_challenge_plays_on_the_wire_with_the_log_the_update_and_the_result_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("Challenge", challenge, [
      #("worldZoneId", Integer(ring_zone)),
      #("worldZoneIdRestriction", Integer(0)),
      #("target", Integer(target_group)),
    ]),
    #("ChallengeTier", 442, [#("count", Integer(1))]),
    #("ChallengeTier", 443, [#("count", Integer(1))]),
    #("ChallengeTier", 444, [#("count", Integer(1))]),
  ])
  let time = driven_time.new()
  let started = world_with_the_markers_creatures(tables:, time:)
  let #(game, frames, have, _) =
    a_medic_of_a_level_at_the_marker_ring(
      started:,
      sixth: 0,
      level: 9,
      saved_experience: None,
    )
  // The entry lists the zone's challenges: one 0xC7 with the row, not active.
  let listed = bot_frames.decoded(frames, records_id, challenge_records.decode)
  let assert [log] = listed as "the entry into zone 5967 sends one 0xC7"
  let assert Ok(record) =
    list.find(log.records, fn(record) { record.challenge_id == challenge })
    as "the log lists challenge 220"
  assert #(record.unlocked, record.active, record.first_tier_goal) == #(1, 0, 1)
    as "listed, not active, the first tier's goal is the ChallengeTier count 1"
  // The client's 0xC5 starts it: the active record, then kind 1.
  let assert Ok(body) =
    challenge_choice.encode(ChallengeChoice(challenge_id: challenge, choice: 1))
  game_client.send_world(game:, message_id: 0x00C5, body:)
  let #(started_frames, have) = read_settled(time:, game:, have:)
  assert list.map(started_frames, fn(frame) { frame.message_id })
    |> list.filter(fn(id) {
      id == records_id || id == event_id || id == reward_track_id
    })
    == [records_id, event_id]
    as "a start is answered with the active record and kind 1 and no other challenge frame; the other frames the read holds are the world's (the player's own 0x262 may arrive in it)"
  let assert [active] =
    bot_frames.decoded(started_frames, records_id, challenge_records.decode)
  let assert [active_record] = active.records
  assert #(active_record.challenge_id, active_record.active) == #(challenge, 1)
  // One kill of the target counts three tiers of one kill each, then completes.
  let #(killed, have) = kills_the_target_at_slot_0(game:, have:, frames:, time:)
  let #(rest, _) = read_settled(time:, game:, have:)
  let read = list.append(killed, rest)
  let results =
    bot_frames.decoded(read, event_id, challenge_event.decode)
    |> list.map(fn(event) { #(event.challenge_id, event.kind, event.value) })
  assert results == [#(challenge, 9, 0), #(challenge, 9, 1), #(challenge, 8, 2)]
    as "the kill reaches the three tiers of count 1 and completes: kind 9 with index 0 and 1, then kind 8 with index 2, one result"
  let counted =
    bot_frames.decoded(read, records_id, challenge_records.decode)
    |> list.flat_map(fn(sent) { sent.records })
  assert list.map(counted, fn(record) { #(record.current_count, record.active) })
    == [#(1, 0)]
    as "one record carries the kill: count 1, no longer active, as the challenge ended with it"
  assert list.count(read, fn(frame) { frame.message_id == reward_track_id })
    == 1
    as "opcode.0x7cd: the reward track is sent once, with the completion"
}
