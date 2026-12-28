//// A character's side of the group finder: what its client may ask, what each answer of the
//// groups service's finder (`finder_rule`) writes, and the match the player is in.
////
//// ```
//// the client's button ─▶ asked ─▶ refused here, or an ask ─▶ finder_rule
//// finder_rule's notice ─▶ delivered ─▶ frames, and the move into the match's copy
////                                   └─▶ a role check of maps it may not play: an ask
//// a map entered ─▶ arrived ─▶ inside or outside, and a move still owed
//// the dungeon's event ended ─▶ dungeon_ended ─▶ an ask: the match is finished
//// the link's claim is back ─▶ resumed ─▶ a move still owed
//// ```
////
//// - **Who checks what.** Here: what the client's tables say of the maps, the level, the
////   flags and the roles, for each member of a party when its role check comes, as each
////   connection holds its player's level. The service: parties and places.
//// - **Votes** to kick and to disband start only from inside the match's copy and are cast
////   from anywhere; the service judges them (`finder_rule`), and the windows are the
////   client's.
//// - **The maps** are those of the built dungeons (genesis_prime/data/world/dungeon); a
////   random queue holds the ones the player may play, and carries queue flag 1, which the
////   client never sends and reads as random (`0x14073bc90`).
//// - **Statuses** (`opcode.0x5e3.status`): the client ends the match it holds at 0 and at 10
////   and above, and a role check also at 1 and 6, so a player in a match is sent 6 and one in
////   a role check 3 as the leader and 4 as a member. The names of 2 to 5 are this project's
////   guess, from bezgelor.
//// - **The count of 0x05CA** holds the player itself: this project's guess, from bezgelor. The
////   client works with either count (`opcode.0x5ca`).
//// - **Results** are the client's `MatchMakingLib.MatchQueueResult`. That a veteran queue, a
////   prime level and a match type other than a dungeon are refused as an invalid game is this
////   project's guess.

import genesis_prime/character/residence/residence_map
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/finder_disband_refused.{FinderDisbandRefused}
import genesis_prime/data/message/finder_disband_vote_failed.{
  FinderDisbandVoteFailed,
}
import genesis_prime/data/message/finder_disband_vote_started.{
  FinderDisbandVoteStarted,
}
import genesis_prime/data/message/finder_kick_refused.{FinderKickRefused}
import genesis_prime/data/message/finder_kick_vote_cancelled.{
  FinderKickVoteCancelled,
}
import genesis_prime/data/message/finder_kick_vote_failed.{FinderKickVoteFailed}
import genesis_prime/data/message/finder_kick_vote_passed.{FinderKickVotePassed}
import genesis_prime/data/message/finder_kick_vote_started.{
  FinderKickVoteStarted,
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
import genesis_prime/data/message/finder_queue_joined.{FinderQueueJoined}
import genesis_prime/data/message/finder_ready_check_off.{FinderReadyCheckOff}
import genesis_prime/data/message/finder_result.{FinderResult}
import genesis_prime/data/message/finder_role_answer.{type FinderRoleAnswer}
import genesis_prime/data/message/finder_role_check.{FinderRoleCheck}
import genesis_prime/data/message/finder_state.{FinderState}
import genesis_prime/data/message/match_queue_result.{type MatchQueueResult}
import genesis_prime/data/message/match_type.{type MatchType}
import genesis_prime/data/table/id.{MatchingGameMapId, MatchingGameTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/data/world/dungeon
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{type Identity, Identity}
import genesis_prime/platform/groups/match_rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogInfo, LogWarning}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The queue flag 0x5df gives a random queue, which no client's queue carries
/// (`0x14073bc90`).
const random_flag = 1

/// The queue flag of a veteran queue (`0x140b51560`), the only one a dungeon's queue can carry.
const veteran = 0x100

/// The game type a queue names when it has none (`opcode.0x5ef`).
const no_matching_game_type = MatchingGameTypeId(0)

/// What the client holds of the finder. In a role check, `maps` are those of the check numbered
/// `number` that the player may play.
pub type State {
  Nowhere
  RoleChecking(number: Int, maps: List(Int), leads: Bool)
  Queued
  Checking
  Matched(match: Match)
}

/// What a move into a match's copy asks first.
pub type Entering {
  AsItIs
  /// The copy is to be reset, unless it was made new since the match's start.
  ResetFirst(started_unix_ms: Int)
}

/// The match the player is in: its MatchingGameMap row and dungeon copy, whether the player
/// arrived in it, whether it is leaving it, by the match panel or a passed vote, and, while
/// a move into it is owed, how. A move is owed from its start until it is made or refused,
/// so a map change or a leave of the match in between cannot lose or repeat it.
pub type Match {
  Match(
    matching_game_map_id: Int,
    copy: MapId,
    inside: Bool,
    leaving: Bool,
    owed: Option(Entering),
  )
}

/// What the feature reads of the player as the client asks something.
pub type Player {
  Player(
    tables: table_store.Tables,
    level: Int,
    class_id: Int,
    dead: Bool,
    stands: Option(MapId),
  )
}

pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  /// The player is moved into the match's copy `copy`, as `entering` says.
  Enters(copy: MapId, entering: Entering)
  MovesOut
}

