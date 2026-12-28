//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `finder`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/finder_disband_vote.{type FinderDisbandVote}
import genesis_prime/data/message/finder_disband_vote_start.{
  type FinderDisbandVoteStart,
}
import genesis_prime/data/message/finder_kick_vote.{type FinderKickVote}
import genesis_prime/data/message/finder_kick_vote_start.{
  type FinderKickVoteStart,
}
import genesis_prime/data/message/finder_leave_all_queues.{
  type FinderLeaveAllQueues,
}
import genesis_prime/data/message/finder_leave_match.{type FinderLeaveMatch}
import genesis_prime/data/message/finder_leave_queue.{type FinderLeaveQueue}
import genesis_prime/data/message/finder_leave_queue_as_group.{
  type FinderLeaveQueueAsGroup,
}
import genesis_prime/data/message/finder_queue.{type FinderQueue}
import genesis_prime/data/message/finder_queue_as_group.{type FinderQueueAsGroup}
import genesis_prime/data/message/finder_queue_random.{type FinderQueueRandom}
import genesis_prime/data/message/finder_queue_random_as_group.{
  type FinderQueueRandomAsGroup,
}
import genesis_prime/data/message/finder_ready_answer.{type FinderReadyAnswer}
import genesis_prime/data/message/finder_role_answer.{type FinderRoleAnswer}
import genesis_prime/data/message/finder_teleport.{type FinderTeleport}

/// A message the feature takes, with what it says.
pub type FinderAsked {
  /// 0x05EF: the group finder's queue of a player alone: one match type and
  /// every map ticked in it.
  FinderQueue(message: FinderQueue)
  /// 0x05F3: the group finder's queue of a group, which its leader sends.
  FinderQueueAsGroup(message: FinderQueueAsGroup)
  /// 0x05F8: a queue of a player alone for a match type that names no map.
  FinderQueueRandom(message: FinderQueueRandom)
  /// 0x05F9: a group's queue for a match type that names no map, which its
  /// leader sends.
  FinderQueueRandomAsGroup(message: FinderQueueRandomAsGroup)
  /// 0x05B6: the group leaves the queue of one match type, which its leader
  /// sends.
  FinderLeaveQueueAsGroup(message: FinderLeaveQueueAsGroup)
  /// 0x05B2: the answer to a role check.
  FinderRoleAnswer(message: FinderRoleAnswer)
  /// 0x05B4: the player leaves every queue; an empty body.
  FinderLeaveAllQueues(message: FinderLeaveAllQueues)
  /// 0x05B5: the player leaves the queue of one match type.
  FinderLeaveQueue(message: FinderLeaveQueue)
  /// 0x05C8: the answer to the match-ready window.
  FinderReadyAnswer(message: FinderReadyAnswer)
  /// 0x05DA: the match panel's Leave Group: the player leaves its match; an
  /// empty body.
  FinderLeaveMatch(message: FinderLeaveMatch)
  /// 0x0606: the match panel's Teleport to Instance: take me into my match; an
  /// empty body.
  FinderTeleport(message: FinderTeleport)
  /// 0x05D1: the player menu's Vote to kick, or /votekick: a vote to kick the
  /// named player starts.
  FinderKickVoteStart(message: FinderKickVoteStart)
  /// 0x0617: a vote in a vote to kick: the player it is about and whether to
  /// kick it.
  FinderKickVote(message: FinderKickVote)
  /// 0x05D3: a vote to disband the match starts; an empty body.
  FinderDisbandVoteStart(message: FinderDisbandVoteStart)
  /// 0x0624: a vote in a vote to disband.
  FinderDisbandVote(message: FinderDisbandVote)
}
