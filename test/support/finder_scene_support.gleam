//// The group finder's two pure halves joined for a test: each player's group feature
//// (`character/group/group`) and the groups service's rule, with the service's timers driven by
//// the test. A player's presses and the deliveries go the way the connection and the service
//// carry them; no process runs. The players are numbered from 1, at level 30 unless a test
//// gives one another: 1 a Warrior, 2 a
//// Medic, 3 a Stalker, 4 an Esper, 5 an Engineer, 6 and 7 Warriors (`opcode.0x5b2`: classes 1,
//// 2 and 5 tank or damage, 3, 4 and 7 heal or damage).
////
//// The frames a test expects are built here with the generated codec, whose bytes
//// `data/message/finder_message_vector_test` checks by hand. Their numbers are the client's:
//// `MatchMakingLib.MatchType` (Dungeon 1), `MatchMakingLib.Roles`, `MatchMakingLib.MatchQueueResult`
//// and `opcode.0x5e3.status`; the MatchingGameMap rows are those of
//// `MatchingGameMap.dungeons`: 11 is the Ruins of Kel Voreth.

import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/residence/residence_map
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
import genesis_prime/data/message/finder_queue.{type FinderQueue, FinderQueue}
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
import genesis_prime/data/message/group_left.{GroupLeft}
import genesis_prime/data/message/group_remove.{GroupRemove}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/data/message/match_queue_result
import genesis_prime/data/message/match_type.{type MatchType}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{type Addressed}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type WatchId, CancelServiceTimer, ConnectionId, OwnEffect,
  StartServiceTimer, TimerId,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import support/connection_rule_support as support
import support/fixture_tables
import support/group_feature_support
import support/groups_rule_support as groups
import support/message_support

/// The Ruins of Kel Voreth's MatchingGameMap row and World.
pub const kel_voreth_map = 11

pub const kel_voreth_world = 1336

/// The open world every player starts in.
pub const open_world = MapId(world_id: 870, instance: 0)

/// One player: its group feature, its connection's number while it has one, the watch the
/// service opened on that connection, the map it stands in, what its client was sent and what
/// its character was asked to do, both newest first.
pub type Seat {
  Seat(
    group: group.State,
    connection: Option(Int),
    watch: Option(WatchId),
    stands: MapId,
    level: Int,
    dead: Bool,
    frames: List(Frame),
    notices: List(finder_rule.Notice(groups_rule.Identity)),
    moves: List(group.Effect),
  )
}

/// The service, the seats, the service's timers that run as `#(due, number)`, the timers it
/// cancelled or took, what the connections said to the service while it was still sending, the
/// time and the next connection number.
pub type Scene {
  Scene(
    service: groups_rule.State,
    seats: Dict(Int, Seat),
    timers: List(#(Int, Int)),
    over: List(Int),
    said: List(groups_rule.Message),
    sending: Bool,
    now_ms: Int,
    next_connection: Int,
  )
}

/// The players 1 to `count` in the open world, with nothing sent yet.
pub fn new(count: Int) -> Scene {
  groups.numbers(count)
  |> list.fold(
    Scene(
      service: groups.empty(),
      seats: dict.new(),
      timers: [],
      over: [],
      said: [],
      sending: False,
      now_ms: 0,
      next_connection: 1,
    ),
    log_in,
  )
  |> cleared
}

pub fn class_of(number: Int) -> Int {
  case number {
    1 -> 1
    2 -> 4
    3 -> 5
    4 -> 3
    5 -> 2
    _ -> 1
  }
}

pub fn seat(scene: Scene, number: Int) -> Seat {
  let assert Ok(seat) = dict.get(scene.seats, number) as "the player has a seat"
  seat
}

fn put(scene: Scene, number: Int, seat: Seat) -> Scene {
  Scene(..scene, seats: dict.insert(scene.seats, number, seat))
}

/// What every player was sent and asked so far is forgotten.
pub fn cleared(scene: Scene) -> Scene {
  Scene(
    ..scene,
    seats: dict.map_values(scene.seats, fn(_, seat) {
      Seat(..seat, frames: [], notices: [], moves: [])
    }),
  )
}

/// The service's notices the player was sent are forgotten.
pub fn forget_notices(scene: Scene, number: Int) -> Scene {
  put(scene, number, Seat(..seat(scene, number), notices: []))
}

/// The player enters the world on a connection of its own, with a new client.
pub fn log_in(scene: Scene, number: Int) -> Scene {
  let connection = scene.next_connection
  let #(stands, level) = case dict.get(scene.seats, number) {
    Ok(seat) -> #(seat.stands, seat.level)
    Error(Nil) -> #(open_world, 30)
  }
  let #(state, effects) =
    group.entered(
      group: group.new(),
      connection: ConnectionId(connection),
      card: groups.card(number),
      map: stands,
      stand: residence_map.stand(tables: fixture_tables.shared(), map: stands),
    )
  Scene(..scene, next_connection: connection + 1)
  |> put(
    number,
    Seat(
      group: state,
      connection: Some(connection),
      watch: option.None,
      stands:,
      level:,
      dead: False,
      frames: [],
      notices: [],
      moves: [],
    ),
  )
  |> carried(number, effects)
}