pub fn new() -> State {
  Nowhere
}

/// A button of the finder: what it asks of the groups service, if anything, and what is done
/// after the service is asked. `up` is whether the service can be told.
pub fn asked(
  state state: State,
  player player: Player,
  up up: Bool,
  asked asked: FinderAsked,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case asked {
    finder_asked.FinderQueue(message:) ->
      queue(
        state,
        player,
        up,
        Wanted(
          match_type: message.match_type,
          maps: message.matching_game_map_ids,
          matching_game_type_id: message.matching_game_type_id,
          queue_flags: message.queue_flags,
          roles: message.roles,
          prime_level: message.prime_level,
          random: False,
          as_party: False,
        ),
      )
    finder_asked.FinderQueueAsGroup(message:) ->
      queue(
        state,
        player,
        up,
        Wanted(
          match_type: message.match_type,
          maps: message.matching_game_map_ids,
          matching_game_type_id: message.matching_game_type_id,
          queue_flags: message.queue_flags,
          roles: message.roles,
          prime_level: message.prime_level,
          random: False,
          as_party: True,
        ),
      )
    finder_asked.FinderQueueRandom(message:) ->
      queue(
        state,
        player,
        up,
        random_wanted(
          message.match_type,
          message.queue_flags,
          message.roles,
          as_party: False,
        ),
      )
    finder_asked.FinderQueueRandomAsGroup(message:) ->
      queue(
        state,
        player,
        up,
        random_wanted(
          message.match_type,
          message.queue_flags,
          message.roles,
          as_party: True,
        ),
      )
    finder_asked.FinderRoleAnswer(message:) ->
      role_answer(state, player, message)
    finder_asked.FinderLeaveAllQueues(..) -> asks(state, finder_rule.LeaveQueue)
    finder_asked.FinderLeaveQueue(message:) ->
      leave_queue_of(state, message.match_type)
    finder_asked.FinderLeaveQueueAsGroup(message:) ->
      leave_queue_of(state, message.match_type)
    finder_asked.FinderReadyAnswer(message:) ->
      asks(state, finder_rule.Answer(accept: message.accepted == 1))
    finder_asked.FinderLeaveMatch(..) -> leave_match(state, player)
    finder_asked.FinderTeleport(..) -> unasked(teleport(state, player))
    finder_asked.FinderKickVoteStart(message:) ->
      start_vote(
        state,
        player,
        finder_rule.StartKick(Identity(
          realm_id: message.realm_id,
          character_id: message.character_id,
        )),
        otherwise: kick_refused(match_rule.KickUnmatched),
      )
    finder_asked.FinderKickVote(message:) ->
      asks(
        state,
        finder_rule.CastKick(
          target: Identity(
            realm_id: message.realm_id,
            character_id: message.character_id,
          ),
          yes: message.vote == 1,
        ),
      )
    finder_asked.FinderDisbandVoteStart(..) ->
      start_vote(
        state,
        player,
        finder_rule.StartDisband,
        otherwise: disband_refused(match_rule.DisbandUnmatched),
      )
    finder_asked.FinderDisbandVote(message:) ->
      asks(state, finder_rule.CastDisband(yes: message.vote == 1))
  }
}

