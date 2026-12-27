//// A character's side of the group finder: what its client may ask, what each answer of the
//// groups service's finder (`finder_rule`) writes, and the match the player is in.
////
//// ```
//// the client's button ─▶ asked ─▶ refused here, or an ask ─▶ finder_rule
//// finder_rule's notice ─▶ delivered ─▶ frames, and the move into the match's copy
//// a map entered ─▶ arrived ─▶ inside or outside, and a move still owed
//// the link's claim is back ─▶ resumed ─▶ a move still owed
//// ```
////
//// - **Who checks what.** Here: what the client's tables say of the maps, the level, the
////   flags and the roles. The service: whether the player is in a party or has a place.
//// - **One map.** The finder queues for the dungeons with a finder map
////   (genesis_prime/data/world/dungeon).
//// - **Statuses** (`opcode.0x5e3.status`): the client ends the match it holds at 0 and at 10
////   and above, so a player in a match is sent 6. The names of 2 to 5 are this project's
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
import genesis_prime/data/message/finder_match_entered.{FinderMatchEntered}
import genesis_prime/data/message/finder_match_exited.{FinderMatchExited}
import genesis_prime/data/message/finder_match_joined.{FinderMatchJoined}
import genesis_prime/data/message/finder_match_left.{FinderMatchLeft}
import genesis_prime/data/message/finder_match_ready.{FinderMatchReady}
import genesis_prime/data/message/finder_member_accepted.{FinderMemberAccepted}
import genesis_prime/data/message/finder_queue.{type FinderQueue}
import genesis_prime/data/message/finder_queue_joined.{FinderQueueJoined}
import genesis_prime/data/message/finder_ready_check_off.{FinderReadyCheckOff}
import genesis_prime/data/message/finder_result.{FinderResult}
import genesis_prime/data/message/finder_state.{FinderState}
import genesis_prime/data/message/match_queue_result.{type MatchQueueResult}
import genesis_prime/data/message/match_type
import genesis_prime/data/table/id.{MatchingGameMapId, MatchingGameTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/data/world/dungeon
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogInfo, LogWarning}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The queue flag of a veteran queue (`0x140b51560`), the only one a dungeon's queue can carry.
const veteran = 0x100

/// The game type a queue names when it has none (`opcode.0x5ef`).
const no_matching_game_type = MatchingGameTypeId(0)

/// What the client holds of the finder.
pub type State {
  Nowhere
  Queued
  Checking
  Matched(match: Match)
}

/// The match the player is in: its MatchingGameMap row and dungeon copy, whether the player
/// arrived in it, whether it is leaving it by the match panel and, while a move into it is
/// owed, whether the copy is to be reset first. A move is owed from its start until it is made
/// or refused, so a map change or a leave of the match in between cannot lose or repeat it.
pub type Match {
  Match(
    matching_game_map_id: Int,
    copy: MapId,
    inside: Bool,
    leaving: Bool,
    owed: Option(Bool),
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
  /// The player is moved into the match's copy `copy`, after the copy is asked to reset when
  /// `reset`.
  Enters(copy: MapId, reset: Bool)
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
) -> #(State, Option(finder_rule.Ask), List(Effect)) {
  case asked {
    finder_asked.FinderQueue(message:) -> queue(state, player, up, message)
    // A group's queue is not built.
    finder_asked.FinderQueueAsGroup(..) ->
      unasked(refused(state, result_by_place(state)))
    finder_asked.FinderLeaveAllQueues(..) -> asks(state, finder_rule.LeaveQueue)
    finder_asked.FinderLeaveQueue(message:) ->
      case message.match_type == match_type.Dungeon {
        True -> asks(state, finder_rule.LeaveQueue)
        False -> #(state, None, [
          Log(LogWarning, "a leave of a queue of a match type never queued for"),
        ])
      }
    finder_asked.FinderReadyAnswer(message:) ->
      asks(state, finder_rule.Answer(accept: message.accepted == 1))
    finder_asked.FinderLeaveMatch(..) -> leave_match(state, player)
    finder_asked.FinderTeleport(..) -> unasked(teleport(state, player))
  }
}

