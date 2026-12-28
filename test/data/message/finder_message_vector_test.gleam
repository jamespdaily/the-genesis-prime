//// The group finder's messages against the client's layouts. Each body is written here by hand
//// as the widths of the record `opcode.0x...` of its message, in their order
//// (`message_support.packed`), and owes nothing to the codec under test. The values are the
//// tests' own, every number its own, so a codec that swaps two fields of one width fails.

import genesis_prime/data/message/finder_disband_refused.{FinderDisbandRefused}
import genesis_prime/data/message/finder_disband_vote.{FinderDisbandVote}
import genesis_prime/data/message/finder_disband_vote_failed.{
  FinderDisbandVoteFailed,
}
import genesis_prime/data/message/finder_disband_vote_start.{
  FinderDisbandVoteStart,
}
import genesis_prime/data/message/finder_disband_vote_started.{
  FinderDisbandVoteStarted,
}
import genesis_prime/data/message/finder_kick_refused.{FinderKickRefused}
import genesis_prime/data/message/finder_kick_vote.{FinderKickVote}
import genesis_prime/data/message/finder_kick_vote_cancelled.{
  FinderKickVoteCancelled,
}
import genesis_prime/data/message/finder_kick_vote_failed.{FinderKickVoteFailed}
import genesis_prime/data/message/finder_kick_vote_passed.{FinderKickVotePassed}
import genesis_prime/data/message/finder_kick_vote_start.{FinderKickVoteStart}
import genesis_prime/data/message/finder_kick_vote_started.{
  FinderKickVoteStarted,
}
import genesis_prime/data/message/finder_leave_all_queues.{FinderLeaveAllQueues}
import genesis_prime/data/message/finder_leave_match.{FinderLeaveMatch}
import genesis_prime/data/message/finder_leave_queue.{FinderLeaveQueue}
import genesis_prime/data/message/finder_leave_queue_as_group.{
  FinderLeaveQueueAsGroup,
}
import genesis_prime/data/message/finder_match_entered.{FinderMatchEntered}
import genesis_prime/data/message/finder_match_exited.{FinderMatchExited}
import genesis_prime/data/message/finder_match_finished.{FinderMatchFinished}
import genesis_prime/data/message/finder_match_joined.{FinderMatchJoined}
import genesis_prime/data/message/finder_match_left.{FinderMatchLeft}
import genesis_prime/data/message/finder_match_ready.{FinderMatchReady}
import genesis_prime/data/message/finder_member_accepted.{FinderMemberAccepted}
import genesis_prime/data/message/finder_member_roles.{FinderMemberRoles}
import genesis_prime/data/message/finder_penalties.{FinderPenalties}
import genesis_prime/data/message/finder_queue.{FinderQueue}
import genesis_prime/data/message/finder_queue_as_group.{FinderQueueAsGroup}
import genesis_prime/data/message/finder_queue_joined.{FinderQueueJoined}
import genesis_prime/data/message/finder_queue_random.{FinderQueueRandom}
import genesis_prime/data/message/finder_queue_random_as_group.{
  FinderQueueRandomAsGroup,
}
import genesis_prime/data/message/finder_ready_answer.{FinderReadyAnswer}
import genesis_prime/data/message/finder_ready_check_off.{FinderReadyCheckOff}
import genesis_prime/data/message/finder_result.{FinderResult}
import genesis_prime/data/message/finder_role_answer.{FinderRoleAnswer}
import genesis_prime/data/message/finder_role_check.{FinderRoleCheck}
import genesis_prime/data/message/finder_state.{FinderState}
import genesis_prime/data/message/finder_teleport.{FinderTeleport}
import genesis_prime/data/message/match_queue_result
import genesis_prime/data/message/match_type
import support/message_support
import tools/owned_test

/// The type 5, a count of 32 bits and the ids of 32 bits each, the game type 14, the flags, the
/// roles and the prime level 32 each (`opcode.0x5ef`).
fn queue_bits() -> BitArray {
  message_support.packed([
    #(5, 1),
    #(32, 2),
    #(32, 11),
    #(32, 16),
    #(14, 68),
    #(32, 256),
    #(32, 5),
    #(32, 3),
  ])
}