/// What the groups service's finder told the player. `group_id` is the party it is in (0 for
/// none) and `stands` the map it is in, `None` between two. As with `asked`, it gives what is
/// then asked of the service, if anything.
pub fn delivered(
  state state: State,
  notice notice: finder_rule.Notice(Identity),
  group_id group_id: Int,
  character_id character_id: Int,
  stands stands: Option(MapId),
  may_play may_play: fn(Int) -> Bool,
  world_of world_of: fn(Int) -> Result(Int, Nil),
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case notice {
    finder_rule.Queued(maps:, roles:, random:, as_party:, average_wait_ms:) ->
      unasked(
        #(Queued, [
          queue_joined(maps, roles, random:, as_party:, average_wait_ms:),
          state_frame(Queued),
        ]),
      )
    finder_rule.Refused(why:) -> {
      let result = case why {
        finder_rule.HasPlace -> result_by_place(state)
        finder_rule.NotLeader -> match_queue_result.NotInGroup
        finder_rule.MemberOffline -> match_queue_result.OfflineGroupMember
        finder_rule.MemberBusy -> match_queue_result.GroupMemberMatching
        finder_rule.Barred -> match_queue_result.UnableToQueue
      }
      unasked(refused(state, result))
    }
    finder_rule.AsksRoles(number:, maps:, random:, leads:) ->
      asks_roles(number:, maps:, random:, leads:, may_play:)
    finder_rule.MemberRoles(member:, roles:) ->
      unasked(
        #(state, [
          sent(
            finder_member_roles.message_id,
            FinderMemberRoles(
              realm_id: member.realm_id,
              character_id: member.character_id,
              roles:,
            ),
            finder_member_roles.encode,
          ),
        ]),
      )
    finder_rule.RoleCheckFailed(why:) -> {
      let result = case why {
        finder_rule.Unanswered -> match_queue_result.Role
        finder_rule.NoneFit -> match_queue_result.Level
      }
      unasked(out_of_queue(result))
    }
    finder_rule.PartyLeftQueue(offline:) -> {
      let result = case offline {
        True -> match_queue_result.OfflineGroupMember
        False -> match_queue_result.Left
      }
      unasked(out_of_queue(result))
    }
    finder_rule.LeftQueue -> unasked(out_of_queue(match_queue_result.Left))
    finder_rule.MatchFound(players:) ->
      unasked(
        #(Checking, [
          sent(
            finder_match_ready.message_id,
            FinderMatchReady(
              match_type: match_type.Dungeon,
              allies_waiting: players,
              enemies_waiting: 0,
            ),
            finder_match_ready.encode,
          ),
          state_frame(Checking),
        ]),
      )
    finder_rule.MemberAccepted ->
      unasked(
        #(state, [
          sent(
            finder_member_accepted.message_id,
            FinderMemberAccepted(ally: 1),
            finder_member_accepted.encode,
          ),
        ]),
      )
    finder_rule.DroppedFromCheck(why:) -> {
      let why = case why {
        finder_rule.Declined -> match_queue_result.Declined
        finder_rule.Withdrew(offline: True) ->
          match_queue_result.OfflineGroupMember
        finder_rule.Withdrew(offline: False) -> match_queue_result.Left
      }
      unasked(
        #(Nowhere, [
          result_frame(match_queue_result.NotWaitingToAccept, Nowhere),
          result_frame(why, Nowhere),
          state_frame(Nowhere),
        ]),
      )
    }
    finder_rule.CheckCancelled ->
      unasked(
        #(Queued, [
          sent(
            finder_ready_check_off.message_id,
            FinderReadyCheckOff,
            finder_ready_check_off.encode,
          ),
          state_frame(Queued),
        ]),
      )
    finder_rule.MatchStarted(matching_game_map_id:, reset_since:) -> {
      let entering = case reset_since {
        Some(started_unix_ms) -> ResetFirst(started_unix_ms:)
        None -> AsItIs
      }
      unasked(match_shown(
        matching_game_map_id:,
        group_id:,
        character_id:,
        stands:,
        start: Some(entering),
        world_of:,
      ))
    }
    finder_rule.MatchShown(matching_game_map_id:) ->
      unasked(match_shown(
        matching_game_map_id:,
        group_id:,
        character_id:,
        stands:,
        start: None,
        world_of:,
      ))
    finder_rule.MatchFinished ->
      unasked(
        #(state, [
          sent(
            finder_match_finished.message_id,
            FinderMatchFinished,
            finder_match_finished.encode,
          ),
        ]),
      )
    finder_rule.Voting(news:) -> unasked(voting(state, news, stands))
    finder_rule.PenaltyLeft(left_ms:) -> unasked(#(state, [penalties(left_ms)]))
    finder_rule.MatchLeft ->
      unasked(#(Nowhere, [match_left(), state_frame(Nowhere)]))
  }
}

/// What the player is told of its match's votes.
fn voting(
  state: State,
  news: finder_rule.VoteNews(Identity),
  stands: Option(MapId),
) -> #(State, List(Effect)) {
  let told = fn(frame) { #(state, [frame]) }
  case news {
    finder_rule.KickStarted(starter:, target:) ->
      told(sent(
        finder_kick_vote_started.message_id,
        FinderKickVoteStarted(
          starter_realm_id: starter.realm_id,
          starter_character_id: starter.character_id,
          target_realm_id: target.realm_id,
          target_character_id: target.character_id,
        ),
        finder_kick_vote_started.encode,
      ))
    finder_rule.KickCancelled ->
      told(sent(
        finder_kick_vote_cancelled.message_id,
        FinderKickVoteCancelled,
        finder_kick_vote_cancelled.encode,
      ))
    finder_rule.KickFailed ->
      told(sent(
        finder_kick_vote_failed.message_id,
        FinderKickVoteFailed,
        finder_kick_vote_failed.encode,
      ))
    finder_rule.KickPassed ->
      told(sent(
        finder_kick_vote_passed.message_id,
        FinderKickVotePassed,
        finder_kick_vote_passed.encode,
      ))
    finder_rule.KickRefused(why:) -> told(kick_refused(why))
    finder_rule.DisbandStarted ->
      told(sent(
        finder_disband_vote_started.message_id,
        FinderDisbandVoteStarted,
        finder_disband_vote_started.encode,
      ))
    finder_rule.DisbandFailed ->
      told(sent(
        finder_disband_vote_failed.message_id,
        FinderDisbandVoteFailed,
        finder_disband_vote_failed.encode,
      ))
    finder_rule.DisbandRefused(why:) -> told(disband_refused(why))
    finder_rule.PutOut -> moved_out(state, stands)
  }
}