/// What the groups service's finder told the player. `group_id` is the party it is in (0 for
/// none) and `stands` the map it is in, `None` between two.
pub fn delivered(
  state state: State,
  notice notice: finder_rule.Notice,
  group_id group_id: Int,
  character_id character_id: Int,
  stands stands: Option(MapId),
) -> #(State, List(Effect)) {
  case notice {
    finder_rule.Queued(matching_game_map_id:, roles:) -> #(Queued, [
      queue_joined(matching_game_map_id, roles),
      state_frame(Queued),
    ])
    finder_rule.Refused -> refused(state, result_by_place(state))
    finder_rule.LeftQueue -> #(Nowhere, [
      result_frame(match_queue_result.Left, Nowhere),
      state_frame(Nowhere),
    ])
    finder_rule.MatchFound(players:) -> #(Checking, [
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
    ])
    finder_rule.MemberAccepted -> #(state, [
      sent(
        finder_member_accepted.message_id,
        FinderMemberAccepted(ally: 1),
        finder_member_accepted.encode,
      ),
    ])
    finder_rule.DroppedFromCheck(why:) -> {
      let why = case why {
        finder_rule.Declined -> match_queue_result.Declined
        finder_rule.Withdrew -> match_queue_result.Left
      }
      #(Nowhere, [
        result_frame(match_queue_result.NotWaitingToAccept, Nowhere),
        result_frame(why, Nowhere),
        state_frame(Nowhere),
      ])
    }
    finder_rule.CheckCancelled -> #(Queued, [
      sent(
        finder_ready_check_off.message_id,
        FinderReadyCheckOff,
        finder_ready_check_off.encode,
      ),
      state_frame(Queued),
    ])
    finder_rule.MatchStarted(matching_game_map_id:) ->
      match_shown(
        matching_game_map_id:,
        group_id:,
        character_id:,
        stands:,
        start: True,
      )
    finder_rule.MatchShown(matching_game_map_id:) ->
      match_shown(
        matching_game_map_id:,
        group_id:,
        character_id:,
        stands:,
        start: False,
      )
    finder_rule.MatchLeft -> #(Nowhere, [match_left(), state_frame(Nowhere)])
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
        True -> [
          sent(
            finder_match_exited.message_id,
            FinderMatchExited,
            finder_match_exited.encode,
          ),
        ]
        False -> []
      }
      let state = Matched(Match(..match, inside: False, leaving: False))
      #(state, list.append(exited, resumed(state)))
    }
    Nowhere | Queued | Checking -> #(state, [])
  }
}

/// The player can be moved again: the move into the match's copy that is still owed.
pub fn resumed(state state: State) -> List(Effect) {
  case state {
    Matched(Match(copy:, owed: Some(reset), ..)) -> [Enters(copy:, reset:)]
    Matched(Match(owed: None, ..)) | Nowhere | Queued | Checking -> []
  }
}

/// The groups service is lost, and the queue, the ready check and the party with it: what the
/// client holds of them is cleared. The player stays where it stands.
pub fn lost(state state: State) -> #(State, List(Effect)) {
  let removed = result_frame(match_queue_result.RemovedByServer, Nowhere)
  let idle = state_frame(Nowhere)
  let effects = case state {
    Nowhere -> []
    Queued -> [removed, idle]
    Checking -> [
      result_frame(match_queue_result.NotWaitingToAccept, Nowhere),
      removed,
      idle,
    ]
    Matched(..) -> [match_left(), idle]
  }
  #(Nowhere, effects)
}

/// The player is owed the move into the match's copy `copy`, after a reset of it when `owed`
/// holds `True`, or is owed none.
pub fn owes(
  state state: State,
  copy copy: MapId,
  owed owed: Option(Bool),
) -> State {
  case state {
    Matched(match) if match.copy == copy -> Matched(Match(..match, owed:))
    Matched(..) | Nowhere | Queued | Checking -> state
  }
}

/// The move owed into `copy`: whether the copy is to be reset first, `None` for no move.
pub fn owed(state state: State, copy copy: MapId) -> Option(Bool) {
  case state {
    Matched(match) if match.copy == copy -> match.owed
    Matched(..) | Nowhere | Queued | Checking -> None
  }
}

/// Whether the player is leaving, by the match panel, the match whose copy is `map`.
pub fn leaves_by_panel(state state: State, map map: MapId) -> Bool {
  case state {
    Matched(match) -> match.leaving && match.copy == map
    Nowhere | Queued | Checking -> False
  }
}