pub fn the_finders_messages_are_read_and_written_as_the_client_lays_them_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let empty = message_support.packed([])
  message_support.assert_codec(
    name: "0x5ef",
    body: queue_bits(),
    value: FinderQueue(
      match_type: match_type.Dungeon,
      matching_game_map_ids: [11, 16],
      matching_game_type_id: 68,
      queue_flags: 256,
      roles: 5,
      prime_level: 3,
    ),
    encode: finder_queue.encode,
    decode: finder_queue.decode,
  )
  message_support.assert_codec(
    name: "0x5f3",
    body: queue_bits(),
    value: FinderQueueAsGroup(
      match_type: match_type.Dungeon,
      matching_game_map_ids: [11, 16],
      matching_game_type_id: 68,
      queue_flags: 256,
      roles: 5,
      prime_level: 3,
    ),
    encode: finder_queue_as_group.encode,
    decode: finder_queue_as_group.decode,
  )
  message_support.assert_codec(
    name: "0x5b4",
    body: empty,
    value: FinderLeaveAllQueues,
    encode: finder_leave_all_queues.encode,
    decode: finder_leave_all_queues.decode,
  )
  message_support.assert_codec(
    name: "0x5b5",
    body: message_support.packed([#(5, 1)]),
    value: FinderLeaveQueue(match_type: match_type.Dungeon),
    encode: finder_leave_queue.encode,
    decode: finder_leave_queue.decode,
  )
  message_support.assert_codec(
    name: "0x5c8",
    body: message_support.packed([#(1, 1)]),
    value: FinderReadyAnswer(accepted: 1),
    encode: finder_ready_answer.encode,
    decode: finder_ready_answer.decode,
  )
  message_support.assert_codec(
    name: "0x5da",
    body: empty,
    value: FinderLeaveMatch,
    encode: finder_leave_match.encode,
    decode: finder_leave_match.decode,
  )
  message_support.assert_codec(
    name: "0x606",
    body: empty,
    value: FinderTeleport,
    encode: finder_teleport.encode,
    decode: finder_teleport.decode,
  )
  message_support.assert_codec(
    name: "0x5df",
    body: message_support.packed([
      #(5, 1),
      #(32, 1),
      #(32, 11),
      #(14, 68),
      #(32, 256),
      #(5, 2),
      #(1, 1),
      #(32, 1500),
      #(32, 45_000),
      #(32, 4),
    ]),
    value: FinderQueueJoined(
      match_type: match_type.Dungeon,
      matching_game_map_ids: [11],
      matching_game_type_id: 68,
      queue_flags: 256,
      queued_match_type: match_type.Other(2),
      as_group: 1,
      time_in_queue_ms: 1500,
      average_wait_ms: 45_000,
      roles: 4,
    ),
    encode: finder_queue_joined.encode,
    decode: finder_queue_joined.decode,
  )
  message_support.assert_codec(
    name: "0x5e1",
    body: message_support.packed([#(6, 23), #(4, 5)]),
    value: FinderResult(
      result: match_queue_result.NotWaitingToAccept,
      status: 5,
    ),
    encode: finder_result.encode,
    decode: finder_result.decode,
  )
  // Status 4 bits, the joined type and the second type 5 each, then one bit for each of the 16
  // match types: here those of the Dungeon (1) and of the last (15) are set.
  message_support.assert_codec(
    name: "0x5e3",
    body: message_support.packed([
      #(4, 5),
      #(5, 16),
      #(5, 1),
      #(1, 0),
      #(1, 1),
      #(13, 0),
      #(1, 1),
    ]),
    value: FinderState(
      status: 5,
      joined_match_type: match_type.NoMatchType,
      ready_match_type: match_type.Dungeon,
      queued_battleground: 0,
      queued_dungeon: 1,
      queued_adventure: 0,
      queued_arena: 0,
      queued_warplot: 0,
      queued_rated_battleground: 0,
      queued_open_arena: 0,
      queued_event: 0,
      queued_shiphand: 0,
      queued_world_story: 0,
      queued_prime_level_dungeon: 0,
      queued_prime_level_expedition: 0,
      queued_prime_level_adventure: 0,
      queued_scaled_prime_level_adventure: 0,
      queued_scaled_prime_level_dungeon: 0,
      queued_scaled_prime_level_expedition: 1,
    ),
    encode: finder_state.encode,
    decode: finder_state.decode,
  )
  message_support.assert_codec(
    name: "0x5ca",
    body: message_support.packed([#(5, 1), #(32, 3), #(32, 2)]),
    value: FinderMatchReady(
      match_type: match_type.Dungeon,
      allies_waiting: 3,
      enemies_waiting: 2,
    ),
    encode: finder_match_ready.encode,
    decode: finder_match_ready.decode,
  )
  message_support.assert_codec(
    name: "0x5cc",
    body: message_support.packed([#(1, 1)]),
    value: FinderMemberAccepted(ally: 1),
    encode: finder_member_accepted.encode,
    decode: finder_member_accepted.decode,
  )
  message_support.assert_codec(
    name: "0x5bc",
    body: empty,
    value: FinderReadyCheckOff,
    encode: finder_ready_check_off.encode,
    decode: finder_ready_check_off.decode,
  )
  message_support.assert_codec(
    name: "0x5c6",
    body: message_support.packed([#(14, 113)]),
    value: FinderMatchJoined(matching_game_map_id: 113),
    encode: finder_match_joined.encode,
    decode: finder_match_joined.decode,
  )
  message_support.assert_codec(
    name: "0x5bf",
    body: message_support.packed([#(32, 113)]),
    value: FinderMatchEntered(matching_game_map_id: 113),
    encode: finder_match_entered.encode,
    decode: finder_match_entered.decode,
  )
  message_support.assert_codec(
    name: "0x5c0",
    body: empty,
    value: FinderMatchExited,
    encode: finder_match_exited.encode,
    decode: finder_match_exited.decode,
  )
  message_support.assert_codec(
    name: "0x5dc",
    body: message_support.packed([#(5, 1)]),
    value: FinderMatchLeft(match_type: match_type.Dungeon),
    encode: finder_match_left.encode,
    decode: finder_match_left.decode,
  )
}

/// The type 5, the flags and the roles 32 each (`opcode.0x5f8`, `0x5f9`).
fn random_bits() -> BitArray {
  message_support.packed([#(5, 1), #(32, 256), #(32, 5)])
}

pub fn the_party_finders_messages_are_read_and_written_as_the_client_lays_them_out_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_codec(
    name: "0x5f8",
    body: random_bits(),
    value: FinderQueueRandom(
      match_type: match_type.Dungeon,
      queue_flags: 256,
      roles: 5,
    ),
    encode: finder_queue_random.encode,
    decode: finder_queue_random.decode,
  )
  message_support.assert_codec(
    name: "0x5f9",
    body: random_bits(),
    value: FinderQueueRandomAsGroup(
      match_type: match_type.Dungeon,
      queue_flags: 256,
      roles: 5,
    ),
    encode: finder_queue_random_as_group.encode,
    decode: finder_queue_random_as_group.decode,
  )
  message_support.assert_codec(
    name: "0x5b6",
    body: message_support.packed([#(5, 1)]),
    value: FinderLeaveQueueAsGroup(match_type: match_type.Dungeon),
    encode: finder_leave_queue_as_group.encode,
    decode: finder_leave_queue_as_group.decode,
  )
  message_support.assert_codec(
    name: "0x5b2",
    body: message_support.packed([#(5, 1), #(32, 6), #(1, 1)]),
    value: FinderRoleAnswer(
      match_type: match_type.Dungeon,
      roles: 6,
      accepted: 1,
    ),
    encode: finder_role_answer.encode,
    decode: finder_role_answer.decode,
  )
  message_support.assert_codec(
    name: "0x5f1",
    body: message_support.packed([#(1, 1)]),
    value: FinderRoleCheck(must_choose_role: 1),
    encode: finder_role_check.encode,
    decode: finder_role_check.decode,
  )
  message_support.assert_codec(
    name: "0x600",
    body: message_support.packed([#(14, 3), #(64, 70_001), #(32, 2)]),
    value: FinderMemberRoles(realm_id: 3, character_id: 70_001, roles: 2),
    encode: finder_member_roles.encode,
    decode: finder_member_roles.decode,
  )
}

/// The votes, the finished match and the penalties (`opcode.0x5d1` and on, `opcode.0x5d9`): the
/// penalties are one 32-bit time for each match type, in `MatchMakingLib.MatchType`'s order.
pub fn the_vote_and_finish_messages_are_read_and_written_as_the_client_lays_them_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let empty = message_support.packed([])
  message_support.assert_codec(
    name: "0x5d1",
    body: message_support.packed([#(14, 3), #(64, 70_001)]),
    value: FinderKickVoteStart(realm_id: 3, character_id: 70_001),
    encode: finder_kick_vote_start.encode,
    decode: finder_kick_vote_start.decode,
  )
  message_support.assert_codec(
    name: "0x617",
    body: message_support.packed([#(14, 4), #(64, 70_002), #(1, 1)]),
    value: FinderKickVote(realm_id: 4, character_id: 70_002, vote: 1),
    encode: finder_kick_vote.encode,
    decode: finder_kick_vote.decode,
  )
  message_support.assert_codec(
    name: "0x5d3",
    body: empty,
    value: FinderDisbandVoteStart,
    encode: finder_disband_vote_start.encode,
    decode: finder_disband_vote_start.decode,
  )
  message_support.assert_codec(
    name: "0x624",
    body: message_support.packed([#(1, 1)]),
    value: FinderDisbandVote(vote: 1),
    encode: finder_disband_vote.encode,
    decode: finder_disband_vote.decode,
  )
  message_support.assert_codec(
    name: "0x614",
    body: message_support.packed([
      #(14, 5),
      #(64, 70_003),
      #(14, 6),
      #(64, 70_004),
    ]),
    value: FinderKickVoteStarted(
      starter_realm_id: 5,
      starter_character_id: 70_003,
      target_realm_id: 6,
      target_character_id: 70_004,
    ),
    encode: finder_kick_vote_started.encode,
    decode: finder_kick_vote_started.decode,
  )
  message_support.assert_codec(
    name: "0x60d",
    body: empty,
    value: FinderKickVoteCancelled,
    encode: finder_kick_vote_cancelled.encode,
    decode: finder_kick_vote_cancelled.decode,
  )
  message_support.assert_codec(
    name: "0x612",
    body: empty,
    value: FinderKickVoteFailed,
    encode: finder_kick_vote_failed.encode,
    decode: finder_kick_vote_failed.decode,
  )
  message_support.assert_codec(
    name: "0x61a",
    body: empty,
    value: FinderKickVotePassed,
    encode: finder_kick_vote_passed.encode,
    decode: finder_kick_vote_passed.decode,
  )
  message_support.assert_codec(
    name: "0x616",
    body: message_support.packed([#(6, 20), #(32, 300_000)]),
    value: FinderKickRefused(
      result: match_queue_result.PersonalKickCooldown,
      cooldown_ms: 300_000,
    ),
    encode: finder_kick_refused.encode,
    decode: finder_kick_refused.decode,
  )
  message_support.assert_codec(
    name: "0x623",
    body: message_support.packed([#(6, 30), #(32, 299_999)]),
    value: FinderDisbandRefused(
      result: match_queue_result.PersonalSurrenderCooldown,
      cooldown_ms: 299_999,
    ),
    encode: finder_disband_refused.encode,
    decode: finder_disband_refused.decode,
  )
  message_support.assert_codec(
    name: "0x621",
    body: empty,
    value: FinderDisbandVoteStarted,
    encode: finder_disband_vote_started.encode,
    decode: finder_disband_vote_started.decode,
  )
  message_support.assert_codec(
    name: "0x61f",
    body: empty,
    value: FinderDisbandVoteFailed,
    encode: finder_disband_vote_failed.encode,
    decode: finder_disband_vote_failed.decode,
  )
  message_support.assert_codec(
    name: "0x5be",
    body: empty,
    value: FinderMatchFinished,
    encode: finder_match_finished.encode,
    decode: finder_match_finished.decode,
  )
  message_support.assert_codec(
    name: "0x5d9",
    body: message_support.packed([
      #(32, 101),
      #(32, 102),
      #(32, 103),
      #(32, 104),
      #(32, 105),
      #(32, 106),
      #(32, 107),
      #(32, 108),
      #(32, 109),
      #(32, 110),
      #(32, 111),
      #(32, 112),
      #(32, 113),
      #(32, 114),
      #(32, 115),
      #(32, 116),
    ]),
    value: FinderPenalties(
      battleground_ms: 101,
      dungeon_ms: 102,
      adventure_ms: 103,
      arena_ms: 104,
      warplot_ms: 105,
      rated_battleground_ms: 106,
      open_arena_ms: 107,
      event_ms: 108,
      shiphand_ms: 109,
      world_story_ms: 110,
      prime_level_dungeon_ms: 111,
      prime_level_expedition_ms: 112,
      prime_level_adventure_ms: 113,
      scaled_prime_level_adventure_ms: 114,
      scaled_prime_level_dungeon_ms: 115,
      scaled_prime_level_expedition_ms: 116,
    ),
    encode: finder_penalties.encode,
    decode: finder_penalties.decode,
  )
}