/// 0x0616 with the client's result, and the wait of the two it keeps one for.
fn kick_refused(why: match_rule.KickRefusal) -> Effect {
  let #(result, cooldown_ms) = case why {
    match_rule.KickUnmatched -> #(match_queue_result.VoteKickMustBeOnWorld, 0)
    match_rule.KickDisabled -> #(match_queue_result.VoteKickDisabled, 0)
    match_rule.KickOneself -> #(match_queue_result.CannotKickYourself, 0)
    match_rule.KickStranger -> #(match_queue_result.InvalidTeamMember, 0)
    match_rule.KickRunning -> #(match_queue_result.KickAlreadyActive, 0)
    match_rule.KickStarterWaits(left_ms:) -> #(
      match_queue_result.PersonalKickCooldown,
      left_ms,
    )
    match_rule.KickMatchWaits(left_ms:) -> #(
      match_queue_result.GlobalKickCooldown,
      left_ms,
    )
  }
  sent(
    finder_kick_refused.message_id,
    FinderKickRefused(result:, cooldown_ms:),
    finder_kick_refused.encode,
  )
}

/// 0x0623, as `kick_refused` for a vote to disband.
fn disband_refused(why: match_rule.DisbandRefusal) -> Effect {
  let #(result, cooldown_ms) = case why {
    match_rule.DisbandUnmatched -> #(
      match_queue_result.SurrenderMustBeOnWorld,
      0,
    )
    match_rule.DisbandFinished -> #(
      match_queue_result.SurrenderPermissionDenied,
      0,
    )
    match_rule.DisbandRunning -> #(match_queue_result.SurrenderAlreadyActive, 0)
    match_rule.DisbandStarterWaits(left_ms:) -> #(
      match_queue_result.PersonalSurrenderCooldown,
      left_ms,
    )
  }
  sent(
    finder_disband_refused.message_id,
    FinderDisbandRefused(result:, cooldown_ms:),
    finder_disband_refused.encode,
  )
}

/// Whether the player is in its match's copy, having arrived there.
fn is_inside(match: Match, stands: Option(MapId)) -> Bool {
  match.inside && stands == Some(match.copy)
}

/// A vote starts only from inside the match's copy, as the client's vote windows do
/// (`ui.vote_windows`); from anywhere else the player is told `otherwise`. A vote is cast
/// from anywhere.
fn start_vote(
  state: State,
  player: Player,
  ask: finder_rule.Ask(Identity),
  otherwise refusal: Effect,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case state {
    Matched(match) ->
      case is_inside(match, player.stands) {
        True -> asks(state, ask)
        False -> unasked(#(state, [refusal]))
      }
    Nowhere | RoleChecking(..) | Queued | Checking ->
      unasked(#(state, [refusal]))
  }
}

/// A player inside its match's copy is moved out of it at once, as it leaves the match. One
/// already on its way out stays so, and one still on its way in is not inside: whether it may
/// stay is judged at its arrival.
fn moved_out(state: State, stands: Option(MapId)) -> #(State, List(Effect)) {
  case state {
    Matched(match) ->
      case is_inside(match, stands) {
        True -> #(
          Matched(Match(..match, inside: False, leaving: True, owed: None)),
          [match_exited(), MovesOut],
        )
        False -> #(Matched(Match(..match, owed: None)), [])
      }
    Nowhere | RoleChecking(..) | Queued | Checking -> #(state, [])
  }
}

/// The player is out of the role check or the queue, for the reason `result` names.
fn out_of_queue(result: MatchQueueResult) -> #(State, List(Effect)) {
  #(Nowhere, [result_frame(result, Nowhere), state_frame(Nowhere)])
}

/// The dungeon's event of the map the player stands in has ended: the match whose copy that
/// is, is finished.
pub fn dungeon_ended(
  state state: State,
  stands stands: Option(MapId),
) -> Option(finder_rule.Ask(Identity)) {
  case state {
    Matched(match) ->
      case stands == Some(match.copy) {
        True -> Some(finder_rule.Finished)
        False -> None
      }
    Nowhere | RoleChecking(..) | Queued | Checking -> None
  }
}

/// The player entered `map`.
pub fn arrived(state state: State, map map: MapId) -> #(State, List(Effect)) {
  case state {
    Matched(match) if map == match.copy -> #(
      Matched(Match(..match, inside: True, leaving: False, owed: None)),
      [match_entered(match.matching_game_map_id)],
    )
    Matched(match) -> {
      let exited = case match.inside {
        True -> [match_exited()]
        False -> []
      }
      let state = Matched(Match(..match, inside: False, leaving: False))
      #(state, list.append(exited, resumed(state)))
    }
    Nowhere | RoleChecking(..) | Queued | Checking -> #(state, [])
  }
}

