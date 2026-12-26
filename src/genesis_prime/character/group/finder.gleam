//// A character's side of the group finder: what its client may ask, what each answer of the
//// groups service's finder (`finder_rule`) writes, and the match the player is in.
////
//// ```
//// the client's button ─▶ asked ─▶ refused here, or ToService ─▶ finder_rule
//// finder_rule's notice ─▶ delivered ─▶ frames, and the move into the match's copy
//// a map entered ─▶ arrived ─▶ inside or outside, and a move still owed
//// ```
////
//// - **Who checks what.** Here: what the client's tables say of the maps, the level, the
////   flags and the roles. The service: whether the player is in a party or has a place.
//// - **One map.** The finder queues for the dungeons with a finder map
////   (genesis_prime/data/world/dungeon).
//// - **Statuses** (`opcode.0x5e3.status`): the client ends the match it holds at 0 and at 10
////   and above, so a player in a match is sent 6. The names of 2 to 5 are this project's
////   guess, from bezgelor.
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

/// The client's `MatchMakingLib.MatchType` of a dungeon.
const dungeon_type = 1

/// The value of a match type field for no match type.
const no_type = 16

/// The queue flag of a veteran queue (`0x140b51560`), the only one a dungeon's queue can carry.
const veteran = 0x100

/// The message types whose queue names a MatchingGameType (`opcode.0x5ef`).
const typed_queues = [3, 4, 6]

// The results of `MatchMakingLib.MatchQueueResult`.
const in_game = 1

const bad_level = 2

const type_mismatch = 4

const no_role = 6

const invalid_game = 9

const left = 11

const declined = 12

const unable_to_queue = 14

const removed_by_server = 15

const not_queued = 21

const not_waiting_to_accept = 23

/// What the client holds of the finder.
pub type State {
  Nowhere
  Queued
  Checking
  Matched(match: Match)
}

/// The match the player is in: its MatchingGameMap row and dungeon copy, whether the player
/// stands in it, whether it is leaving it by the match panel and, when a move into it is owed,
/// whether the copy is to be reset first.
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
  ToService(ask: finder_rule.Ask)
  /// The player is moved into the match's copy `copy`, after the copy is asked to reset when
  /// `reset`.
  Enters(copy: MapId, reset: Bool)
  MovesOut
}

pub fn new() -> State {
  Nowhere
}

/// A button of the finder. `up` is whether the groups service can be told.
pub fn asked(
  state state: State,
  player player: Player,
  up up: Bool,
  asked asked: FinderAsked,
) -> #(State, List(Effect)) {
  case asked {
    finder_asked.FinderQueue(message:) -> queue(state, player, up, message)
    // A group's queue is not built.
    finder_asked.FinderQueueAsGroup(..) ->
      refused(state, result_of_having_a_place(state, unable_to_queue))
    finder_asked.FinderLeaveAllQueues(..) -> #(
      state,
      tell(up, finder_rule.LeaveQueue),
    )
    finder_asked.FinderLeaveQueue(message:) ->
      case message.match_type == dungeon_type {
        True -> #(state, tell(up, finder_rule.LeaveQueue))
        False -> #(state, [
          Log(LogWarning, "a leave of a queue of a match type never queued for"),
        ])
      }
    finder_asked.FinderReadyAnswer(message:) -> #(
      state,
      tell(up, finder_rule.Answer(accept: message.accepted == 1)),
    )
    finder_asked.FinderLeaveMatch(..) -> leave_match(state, player, up)
    finder_asked.FinderTeleport(..) -> teleport(state, player)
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
      state_frame(status(Queued), no_type, no_type, True),
    ])
    finder_rule.Refused ->
      refused(state, result_of_having_a_place(state, unable_to_queue))
    finder_rule.LeftQueue -> #(Nowhere, [
      result_frame(left, status(Nowhere)),
      idle(),
    ])
    finder_rule.MatchFound(players:) -> #(Checking, [
      sent(
        finder_match_ready.message_id,
        FinderMatchReady(
          match_type: dungeon_type,
          allies_waiting: players,
          enemies_waiting: 0,
        ),
        finder_match_ready.encode,
      ),
      state_frame(status(Checking), no_type, dungeon_type, True),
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
        finder_rule.Declined -> declined
        finder_rule.Withdrew -> left
      }
      #(Nowhere, [
        result_frame(not_waiting_to_accept, status(Nowhere)),
        result_frame(why, status(Nowhere)),
        idle(),
      ])
    }
    finder_rule.CheckCancelled -> #(Queued, [
      sent(
        finder_ready_check_off.message_id,
        FinderReadyCheckOff,
        finder_ready_check_off.encode,
      ),
      state_frame(status(Queued), no_type, no_type, True),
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
    finder_rule.MatchLeft -> #(Nowhere, [match_left(), idle()])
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
      let owed = case match.owed {
        Some(reset) -> [Enters(copy: match.copy, reset:)]
        None -> []
      }
      #(
        Matched(Match(..match, inside: False, leaving: False, owed: None)),
        list.append(exited, owed),
      )
    }
    Nowhere | Queued | Checking -> #(state, [])
  }
}