/// The player's connection ends without a camp.
pub fn disconnect(scene: Scene, number: Int) -> Scene {
  let seat = seat(scene, number)
  case seat.connection, seat.watch {
    Some(_), Some(watch) -> {
      let scene = put(scene, number, Seat(..seat, connection: option.None))
      served(
        scene,
        groups.ended(state: scene.service, watch:, end: step.Crashed),
      )
    }
    _, _ -> scene
  }
}

/// The player camps to character select.
pub fn camp(scene: Scene, number: Int) -> Scene {
  let now = seat(scene, number)
  let assert Some(connection) = now.connection as "the player is in the world"
  let #(state, effects) =
    group.left(group: now.group, connection: ConnectionId(connection))
  let scene =
    carried(put(scene, number, Seat(..now, group: state)), number, effects)
  let after = seat(scene, number)
  put(scene, number, Seat(..after, connection: option.None))
}

/// The player arrives in `map`.
pub fn arrive(scene: Scene, number: Int, map: MapId) -> Scene {
  let seat = seat(scene, number)
  let assert Some(connection) = seat.connection as "the player is in the world"
  let #(state, effects) =
    group.entered(
      group: seat.group,
      connection: ConnectionId(connection),
      card: groups.card(number),
      map:,
      stand: residence_map.stand(tables: fixture_tables.shared(), map:),
    )
  scene
  |> put(number, Seat(..seat, group: state, stands: map))
  |> carried(number, effects)
}

/// The player presses a button of the finder.
pub fn press(scene: Scene, number: Int, asked: FinderAsked) -> Scene {
  let seat = seat(scene, number)
  case seat.connection {
    option.None -> scene
    Some(connection) -> {
      let #(state, effects) =
        group.finder_asked(
          group: seat.group,
          connection: ConnectionId(connection),
          card: fn(_) { groups.card(number) },
          player: finder.Player(
            tables: fixture_tables.shared(),
            level: seat.level,
            class_id: class_of(number),
            dead: seat.dead,
            stands: Some(seat.stands),
          ),
          asked:,
        )
      carried(put(scene, number, Seat(..seat, group: state)), number, effects)
    }
  }
}

/// The player's unit tells it that the dungeon's event of the map it stands in has ended.
pub fn dungeon_ended(scene: Scene, number: Int) -> Scene {
  use group, connection <- connected(scene, number)
  group.dungeon_ended(group:, connection:, card: fn(_) { groups.card(number) })
}

/// The player's level from now on.
pub fn levelled(scene: Scene, number: Int, level: Int) -> Scene {
  put(scene, number, Seat(..seat(scene, number), level:))
}

/// The queue for the maps with the roles `roles`, as the client sends it.
pub fn maps_queue(maps: List(Int), roles: Int) -> FinderAsked {
  finder_asked.FinderQueue(
    message: FinderQueue(..kel_voreth_queue(roles), matching_game_map_ids: maps),
  )
}

/// Join as Group for the maps, with the roles `roles` of the leader.
pub fn party_queue(maps: List(Int), roles: Int) -> FinderAsked {
  finder_asked.FinderQueueAsGroup(message: FinderQueueAsGroup(
    match_type: match_type.Dungeon,
    matching_game_map_ids: maps,
    matching_game_type_id: 0,
    queue_flags: 0,
    roles:,
    prime_level: 0,
  ))
}