/// The player can be moved again: the move into the match's copy that is still owed.
pub fn resumed(state state: State) -> List(Effect) {
  case state {
    Matched(Match(copy:, owed: Some(entering), ..)) -> [
      Enters(copy:, entering:),
    ]
    Matched(Match(owed: None, ..))
    | Nowhere
    | RoleChecking(..)
    | Queued
    | Checking -> []
  }
}

/// The groups service is lost, and the queue, the ready check and the party with it: what the
/// client holds of them is cleared. The player stays where it stands.
pub fn lost(state state: State) -> #(State, List(Effect)) {
  let removed = result_frame(match_queue_result.RemovedByServer, Nowhere)
  let idle = state_frame(Nowhere)
  let effects = case state {
    Nowhere -> []
    RoleChecking(..) | Queued -> [removed, idle]
    Checking -> [
      result_frame(match_queue_result.NotWaitingToAccept, Nowhere),
      removed,
      idle,
    ]
    Matched(..) -> [match_left(), idle]
  }
  #(Nowhere, effects)
}

/// The player is owed the move into the match's copy `copy` as `owed` says, or is owed none.
pub fn owes(
  state state: State,
  copy copy: MapId,
  owed owed: Option(Entering),
) -> State {
  case state {
    Matched(match) if match.copy == copy -> Matched(Match(..match, owed:))
    Matched(..) | Nowhere | RoleChecking(..) | Queued | Checking -> state
  }
}

/// The move owed into `copy`, `None` for no move.
pub fn owed(state state: State, copy copy: MapId) -> Option(Entering) {
  case state {
    Matched(match) if match.copy == copy -> match.owed
    _ -> None
  }
}

/// Whether a player of `level` may play the dungeon of the MatchingGameMap row.
pub fn may_play(
  tables tables: table_store.Tables,
  level level: Int,
  map map: Int,
) -> Bool {
  result.is_ok(map_allowed(tables, level, match_type.Dungeon, map))
}

/// Whether the player is leaving, by the match panel or a passed vote, the match whose copy
/// is `map`.
pub fn is_leaving(state state: State, map map: MapId) -> Bool {
  case state {
    Matched(match) -> match.leaving && match.copy == map
    Nowhere | RoleChecking(..) | Queued | Checking -> False
  }
}

/// The World of the built dungeon the group finder queues for by the MatchingGameMap row.
pub fn world_of(
  tables tables: table_store.Tables,
  map map: Int,
) -> Result(Int, Nil) {
  dungeon.by_finder_map(tables:, map_id: map)
  |> result.map(fn(built) { built.world_id })
}

/// The server's gaps in the group finder, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    "The group finder queues for the four built dungeons alone: the built expeditions Infestation and Fragment Zero are reached only by their shuttles and transports, as no other match type is built, and no veteran queue or prime level.",
    "A player in a party cannot queue alone (0x05EF, 0x05F8): it is refused with result 14.",
    "No replacement is searched for: a match a player has left goes on short of one.",
    "A match whose players all stand in an already finished copy when it starts is not marked finished, so leaving it bars.",
    "A finished match is never closed by the server: each player leaves it itself.",
    "A vote window stays open, with a press that does nothing, for a player outside the dungeon who had not voted on a passed disband, and after a lost groups service.",
    "A vote that starts while a player loads in, or before it reconnects, is not shown to it.",
    "A vote may start in combat: results 25 and 32 are never sent.",
    "A party whose member, or former member, still stands in its old copy of the dungeon joins that run: the copy refuses the match's reset.",
    "A party cannot queue again while one of its players is still in a match, a player the finder added to it included. The client offers the button after a finish: it is refused with result 8, or 1 for a player alone, until each player has left the match (Leave Group in the match panel).",
    "A random queue gives no reward.",
    "A refusal of a ready check has no penalty: a player may queue and refuse again and again.",
    "The answer to a ready check (0x05C8) and the answer to a role check (0x05B2) name no check: one that crosses a cancelled check counts for the next one.",
    "The new average wait (0x0628) is not sent: the average wait of a queue is the one 0x05DF gave when it was joined.",
    "The wait after walking out of a dungeon is lost when the server or the groups service restarts; after a restart of the service alone, the client keeps the wait it was last told while the server lets it queue. Other group members are not told of it (0x0436), so a leader does not learn who is barred, and no PVE Deserter effect is shown.",
    "0x0412, which sets a group's instance difficulty, is not handled: no stock add-on calls it and there is no veteran dungeon.",
    "0x079A, which asks for the PvE leaderboard, is not handled: no leaderboard is built.",
  ]
  |> list.map(gap.Entry(area: "Group finder", missing: _))
}

// ---- what the client asks ----

/// A button that asks the groups service and does nothing else.
fn asks(
  state: State,
  ask: finder_rule.Ask(Identity),
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  #(state, Some(ask), [])
}

/// A button that asks the groups service nothing.
fn unasked(
  decided: #(State, List(Effect)),
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  #(decided.0, None, decided.1)
}