/// The groups service is lost, and the queue, the ready check and the party with it: what the
/// client holds of them is cleared. The player stays where it stands.
pub fn lost(state state: State) -> #(State, List(Effect)) {
  let removed = result_frame(removed_by_server, status(Nowhere))
  let effects = case state {
    Nowhere -> []
    Queued -> [removed, idle()]
    Checking -> [
      result_frame(not_waiting_to_accept, status(Nowhere)),
      removed,
      idle(),
    ]
    Matched(..) -> [match_left(), idle()]
  }
  #(Nowhere, effects)
}

/// A move into the match's copy `copy` could not be made now: it is made at the next arrival.
pub fn owes(state state: State, copy copy: MapId, reset reset: Bool) -> State {
  case state {
    Matched(match) if match.copy == copy ->
      Matched(Match(..match, owed: Some(reset)))
    Matched(..) | Nowhere | Queued | Checking -> state
  }
}

/// Whether `copy` is still the copy of the player's match.
pub fn matched_in(state state: State, copy copy: MapId) -> Bool {
  case state {
    Matched(match) -> match.copy == copy
    Nowhere | Queued | Checking -> False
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
    "The group finder queues for the Ruins of Kel Voreth alone: Stormtalon's Lair and the Sanctuary of the Swordmaiden are built and cannot be queued for, as a queue of several maps and the choice of one are not built; no other match type is built.",
    "The group finder's random queue (0x05F8, 0x05F9) is not answered.",
    "A match is left by one player at a time: no vote to disband or to kick and no replacement is built, so a matched party's leader can kick without a vote.",
    "A match never finishes: 0x05BE is not sent.",
    "The answer to a ready check (0x05C8) names no check: an accept that crosses a cancelled check counts for the next one.",
    "The average wait of 0x05DF is the 45 s after which a team that is not full starts, not a measured wait, and leaving a match applies no deserter effect (Spell4.pve_deserter).",
  ]
  |> list.map(gap.Entry(area: "Group finder", missing: _))
}

// ---- what the client asks ----

fn queue(
  state: State,
  player: Player,
  up: Bool,
  message: FinderQueue,
) -> #(State, List(Effect)) {
  case never_sent(player, message) {
    Some(why) -> #(state, [
      Log(LogWarning, "a queue the client never sends was refused: " <> why),
    ])
    None ->
      case allowed(state, player, message) {
        Error(result) -> refused(state, result)
        Ok(map) ->
          case up {
            True -> #(state, [
              ToService(finder_rule.Queue(
                matching_game_map_id: map,
                roles: message.roles,
              )),
            ])
            False -> refused(state, unable_to_queue)
          }
      }
  }
}