/// The server's gaps in the group finder, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    "The group finder queues only a player in no party: a group's queue (0x05F3) is refused with result 14, and no role check is run.",
    "The group finder queues for the Ruins of Kel Voreth alone: Stormtalon's Lair, the Sanctuary of the Swordmaiden and Skullcano are built and cannot be queued for, as a queue of several maps and the choice of one are not built; no other match type is built.",
    "The group finder's random queue (0x05F8, 0x05F9) is not answered.",
    "A match is left by one player at a time: no vote to disband or to kick and no replacement is built, so a matched party's leader can kick without a vote.",
    "A match never finishes: 0x05BE is not sent.",
    "A refusal of a ready check has no penalty: a player who queues and refuses again and again restarts the 45 s wait of all the others each time.",
    "The answer to a ready check (0x05C8) names no check: an accept that crosses a cancelled check counts for the next one.",
    "The average wait of 0x05DF is the 45 s after which a team that is not full starts, not a measured wait, and leaving a match applies no deserter effect (Spell4.pve_deserter).",
  ]
  |> list.map(gap.Entry(area: "Group finder", missing: _))
}

// ---- what the client asks ----

/// A button that asks the groups service and does nothing else.
fn asks(
  state: State,
  ask: finder_rule.Ask,
) -> #(State, Option(finder_rule.Ask), List(Effect)) {
  #(state, Some(ask), [])
}

/// A button that asks the groups service nothing.
fn unasked(
  decided: #(State, List(Effect)),
) -> #(State, Option(finder_rule.Ask), List(Effect)) {
  #(decided.0, None, decided.1)
}