/// A queue's body, whichever of the four messages brought it: a random one names no map.
type Wanted {
  Wanted(
    match_type: MatchType,
    maps: List(Int),
    matching_game_type_id: Int,
    queue_flags: Int,
    roles: Int,
    prime_level: Int,
    random: Bool,
    as_party: Bool,
  )
}

fn random_wanted(
  kind: MatchType,
  queue_flags: Int,
  roles: Int,
  as_party as_party: Bool,
) -> Wanted {
  Wanted(
    match_type: kind,
    maps: [],
    matching_game_type_id: 0,
    queue_flags:,
    roles:,
    prime_level: 0,
    random: True,
    as_party:,
  )
}

fn queue(
  state: State,
  player: Player,
  up: Bool,
  wanted: Wanted,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case never_sent(player, wanted) {
    Some(why) -> #(state, None, [
      Log(LogWarning, "a queue the client never sends was refused: " <> why),
    ])
    None ->
      case allowed(state, player, wanted) {
        Error(result) -> unasked(refused(state, result))
        Ok(maps) ->
          case up, wanted.as_party {
            True, True ->
              asks(state, finder_rule.QueueParty(maps:, random: wanted.random))
            True, False ->
              asks(
                state,
                finder_rule.Queue(
                  maps:,
                  roles: wanted.roles,
                  random: wanted.random,
                ),
              )
            False, _ ->
              unasked(refused(state, match_queue_result.UnableToQueue))
          }
      }
  }
}

/// The roles a class may queue with (`opcode.0x5b2`).
fn class_roles(class_id: Int) -> Int {
  case class_id {
    1 | 2 | 5 -> int.bitwise_or(finder_rule.tank, finder_rule.damage)
    3 | 4 | 7 -> int.bitwise_or(finder_rule.healer, finder_rule.damage)
    _ -> 0
  }
}

/// Whether `roles` holds only roles of the player's class.
fn of_class(player: Player, roles: Int) -> Bool {
  int.bitwise_and(roles, int.bitwise_not(class_roles(player.class_id))) == 0
}

/// What this queue holds that no client's queue does, which ends at the log.
fn never_sent(player: Player, wanted: Wanted) -> Option(String) {
  let rows = list.length(matching_game_map.all(player.tables))
  // The match types whose queue names a MatchingGameType (`opcode.0x5ef`).
  let typed = case wanted.match_type {
    match_type.Arena | match_type.Warplot | match_type.OpenArena -> True
    match_type.Dungeon | match_type.NoMatchType | match_type.Other(_) -> False
  }
  let game_type = MatchingGameTypeId(wanted.matching_game_type_id)
  // 16 is no match type, and the field's 5 bits hold up to 31.
  use <- bool.guard(
    match_type.to_value(wanted.match_type)
      >= match_type.to_value(match_type.NoMatchType),
    Some("its match type"),
  )
  use <- bool.guard(
    !of_class(player, wanted.roles),
    Some("a role the class cannot play"),
  )
  use <- bool.guard(
    wanted.queue_flags != 0 && wanted.queue_flags != veteran,
    Some("a queue flag no dungeon may have"),
  )
  use <- bool.guard(
    list.length(wanted.maps) > rows,
    Some("more maps than there are"),
  )
  use <- bool.guard(
    !typed && game_type != no_matching_game_type,
    Some("a game type on a queue that has none"),
  )
  None
}

/// The maps queued for, or the result the queue is refused with: the client's own checks
/// (`0x1405c4690`, `0x1405c48e0`), then what the server has not built. A random queue's maps
/// are the built ones the player may play. A party's queue is judged by the service for the
/// places of its members, the leader's with them.
fn allowed(
  state: State,
  player: Player,
  wanted: Wanted,
) -> Result(List(Int), MatchQueueResult) {
  use <- bool.guard(wanted.roles == 0, Error(match_queue_result.Role))
  use _ <- result.try(
    list.try_map(wanted.maps, map_allowed(
      player.tables,
      player.level,
      wanted.match_type,
      _,
    )),
  )
  use <- bool.guard(
    !wanted.as_party && state != Nowhere,
    Error(result_by_place(state)),
  )
  let built =
    list.all(wanted.maps, fn(map) {
      result.is_ok(dungeon.by_finder_map(tables: player.tables, map_id: map))
    })
  use <- bool.guard(
    !built
      || wanted.queue_flags != 0
      || wanted.prime_level != 0
      || wanted.match_type != match_type.Dungeon,
    Error(match_queue_result.InvalidGame),
  )
  let maps = case wanted.random {
    True ->
      list.filter(dungeon.finder_maps(player.tables), may_play(
        player.tables,
        player.level,
        _,
      ))
    False -> list.unique(wanted.maps)
  }
  case maps, wanted.random {
    [], True -> Error(match_queue_result.UnableToQueue)
    [], False -> Error(match_queue_result.InvalidGame)
    _, _ -> Ok(maps)
  }
}