pub fn random_queue(roles: Int) -> FinderAsked {
  finder_asked.FinderQueueRandom(message: FinderQueueRandom(
    match_type: match_type.Dungeon,
    queue_flags: 0,
    roles:,
  ))
}

pub fn random_party_queue(roles: Int) -> FinderAsked {
  finder_asked.FinderQueueRandomAsGroup(message: FinderQueueRandomAsGroup(
    match_type: match_type.Dungeon,
    queue_flags: 0,
    roles:,
  ))
}

pub fn role_answer(accepted: Int, roles: Int) -> FinderAsked {
  finder_asked.FinderRoleAnswer(message: FinderRoleAnswer(
    match_type: match_type.Dungeon,
    roles:,
    accepted:,
  ))
}

/// The player accepts the role check with the roles `roles`.
pub fn takes(scene: Scene, number: Int, roles: Int) -> Scene {
  press(scene, number, role_answer(1, roles))
}

pub fn leave_party_queue() -> FinderAsked {
  finder_asked.FinderLeaveQueueAsGroup(message: FinderLeaveQueueAsGroup(
    match_type: match_type.Dungeon,
  ))
}

/// The Queue button for Kel Voreth, with the class's damage role.
pub fn queue(scene: Scene, number: Int) -> Scene {
  queue_as(scene, number, 4)
}

/// The Queue button for Kel Voreth with the roles `roles`.
pub fn queue_as(scene: Scene, number: Int, roles: Int) -> Scene {
  press(scene, number, queue_asked(roles))
}

/// The queue for Kel Voreth with the roles `roles`, as the client sends it.
pub fn kel_voreth_queue(roles: Int) -> FinderQueue {
  FinderQueue(
    match_type: match_type.Dungeon,
    matching_game_map_ids: [kel_voreth_map],
    matching_game_type_id: 0,
    queue_flags: 0,
    roles:,
    prime_level: 0,
  )
}

pub fn queue_asked(roles: Int) -> FinderAsked {
  finder_asked.FinderQueue(message: kel_voreth_queue(roles))
}

pub fn queue_as_group_asked() -> FinderAsked {
  party_queue([kel_voreth_map], 4)
}

pub fn leave_queues() -> FinderAsked {
  finder_asked.FinderLeaveAllQueues(message: FinderLeaveAllQueues)
}

/// The leave of the queue of one match type, the button of the queue's small window.
pub fn leave_queue(match_type: MatchType) -> FinderAsked {
  finder_asked.FinderLeaveQueue(message: FinderLeaveQueue(match_type:))
}

pub fn answer(accepted: Int) -> FinderAsked {
  finder_asked.FinderReadyAnswer(message: FinderReadyAnswer(accepted:))
}

pub fn leave_match() -> FinderAsked {
  finder_asked.FinderLeaveMatch(message: FinderLeaveMatch)
}

pub fn teleport() -> FinderAsked {
  finder_asked.FinderTeleport(message: FinderTeleport)
}

pub fn accept(scene: Scene, number: Int) -> Scene {
  press(scene, number, answer(1))
}

pub fn refuse(scene: Scene, number: Int) -> Scene {
  press(scene, number, answer(0))
}

/// Tells the service what the connection of the player would.
pub fn tell(scene: Scene, number: Int, command: groups_rule.Command) -> Scene {
  case seat(scene, number).connection {
    option.None -> scene
    Some(connection) ->
      served(
        scene,
        groups.told_at(
          state: scene.service,
          connection:,
          command:,
          at_ms: scene.now_ms,
        ),
      )
  }
}