fn queue(
  state: State,
  player: Player,
  up: Bool,
  message: FinderQueue,
) -> #(State, Option(finder_rule.Ask), List(Effect)) {
  case never_sent(player, message) {
    Some(why) -> #(state, None, [
      Log(LogWarning, "a queue the client never sends was refused: " <> why),
    ])
    None ->
      case allowed(state, player, message) {
        Error(result) -> unasked(refused(state, result))
        Ok(map) ->
          case up {
            True ->
              asks(
                state,
                finder_rule.Queue(
                  matching_game_map_id: map,
                  roles: message.roles,
                ),
              )
            False -> unasked(refused(state, match_queue_result.UnableToQueue))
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

/// What this queue holds that no client's queue does, which ends at the log.
fn never_sent(player: Player, message: FinderQueue) -> Option(String) {
  let rows = list.length(matching_game_map.all(player.tables))
  let held =
    int.bitwise_and(
      message.roles,
      int.bitwise_not(class_roles(player.class_id)),
    )
  // The match types whose queue names a MatchingGameType (`opcode.0x5ef`).
  let typed = case message.match_type {
    match_type.Arena | match_type.Warplot | match_type.OpenArena -> True
    match_type.Dungeon | match_type.NoMatchType | match_type.Other(_) -> False
  }
  let game_type = MatchingGameTypeId(message.matching_game_type_id)
  // 16 is no match type, and the field's 5 bits hold up to 31.
  use <- bool.guard(
    match_type.to_value(message.match_type)
      >= match_type.to_value(match_type.NoMatchType),
    Some("its match type"),
  )
  use <- bool.guard(held != 0, Some("a role the class cannot play"))
  use <- bool.guard(
    message.queue_flags != 0 && message.queue_flags != veteran,
    Some("a queue flag no dungeon may have"),
  )
  use <- bool.guard(
    list.length(message.matching_game_map_ids) > rows,
    Some("more maps than there are"),
  )
  use <- bool.guard(
    !typed && game_type != no_matching_game_type,
    Some("a game type on a queue that has none"),
  )
  None
}

/// The map queued for, or the result the queue is refused with: the client's own checks
/// (`0x1405c4690`, `0x1405c48e0`), then what the server has not built.
fn allowed(
  state: State,
  player: Player,
  message: FinderQueue,
) -> Result(Int, MatchQueueResult) {
  use <- bool.guard(message.roles == 0, Error(match_queue_result.Role))
  use _ <- result.try(
    list.try_map(message.matching_game_map_ids, map_allowed(player, message, _)),
  )
  use <- bool.guard(state != Nowhere, Error(result_by_place(state)))
  let built =
    list.all(message.matching_game_map_ids, fn(map) {
      result.is_ok(dungeon.by_finder_map(map))
    })
  use <- bool.guard(
    !built
      || message.queue_flags != 0
      || message.prime_level != 0
      || message.match_type != match_type.Dungeon,
    Error(match_queue_result.InvalidGame),
  )
  list.first(message.matching_game_map_ids)
  |> result.replace_error(match_queue_result.InvalidGame)
}

/// The client's check of one MatchingGameMap before a queue.
fn map_allowed(
  player: Player,
  message: FinderQueue,
  map_id: Int,
) -> Result(Nil, MatchQueueResult) {
  let rows = {
    use map <- result.try(matching_game_map.get(
      tables: player.tables,
      id: MatchingGameMapId(map_id),
    ))
    matching_game_type.get(
      tables: player.tables,
      id: MatchingGameTypeId(map.matching_game_type_id),
    )
  }
  use kind <- result.try(result.replace_error(
    rows,
    match_queue_result.InvalidGame,
  ))
  use <- bool.guard(
    player.level < kind.min_level || player.level > kind.max_level,
    Error(match_queue_result.Level),
  )
  use <- bool.guard(
    match_type.from_value(kind.match_type_enum) != message.match_type,
    Error(match_queue_result.TypeMismatch),
  )
  Ok(Nil)
}

/// The result of a press the player's place refuses: that it is in a match when it has one,
/// ready or joined, else that it cannot queue.
fn result_by_place(state: State) -> MatchQueueResult {
  case state {
    Checking | Matched(..) -> match_queue_result.InGame
    Nowhere | Queued -> match_queue_result.UnableToQueue
  }
}

fn refused(state: State, result: MatchQueueResult) -> #(State, List(Effect)) {
  #(state, [result_frame(result, state)])
}

/// The match panel's Leave Group. A player inside the match's copy is moved out of it at once;
/// one still on its way in is not inside, and the party's end is judged at its arrival.
fn leave_match(
  state: State,
  player: Player,
) -> #(State, Option(finder_rule.Ask), List(Effect)) {
  case state {
    Matched(match) -> {
      let inside = match.inside && player.stands == Some(match.copy)
      let out = case inside {
        True -> [MovesOut]
        False -> []
      }
      #(
        Matched(Match(..match, leaving: inside, owed: None)),
        Some(finder_rule.LeaveMatch),
        out,
      )
    }
    Nowhere | Queued | Checking -> #(state, None, [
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
          Enters(copy: match.copy, reset: match.owed == Some(True)),
        ])
      }
    Nowhere | Queued | Checking -> refused(state, match_queue_result.NotQueued)
  }
}

// ---- what the client is sent ----

/// The status of 0x05E1 and 0x05E3.
fn status(state: State) -> Int {
  case state {
    Nowhere -> 0
    Queued -> 1
    Checking -> 5
    Matched(..) -> 6
  }
}

/// The match the player is in, as it starts (`start`) or as a player who enters the world is
/// shown it. A start moves the player into the copy; a player alone gets a fresh one.
fn match_shown(
  matching_game_map_id map: Int,
  group_id group_id: Int,
  character_id character_id: Int,
  stands stands: Option(MapId),
  start start: Bool,
) -> #(State, List(Effect)) {
  case dungeon.by_finder_map(map) {
    Error(Nil) -> #(Nowhere, [
      Log(LogWarning, "a match of a map with no dungeon was dropped"),
    ])
    Ok(built) -> {
      let instance = residence_map.instance_of(number: character_id, group_id:)
      let copy = MapId(world_id: built.world_id, instance:)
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
        False, True -> [Enters(copy:, reset: group_id == 0)]
        False, False -> []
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

fn queue_joined(map: Int, roles: Int) -> Effect {
  sent(
    finder_queue_joined.message_id,
    FinderQueueJoined(
      match_type: match_type.Dungeon,
      matching_game_map_ids: [map],
      matching_game_type_id: 0,
      queue_flags: 0,
      queued_match_type: match_type.Dungeon,
      as_group: 0,
      time_in_queue_ms: 0,
      average_wait_ms: finder_rule.short_wait_ms,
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