/// The client's check of one MatchingGameMap before a queue.
fn map_allowed(
  tables: table_store.Tables,
  level: Int,
  kind_queued: MatchType,
  map_id: Int,
) -> Result(Nil, MatchQueueResult) {
  let rows = {
    use map <- result.try(matching_game_map.get(
      tables:,
      id: MatchingGameMapId(map_id),
    ))
    matching_game_type.get(
      tables:,
      id: MatchingGameTypeId(map.matching_game_type_id),
    )
  }
  use kind <- result.try(result.replace_error(
    rows,
    match_queue_result.InvalidGame,
  ))
  use <- bool.guard(
    level < kind.min_level || level > kind.max_level,
    Error(match_queue_result.Level),
  )
  use <- bool.guard(
    match_type.from_value(kind.match_type_enum) != kind_queued,
    Error(match_queue_result.TypeMismatch),
  )
  Ok(Nil)
}

/// The result of a press the player's place refuses: that it is in a match when it has one,
/// ready or joined, else that it cannot queue.
fn result_by_place(state: State) -> MatchQueueResult {
  case state {
    Checking | Matched(..) -> match_queue_result.InGame
    Nowhere | RoleChecking(..) | Queued -> match_queue_result.UnableToQueue
  }
}

fn refused(state: State, result: MatchQueueResult) -> #(State, List(Effect)) {
  #(state, [result_frame(result, state)])
}

/// The leave of the queue of one match type.
fn leave_queue_of(
  state: State,
  kind: MatchType,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case kind == match_type.Dungeon {
    True -> asks(state, finder_rule.LeaveQueue)
    False -> #(state, None, [
      Log(LogWarning, "a leave of a queue of a match type never queued for"),
    ])
  }
}

/// A role check of the party's queue reaches the player: it is shown the role window, or says
/// at once that it cannot play the maps.
fn asks_roles(
  number number: Int,
  maps maps: List(Int),
  random random: Bool,
  leads leads: Bool,
  may_play may_play: fn(Int) -> Bool,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  let playable = list.filter(maps, may_play)
  let fits = case random {
    True -> playable != []
    False -> playable == maps
  }
  let state = RoleChecking(number:, maps: playable, leads:)
  case fits {
    True -> unasked(#(state, [state_frame(state), role_window()]))
    False ->
      asks(
        state,
        finder_rule.RoleAnswer(check: number, reply: finder_rule.Unfit),
      )
  }
}

/// 0x05B2. An accept with no role is sent behind a loading screen, where the client knows no
/// class (`0x1405c36e0`): the window is built again.
fn role_answer(
  state: State,
  player: Player,
  message: FinderRoleAnswer,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  let refused_answer = fn(why) {
    #(state, None, [Log(LogWarning, "a role answer was refused: " <> why)])
  }
  case state {
    Nowhere | Queued | Checking | Matched(..) ->
      refused_answer("no role check is open")
    RoleChecking(number:, maps:, ..) -> {
      let answers = fn(reply) {
        asks(state, finder_rule.RoleAnswer(check: number, reply:))
      }
      use <- bool.lazy_guard(message.match_type != match_type.Dungeon, fn() {
        refused_answer("another match type")
      })
      case message.accepted == 1, message.roles {
        False, 0 -> answers(finder_rule.Declines)
        False, _ -> refused_answer("a decline with a role")
        True, 0 -> #(state, None, [role_window()])
        True, roles ->
          case of_class(player, roles) {
            True -> answers(finder_rule.Takes(roles:, maps:))
            False -> refused_answer("a role the class cannot play")
          }
      }
    }
  }
}

/// The match panel's Leave Group.
fn leave_match(
  state: State,
  player: Player,
) -> #(State, Option(finder_rule.Ask(Identity)), List(Effect)) {
  case state {
    Matched(..) -> {
      let #(state, out) = moved_out(state, player.stands)
      #(state, Some(finder_rule.LeaveMatch), out)
    }
    Nowhere | RoleChecking(..) | Queued | Checking -> #(state, None, [
      Log(LogWarning, "a leave of a match by a player in none"),
    ])
  }
}

/// The match panel's Teleport to Instance.
fn teleport(state: State, player: Player) -> #(State, List(Effect)) {
  case state {
    Matched(match) ->
      case player.dead, player.stands == Some(match.copy) {
        True, _ -> #(state, [
          Log(LogWarning, "a teleport of a dead player was refused"),
        ])
        False, True -> #(state, [
          Log(LogInfo, "a teleport into the copy the player is in was refused"),
        ])
        // Pressed while the start's own move is owed, it keeps that move's reset.
        False, False -> #(state, [
          Enters(copy: match.copy, entering: option.unwrap(match.owed, AsItIs)),
        ])
      }
    Nowhere | RoleChecking(..) | Queued | Checking ->
      refused(state, match_queue_result.NotQueued)
  }
}

// ---- what the client is sent ----

/// The status of 0x05E1 and 0x05E3.
fn status(state: State) -> Int {
  case state {
    Nowhere -> 0
    RoleChecking(leads: True, ..) -> 3
    RoleChecking(leads: False, ..) -> 4
    Queued -> 1
    Checking -> 5
    Matched(..) -> 6
  }
}