/// The roles a class may queue with (`opcode.0x5b2`).
fn class_roles(class_id: Int) -> Int {
  case class_id {
    1 | 2 | 5 -> 5
    3 | 4 | 7 -> 6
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
  let typed = list.contains(typed_queues, message.match_type)
  use <- bool.guard(message.match_type >= no_type, Some("its match type"))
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
    !typed && message.matching_game_type_id != 0,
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
) -> Result(Int, Int) {
  use <- bool.guard(message.roles == 0, Error(no_role))
  use _ <- result.try(
    list.try_map(message.matching_game_map_ids, map_allowed(player, message, _)),
  )
  use <- bool.guard(
    state != Nowhere,
    Error(result_of_having_a_place(state, unable_to_queue)),
  )
  let built =
    list.all(message.matching_game_map_ids, fn(map) {
      result.is_ok(dungeon.by_finder_map(map))
    })
  use <- bool.guard(
    !built
      || message.queue_flags != 0
      || message.prime_level != 0
      || message.match_type != dungeon_type,
    Error(invalid_game),
  )
  list.first(message.matching_game_map_ids)
  |> result.replace_error(invalid_game)
}

/// The client's check of one MatchingGameMap before a queue.
fn map_allowed(
  player: Player,
  message: FinderQueue,
  map_id: Int,
) -> Result(Nil, Int) {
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
  use kind <- result.try(result.replace_error(rows, invalid_game))
  use <- bool.guard(
    player.level < kind.min_level || player.level > kind.max_level,
    Error(bad_level),
  )
  use <- bool.guard(
    kind.match_type_enum != message.match_type,
    Error(type_mismatch),
  )
  Ok(Nil)
}

/// The result `otherwise`, or that the player is in a match when it has one, ready or joined.
fn result_of_having_a_place(state: State, otherwise: Int) -> Int {
  case state {
    Checking | Matched(..) -> in_game
    Nowhere | Queued -> otherwise
  }
}

fn refused(state: State, result: Int) -> #(State, List(Effect)) {
  #(state, [result_frame(result, status(state))])
}

fn tell(up: Bool, ask: finder_rule.Ask) -> List(Effect) {
  case up {
    True -> [ToService(ask)]
    False -> []
  }
}

/// The match panel's Leave Group. A player inside the match's copy is moved out of it at once.
fn leave_match(
  state: State,
  player: Player,
  up: Bool,
) -> #(State, List(Effect)) {
  case state {
    Matched(match) -> {
      let inside = player.stands == Some(match.copy)
      let out = case inside {
        True -> [MovesOut]
        False -> []
      }
      #(
        Matched(Match(..match, leaving: inside, owed: None)),
        list.append(tell(up, finder_rule.LeaveMatch), out),
      )
    }
    Nowhere | Queued | Checking -> #(state, [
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
        False, False -> #(state, [Enters(copy: match.copy, reset: False)])
      }
    Nowhere | Queued | Checking -> refused(state, not_queued)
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
        state_frame(status(state), dungeon_type, no_type, False),
        ..moves
      ])
    }
  }
}

fn queue_joined(map: Int, roles: Int) -> Effect {
  sent(
    finder_queue_joined.message_id,
    FinderQueueJoined(
      match_type: dungeon_type,
      matching_game_map_ids: [map],
      matching_game_type_id: 0,
      queue_flags: 0,
      queued_match_type: dungeon_type,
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
    FinderMatchLeft(match_type: dungeon_type),
    finder_match_left.encode,
  )
}

fn result_frame(result: Int, status: Int) -> Effect {
  sent(
    finder_result.message_id,
    FinderResult(result:, status:),
    finder_result.encode,
  )
}

/// 0x05E3 with the Dungeon queue entry held or dropped.
fn state_frame(status: Int, joined: Int, ready: Int, queued: Bool) -> Effect {
  sent(
    finder_state.message_id,
    FinderState(
      status:,
      joined_match_type: joined,
      ready_match_type: ready,
      queued_battleground: 0,
      queued_dungeon: case queued {
        True -> 1
        False -> 0
      },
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

fn idle() -> Effect {
  state_frame(status(Nowhere), no_type, no_type, False)
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(Frame(message_id:, body: bit_stream.must(message, encode)))
}