/// `inviter` invites `target` and `target` accepts, if the invite is made.
pub fn invite(scene: Scene, inviter: Int, target: Int) -> Scene {
  case seat(scene, inviter).connection, seat(scene, target).connection {
    Some(_), Some(connection) -> {
      let #(service, offered) =
        groups.told_at(
          state: scene.service,
          connection:,
          command: groups_rule.Offer(
            from: groups.card(inviter),
            to: groups.card(target),
          ),
          at_ms: scene.now_ms,
        )
      let shown =
        list.filter_map(support.sends(offered), fn(send) {
          case send.1 {
            groups_rule.Addressed(
              delivery: groups_rule.Invited(invite:, ..),
              ..,
            ) -> Ok(invite)
            _ -> Error(Nil)
          }
        })
      let scene = served(scene, #(service, offered))
      case shown {
        [invite] ->
          tell(
            scene,
            target,
            groups_rule.Answer(invite:, accept: True, card: groups.card(target)),
          )
        _ -> scene
      }
    }
    _, _ -> scene
  }
}

/// The group the service holds the player in, as its client was told: 0 for none.
pub fn group_id(scene: Scene, number: Int) -> Int {
  group.held_id(group: seat(scene, number).group)
}

pub fn held(scene: Scene, number: Int) -> finder_rule.Held {
  groups_rule.finder_place(state: scene.service, identity: groups.id(number))
}

/// Whether the finder holds each of the players in this place.
pub fn all_held(
  scene: Scene,
  numbers: List(Int),
  place: finder_rule.Held,
) -> Bool {
  list.all(numbers, fn(number) { held(scene, number) == place })
}

/// Each of the players accepts its ready check, in this order.
pub fn accept_all(scene: Scene, numbers: List(Int)) -> Scene {
  list.fold(numbers, scene, accept)
}

/// `ms` pass: every timer due by then fires, in the order due.
pub fn after(scene: Scene, ms: Int) -> Scene {
  let until = scene.now_ms + ms
  fire_until(scene, until)
}

fn fire_until(scene: Scene, until: Int) -> Scene {
  let next =
    scene.timers
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.first
  case next {
    Ok(#(due, number)) if due <= until -> {
      let scene =
        Scene(
          ..scene,
          now_ms: due,
          timers: list.filter(scene.timers, fn(timer) { timer.1 != number }),
          over: [number, ..scene.over],
        )
      served(
        scene,
        groups.fired_at(
          state: scene.service,
          timer: TimerId(number),
          at_ms: due,
        ),
      )
      |> fire_until(until)
    }
    _ -> Scene(..scene, now_ms: until)
  }
}

/// The service crashes and a new one starts: every connection's watch ends.
pub fn lose_service(scene: Scene) -> Scene {
  let scene =
    Scene(..scene, service: groups.empty(), timers: [], over: [], said: [])
  dict.keys(scene.seats)
  |> list.sort(int.compare)
  |> list.fold(scene, fn(scene, number) {
    let seat = seat(scene, number)
    case seat.connection, seat.group.service {
      Some(_), group.Up(..) -> {
        let #(state, effects) = group_feature_support.crashed(seat.group)
        put(scene, number, Seat(..seat, group: state, watch: option.None))
        |> carried(number, effects)
      }
      _, _ -> scene
    }
  })
}

/// The retry timer of a connection that lost the service fires.
pub fn retry(scene: Scene, number: Int) -> Scene {
  use group, connection <- connected(scene, number)
  group.retry_due(group:, connection:, card: fn(_) { groups.card(number) })
}

/// A step of the player's group feature over its connection, carried out; nothing for a
/// player who is away.
fn connected(
  scene: Scene,
  number: Int,
  act: fn(group.State, ConnectionId) -> #(group.State, List(group.Effect)),
) -> Scene {
  let seat = seat(scene, number)
  case seat.connection {
    option.None -> scene
    Some(connection) -> {
      let #(state, effects) = act(seat.group, ConnectionId(connection))
      carried(put(scene, number, Seat(..seat, group: state)), number, effects)
    }
  }
}

/// What the player's group feature decided, carried out.
fn carried(scene: Scene, number: Int, effects: List(group.Effect)) -> Scene {
  list.fold(effects, scene, fn(scene, effect) {
    let seat = seat(scene, number)
    case effect {
      group.Send(frame:) ->
        put(scene, number, Seat(..seat, frames: [frame, ..seat.frames]))
      group.Shell(effect: group.TellGroups(message:, ..)) ->
        // While the service is still sending, its mailbox takes the message.
        case scene.sending {
          True -> Scene(..scene, said: list.append(scene.said, [message]))
          False -> heard(scene, message)
        }
      group.Shell(..) | group.Log(..) | group.Chats(..) -> scene
      group.CopiesToUnit(..) -> scene
      group.MovesOut | group.Enters(..) ->
        put(scene, number, Seat(..seat, moves: [effect, ..seat.moves]))
    }
  })
}

fn heard(scene: Scene, message: groups_rule.Message) -> Scene {
  let groups_rule.Message(connection: ConnectionId(connection), command:) =
    message
  served(
    scene,
    groups.told_at(
      state: scene.service,
      connection:,
      command:,
      at_ms: scene.now_ms,
    ),
  )
}

/// The service's step carried out: its timers, its watches and its deliveries, each to the
/// connection it names; then what the connections said to it meanwhile, in turn.
fn served(scene: Scene, done: #(groups_rule.State, groups.Step)) -> Scene {
  let #(service, out) = done
  let outer = scene.sending
  let scene = Scene(..scene, service:, sending: True)
  let assert step.Effects(effects) = out
  let scene = list.fold(effects, scene, carried_out)
  case outer, scene.said {
    True, _ -> scene
    False, said ->
      list.fold(said, Scene(..scene, sending: False, said: []), heard)
  }
}

fn carried_out(
  scene: Scene,
  effect: step.Effect(step.ServiceEffect(Addressed)),
) -> Scene {
  case effect {
    OwnEffect(StartServiceTimer(timer: TimerId(number), after_ms:)) ->
      Scene(
        ..scene,
        timers: list.append(scene.timers, [#(scene.now_ms + after_ms, number)]),
      )
    OwnEffect(CancelServiceTimer(TimerId(number))) ->
      Scene(
        ..scene,
        timers: list.filter(scene.timers, fn(timer) { timer.1 != number }),
        over: [number, ..scene.over],
      )
    OwnEffect(step.Send(to: step.Connection(ConnectionId(to)), message:)) ->
      delivered(scene, to, message)
    step.Watch(watch:, target: step.Connection(ConnectionId(to))) ->
      watching(scene, to, watch)
    _ -> scene
  }
}

fn number_on(scene: Scene, connection: Int) -> Result(Int, Nil) {
  dict.to_list(scene.seats)
  |> list.find_map(fn(entry) {
    case { entry.1 }.connection == Some(connection) {
      True -> Ok(entry.0)
      False -> Error(Nil)
    }
  })
}

fn watching(scene: Scene, connection: Int, watch: WatchId) -> Scene {
  case number_on(scene, connection) {
    Ok(number) ->
      put(scene, number, Seat(..seat(scene, number), watch: Some(watch)))
    Error(Nil) -> scene
  }
}

fn delivered(scene: Scene, connection: Int, addressed: Addressed) -> Scene {
  case number_on(scene, connection) {
    Error(Nil) -> scene
    Ok(number) -> {
      let seat = seat(scene, number)
      let notices = case addressed.delivery {
        groups_rule.Finder(notice:) -> [notice, ..seat.notices]
        _ -> seat.notices
      }
      let #(state, effects) =
        group.delivered(
          group: seat.group,
          connection: ConnectionId(connection),
          card: fn(_) { groups.card(number) },
          addressed:,
          may_play: finder.may_play(fixture_tables.shared(), seat.level, _),
          world_of: finder.world_of(fixture_tables.shared(), _),
        )
      carried(
        put(scene, number, Seat(..seat, group: state, notices:)),
        number,
        effects,
      )
    }
  }
}

// ---- what a player was sent ----

/// The ids of the finder's frames.
pub const finder_ids = [
  0x5df, 0x5e1, 0x5e3, 0x5ca, 0x5cc, 0x5bc, 0x5c0, 0x5c6, 0x5bf, 0x5dc, 0x5f1,
  0x600, 0x5be, 0x5d9, 0x60d, 0x612, 0x614, 0x616, 0x61a, 0x61f, 0x621, 0x623,
]

/// Every frame the player was sent since the last `cleared`, in order.
pub fn frames(scene: Scene, number: Int) -> List(Frame) {
  list.reverse(seat(scene, number).frames)
}

/// The message ids of the frames.
pub fn frame_ids(scene: Scene, number: Int) -> List(Int) {
  list.map(frames(scene, number), fn(frame) { frame.message_id })
}

/// The finder's frames among them.
pub fn finds(scene: Scene, number: Int) -> List(Frame) {
  frames(scene, number)
  |> list.filter(fn(frame) { list.contains(finder_ids, frame.message_id) })
}

/// The notices the service sent the player, in order.
pub fn notices(
  scene: Scene,
  number: Int,
) -> List(finder_rule.Notice(groups_rule.Identity)) {
  list.reverse(seat(scene, number).notices)
}

/// What the player's character was asked to do, in order.
pub fn moves(scene: Scene, number: Int) -> List(group.Effect) {
  list.reverse(seat(scene, number).moves)
}

pub fn result_frame(result result: Int, status status: Int) -> Frame {
  message_support.encoded_frame(
    finder_result.message_id,
    finder_result.encode(FinderResult(
      result: match_queue_result.from_value(result),
      status:,
    )),
  )
}

/// 0x5e3: `queued` sets the Dungeon bit; a type of 16 is none.
pub fn state_frame(
  status status: Int,
  joined joined: Int,
  ready ready: Int,
  queued queued: Bool,
) -> Frame {
  let bit = case queued {
    True -> 1
    False -> 0
  }
  message_support.encoded_frame(
    finder_state.message_id,
    finder_state.encode(FinderState(
      status:,
      joined_match_type: match_type.from_value(joined),
      ready_match_type: match_type.from_value(ready),
      queued_battleground: 0,
      queued_dungeon: bit,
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
    )),
  )
}

/// 0x5df of a queue for the maps: `random` sets queue flag 1, `as_group` is a party's, and
/// the average wait is what is given.
pub fn joined_queue_frame(
  maps maps: List(Int),
  roles roles: Int,
  random random: Int,
  as_group as_group: Int,
  average average_wait_ms: Int,
) -> Frame {
  message_support.encoded_frame(
    finder_queue_joined.message_id,
    finder_queue_joined.encode(FinderQueueJoined(
      match_type: match_type.Dungeon,
      matching_game_map_ids: maps,
      matching_game_type_id: 0,
      queue_flags: random,
      queued_match_type: match_type.Dungeon,
      as_group:,
      time_in_queue_ms: 0,
      average_wait_ms:,
      roles:,
    )),
  )
}

/// What a member of a party is sent as its role check starts.
pub fn role_check_frames(leads leads: Bool) -> List(Frame) {
  let status = case leads {
    True -> 3
    False -> 4
  }
  [
    state_frame(status:, joined: 16, ready: 1, queued: False),
    role_window_frame(),
  ]
}

pub fn role_window_frame() -> Frame {
  message_support.encoded_frame(
    finder_role_check.message_id,
    finder_role_check.encode(FinderRoleCheck(must_choose_role: 1)),
  )
}

pub fn member_roles_frame(member: Int, roles: Int) -> Frame {
  message_support.encoded_frame(
    finder_member_roles.message_id,
    finder_member_roles.encode(FinderMemberRoles(
      realm_id: groups.realm,
      character_id: member,
      roles:,
    )),
  )
}

/// The two frames of a queue taken: the entry and the state.
pub fn queued_frames(roles: Int) -> List(Frame) {
  [
    joined_queue_frame(
      maps: [kel_voreth_map],
      roles:,
      random: 0,
      as_group: 0,
      average: 45_000,
    ),
    waiting_state(),
  ]
}

pub fn waiting_state() -> Frame {
  state_frame(status: 1, joined: 16, ready: 16, queued: True)
}

pub fn idle_state() -> Frame {
  state_frame(status: 0, joined: 16, ready: 16, queued: False)
}

/// A match found of `players`, the player included.
pub fn found_frames(players: Int) -> List(Frame) {
  [
    message_support.encoded_frame(
      finder_match_ready.message_id,
      finder_match_ready.encode(FinderMatchReady(
        match_type: match_type.Dungeon,
        allies_waiting: players,
        enemies_waiting: 0,
      )),
    ),
    state_frame(status: 5, joined: 16, ready: 1, queued: True),
  ]
}

pub fn accepted_frame() -> Frame {
  message_support.encoded_frame(
    finder_member_accepted.message_id,
    finder_member_accepted.encode(FinderMemberAccepted(ally: 1)),
  )
}

/// What the ones left in the check are sent when it is cancelled.
pub fn cancelled_frames() -> List(Frame) {
  [
    message_support.encoded_frame(
      finder_ready_check_off.message_id,
      finder_ready_check_off.encode(FinderReadyCheckOff),
    ),
    waiting_state(),
  ]
}

/// What a player put out of a ready check is sent: result 23 first, then `result`.
pub fn dropped_frames(result: Int) -> List(Frame) {
  [
    result_frame(result: 23, status: 0),
    result_frame(result:, status: 0),
    idle_state(),
  ]
}

/// The two frames of a match joined.
pub fn joined_frames() -> List(Frame) {
  [
    message_support.encoded_frame(
      finder_match_joined.message_id,
      finder_match_joined.encode(FinderMatchJoined(
        matching_game_map_id: kel_voreth_map,
      )),
    ),
    state_frame(status: 6, joined: 1, ready: 16, queued: False),
  ]
}

pub fn entered_frame() -> Frame {
  message_support.encoded_frame(
    finder_match_entered.message_id,
    finder_match_entered.encode(FinderMatchEntered(
      matching_game_map_id: kel_voreth_map,
    )),
  )
}

pub fn exited_frame() -> Frame {
  message_support.encoded_frame(
    finder_match_exited.message_id,
    finder_match_exited.encode(FinderMatchExited),
  )
}

/// What a player out of its match is sent.
pub fn left_frames() -> List(Frame) {
  [
    message_support.encoded_frame(
      finder_match_left.message_id,
      finder_match_left.encode(FinderMatchLeft(match_type: match_type.Dungeon)),
    ),
    idle_state(),
  ]
}

/// The copy of Kel Voreth a player alone enters.
pub fn own_copy(number: Int) -> MapId {
  MapId(world_id: kel_voreth_world, instance: number)
}

// ---- a match and its votes ----

/// `seats` players, of whom the first `players` queued alone, waited for a full team in vain,
/// accepted and arrived in the match's copy, with nothing told yet.
pub fn matched(seats seats: Int, players players: Int) -> Scene {
  let numbers = groups.numbers(players)
  numbers
  |> list.fold(new(seats), queue)
  |> after(45_000)
  |> accept_all(numbers)
  |> inside(numbers)
  |> cleared
}

/// Players 1 and 2 queue as a party the first leads, and 3 and 4 alone: they are one match,
/// whose party is that of 1 and 2 with 3 and 4 added to it, all inside, with nothing told yet.
pub fn matched_with_party() -> Scene {
  new(4)
  |> invite(1, 2)
  |> press(1, queue_as_group_asked())
  |> takes(1, 4)
  |> takes(2, 4)
  |> queue(3)
  |> queue(4)
  |> after(45_000)
  |> accept_all([1, 2, 3, 4])
  |> inside([1, 2, 3, 4])
  |> cleared
}

/// The copy of Kel Voreth the player's match plays in.
pub fn match_copy(scene: Scene, number: Int) -> MapId {
  case group_id(scene, number) {
    0 -> own_copy(number)
    group -> MapId(world_id: kel_voreth_world, instance: -group)
  }
}

/// Each of the players arrives in its match's copy.
pub fn inside(scene: Scene, numbers: List(Int)) -> Scene {
  list.fold(numbers, scene, fn(scene, number) {
    arrive(scene, number, match_copy(scene, number))
  })
}

/// The player is on its way into `map`: the groups are told it stands there, and it has not
/// arrived.
pub fn loading_into(scene: Scene, number: Int, map: MapId) -> Scene {
  let seat = seat(scene, number)
  let #(state, effects) =
    group.syncs(
      group: seat.group,
      copy: map,
      stand: residence_map.stand(tables: fixture_tables.shared(), map:),
    )
  carried(put(scene, number, Seat(..seat, group: state)), number, effects)
}

/// The player's connection asks the finder `ask` of the service.
pub fn say(
  scene: Scene,
  number: Int,
  ask: finder_rule.Ask(groups_rule.Identity),
) -> Scene {
  tell(scene, number, groups_rule.Finds(card: groups.card(number), ask:))
}

pub fn start_kick(scene: Scene, by: Int, target: Int) -> Scene {
  say(scene, by, finder_rule.StartKick(groups.id(target)))
}

pub fn kick_vote(scene: Scene, by: Int, target: Int, yes: Bool) -> Scene {
  say(scene, by, finder_rule.CastKick(target: groups.id(target), yes:))
}

pub fn start_disband(scene: Scene, by: Int) -> Scene {
  say(scene, by, finder_rule.StartDisband)
}

pub fn disband_vote(scene: Scene, by: Int, yes: Bool) -> Scene {
  say(scene, by, finder_rule.CastDisband(yes:))
}

/// The dungeon's event of the match's copy ends, as the player tells it.
pub fn finishes(scene: Scene, number: Int) -> Scene {
  say(scene, number, finder_rule.Finished)
}

/// The player's frames whose ids are among `ids`, in the order sent.
pub fn ids_of(scene: Scene, number: Int, ids: List(Int)) -> List(Int) {
  list.filter(frame_ids(scene, number), list.contains(ids, _))
}

pub fn kick_started_frame(by starter: Int, on target: Int) -> Frame {
  message_support.encoded_frame(
    finder_kick_vote_started.message_id,
    finder_kick_vote_started.encode(FinderKickVoteStarted(
      starter_realm_id: groups.realm,
      starter_character_id: starter,
      target_realm_id: groups.realm,
      target_character_id: target,
    )),
  )
}

pub fn kick_cancelled_frame() -> Frame {
  message_support.encoded_frame(
    finder_kick_vote_cancelled.message_id,
    finder_kick_vote_cancelled.encode(FinderKickVoteCancelled),
  )
}

pub fn kick_failed_frame() -> Frame {
  message_support.encoded_frame(
    finder_kick_vote_failed.message_id,
    finder_kick_vote_failed.encode(FinderKickVoteFailed),
  )
}

pub fn kick_passed_frame() -> Frame {
  message_support.encoded_frame(
    finder_kick_vote_passed.message_id,
    finder_kick_vote_passed.encode(FinderKickVotePassed),
  )
}

pub fn kick_refused_frame(result result: Int, wait wait_ms: Int) -> Frame {
  message_support.encoded_frame(
    finder_kick_refused.message_id,
    finder_kick_refused.encode(FinderKickRefused(
      result: match_queue_result.from_value(result),
      cooldown_ms: wait_ms,
    )),
  )
}

pub fn disband_started_frame() -> Frame {
  message_support.encoded_frame(
    finder_disband_vote_started.message_id,
    finder_disband_vote_started.encode(FinderDisbandVoteStarted),
  )
}

pub fn disband_failed_frame() -> Frame {
  message_support.encoded_frame(
    finder_disband_vote_failed.message_id,
    finder_disband_vote_failed.encode(FinderDisbandVoteFailed),
  )
}

pub fn disband_refused_frame(result result: Int, wait wait_ms: Int) -> Frame {
  message_support.encoded_frame(
    finder_disband_refused.message_id,
    finder_disband_refused.encode(FinderDisbandRefused(
      result: match_queue_result.from_value(result),
      cooldown_ms: wait_ms,
    )),
  )
}

pub fn match_finished_frame() -> Frame {
  message_support.encoded_frame(
    finder_match_finished.message_id,
    finder_match_finished.encode(FinderMatchFinished),
  )
}

/// 0x42d: the player is out of the group `group`.
pub fn group_left_frame(group: Int, reason: GroupRemoveReason) -> Frame {
  message_support.encoded_frame(
    group_left.message_id,
    group_left.encode(GroupLeft(group_id: group, reason:)),
  )
}

/// 0x450: the player `number` is out of the group `group`.
pub fn member_removed_frame(
  group: Int,
  number: Int,
  reason: GroupRemoveReason,
) -> Frame {
  message_support.encoded_frame(
    group_remove.message_id,
    group_remove.encode(GroupRemove(
      group_id: group,
      word_value: 0,
      realm_id: groups.realm,
      character_id: number,
      reason:,
    )),
  )
}

/// 0x5d9 with `left_ms` in the dungeon's slot, MatchType 1, and nothing in the others.
pub fn penalty_frame(left_ms: Int) -> Frame {
  message_support.encoded_frame(
    finder_penalties.message_id,
    finder_penalties.encode(FinderPenalties(
      battleground_ms: 0,
      dungeon_ms: left_ms,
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
    )),
  )
}