/// The match the player is in, as it starts (`start`, how its move into the copy is made) or
/// as a player who enters the world is shown it.
fn match_shown(
  matching_game_map_id map: Int,
  group_id group_id: Int,
  character_id character_id: Int,
  stands stands: Option(MapId),
  start start: Option(Entering),
  world_of world_of: fn(Int) -> Result(Int, Nil),
) -> #(State, List(Effect)) {
  case world_of(map) {
    Error(Nil) -> #(Nowhere, [
      Log(LogWarning, "a match of a map with no dungeon was dropped"),
    ])
    Ok(world_id) -> {
      let instance = residence_map.instance_of(number: character_id, group_id:)
      let copy = MapId(world_id:, instance:)
      let inside = stands == Some(copy)
      let match =
        Match(
          matching_game_map_id: map,
          copy:,
          inside:,
          leaving: False,
          owed: None,
        )
      let state = Matched(match)
      let moves = case inside, start {
        True, _ -> [match_entered(map)]
        False, Some(entering) -> [Enters(copy:, entering:)]
        False, None -> []
      }
      #(state, [
        sent(
          finder_match_joined.message_id,
          FinderMatchJoined(matching_game_map_id: map),
          finder_match_joined.encode,
        ),
        state_frame(state),
        ..moves
      ])
    }
  }
}

fn role_window() -> Effect {
  sent(
    finder_role_check.message_id,
    FinderRoleCheck(must_choose_role: 1),
    finder_role_check.encode,
  )
}

fn queue_joined(
  maps: List(Int),
  roles: Int,
  random random: Bool,
  as_party as_party: Bool,
  average_wait_ms average_wait_ms: Int,
) -> Effect {
  let queue_flags = case random {
    True -> random_flag
    False -> 0
  }
  let as_group = case as_party {
    True -> 1
    False -> 0
  }
  sent(
    finder_queue_joined.message_id,
    FinderQueueJoined(
      match_type: match_type.Dungeon,
      matching_game_map_ids: maps,
      matching_game_type_id: 0,
      queue_flags:,
      queued_match_type: match_type.Dungeon,
      as_group:,
      time_in_queue_ms: 0,
      average_wait_ms:,
      roles:,
    ),
    finder_queue_joined.encode,
  )
}

fn match_entered(map: Int) -> Effect {
  sent(
    finder_match_entered.message_id,
    FinderMatchEntered(matching_game_map_id: map),
    finder_match_entered.encode,
  )
}

/// 0x05D9: a dungeon is all the finder queues for, so its slot, match type 1, holds the one
/// wait there is.
fn penalties(dungeon_ms: Int) -> Effect {
  sent(
    finder_penalties.message_id,
    FinderPenalties(
      battleground_ms: 0,
      dungeon_ms:,
      adventure_ms: 0,
      arena_ms: 0,
      warplot_ms: 0,
      rated_battleground_ms: 0,
      open_arena_ms: 0,
      event_ms: 0,
      shiphand_ms: 0,
      world_story_ms: 0,
      prime_level_dungeon_ms: 0,
      prime_level_expedition_ms: 0,
      prime_level_adventure_ms: 0,
      scaled_prime_level_adventure_ms: 0,
      scaled_prime_level_dungeon_ms: 0,
      scaled_prime_level_expedition_ms: 0,
    ),
    finder_penalties.encode,
  )
}

fn match_exited() -> Effect {
  sent(
    finder_match_exited.message_id,
    FinderMatchExited,
    finder_match_exited.encode,
  )
}

fn match_left() -> Effect {
  sent(
    finder_match_left.message_id,
    FinderMatchLeft(match_type: match_type.Dungeon),
    finder_match_left.encode,
  )
}

fn result_frame(result: MatchQueueResult, state: State) -> Effect {
  sent(
    finder_result.message_id,
    FinderResult(result:, status: status(state)),
    finder_result.encode,
  )
}

/// 0x05E3 as the client holds `state`: its match, the match it is asked to accept and its
/// Dungeon queue entry.
fn state_frame(state: State) -> Effect {
  let #(joined, ready, queued_dungeon) = case state {
    Nowhere -> #(match_type.NoMatchType, match_type.NoMatchType, 0)
    RoleChecking(..) -> #(match_type.NoMatchType, match_type.Dungeon, 0)
    Queued -> #(match_type.NoMatchType, match_type.NoMatchType, 1)
    Checking -> #(match_type.NoMatchType, match_type.Dungeon, 1)
    Matched(..) -> #(match_type.Dungeon, match_type.NoMatchType, 0)
  }
  sent(
    finder_state.message_id,
    FinderState(
      status: status(state),
      joined_match_type: joined,
      ready_match_type: ready,
      queued_battleground: 0,
      queued_dungeon:,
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
      queued_scaled_prime_level_expedition: 0,
    ),
    finder_state.encode,
  )
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(Frame(message_id:, body: bit_stream.must(message, encode)))
}
