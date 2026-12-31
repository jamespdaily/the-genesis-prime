//// A character's side of its group's live values (`genesis_prime/character/group/group`): the
//// one report its connection has out to the groups service, and the 0x466 and 0x469 it writes
//// of the other members. The last test drives the service's rule and several connections
//// together and reads what each client gets. Expected values come from these places.
//// - `0x140607490` (and `0x140603380`): the client writes a 0x466 into the member it holds, and
////   an identity that is no member of a known group is written through a null pointer.
//// - `opcode.0x466`: the fields of the values, the two phase words; `0x140744860`: a member
////   whose phase words do not share bit 0 with the player's is shown in the wrong phase.
//// - `opcode.0x469`: one message covers one world; `0x140426bc0`: flags bit 1 is PvE combat.
//// - `opcode.0x427`, `opcode.0x405`, `opcode.0x450` and `opcode.0x42d`: the members the client
////   holds.

import bots/bot_frames
import genesis_prime/character/barrier.{type Barrier}
import genesis_prime/character/group/finder
import genesis_prime/character/group/group.{
  type Effect, type Player, type State, Player, Send, Shell, TellGroups, Watch,
}
import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/float32
import genesis_prime/data/message/group_add
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_kick.{GroupKick}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_member_positions.{GroupMemberPositions}
import genesis_prime/data/message/group_member_stats.{
  type GroupMemberStats, GroupMemberStats,
}
import genesis_prime/data/message/group_position.{GroupPosition}
import genesis_prime/data/message/group_remove
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_stat.{GroupStat}
import genesis_prime/platform/address/map_id
import genesis_prime/platform/groups/groups_rule.{
  type Addressed, type Command, type Delivery, type Identity, type MemberValues,
  Changed, GroupId, Identity, MemberValues, Roster,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type TimerId, type WatchId, Connection, ConnectionId,
}
import genesis_prime/shared/unit/copy.{LevelKind, Revisions}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import qcheck
import support/connection_rule_support as support
import support/fixture_tables
import support/group_feature_support as feature_support
import support/groups_rule_support as groups
import support/message_support
import tools/owned_test

/// The group the single connection's tests show.
const the_group = 7

fn player(number number: Int, connection connection: Int) -> Player {
  Player(
    connection: ConnectionId(connection),
    card: groups.card(number),
    // Read only for an invite by name, which no event here sends.
    realm_name: "",
    ignored: [],
  )
}

/// The values the tests give the member `number`, standing in the World `world_id`.
fn values(number: Int, world_id: Int, in_combat: Bool) -> MemberValues {
  MemberValues(
    level: 12,
    path: 2,
    health: 900 + number,
    max_health: 1000,
    shield: 300,
    max_shield: 400,
    interrupt_armor: 2,
    max_interrupt_armor: 3,
    absorption: 50,
    max_absorption: 60,
    mana: 250.0,
    max_mana: 500.0,
    world_id:,
    world_zone_id: 1417,
    x: int.to_float(number),
    y: 2.0,
    z: 3.0,
    in_combat:,
    terrain_loaded: True,
  )
}

/// The player 1's connection shown the group of the players 1 to 4.
fn joined() -> State {
  let roster =
    Roster(
      group: GroupId(the_group),
      leader: groups.id(1),
      max_size: 5,
      members: list.map([1, 2, 3, 4], groups.member),
    )
  feature_support.delivered(feature_support.up(1), groups_rule.Joined(roster:)).0
}

fn stats_in(frames: List(Frame)) -> List(GroupMemberStats) {
  bot_frames.decoded(
    frames,
    group_member_stats.message_id,
    group_member_stats.decode,
  )
}

fn places_in(
  frames: List(Frame),
) -> List(group_member_positions.GroupMemberPositions) {
  bot_frames.decoded(
    frames,
    group_member_positions.message_id,
    group_member_positions.decode,
  )
}

fn news(numbers: List(#(Int, Int, Bool))) -> Delivery {
  groups_rule.MemberNews(
    group: GroupId(the_group),
    members: list.map(numbers, fn(row) {
      Changed(member: groups.id(row.0), values: values(row.0, row.1, row.2))
    }),
  )
}

pub fn member_news_is_one_value_message_a_member_and_one_place_message_a_world_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, effects) =
    feature_support.delivered(
      joined(),
      news([#(2, 870, True), #(3, 870, False), #(4, 51, False)]),
    )
  let written = feature_support.frames(effects)
  assert list.length(written) == 5 as "three 0x466 and two 0x469"
  let stat = GroupStat(value_16: 0, value_8: 0)
  let stats = stats_in(written)
  assert list.map(stats, fn(message) { message.character_id }) == [2, 3, 4]
  let assert [second, ..] = stats
  assert second
    == GroupMemberStats(
      group_id: the_group,
      realm_id: groups.realm,
      character_id: 2,
      level: 12,
      effective_level: 12,
      group_finder_mask: 0,
      unnamed_value: 0,
      stat_1: stat,
      stat_2: stat,
      stat_3: stat,
      stat_4: stat,
      stat_5: stat,
      health: message_support.half(902),
      max_health: message_support.half(1000),
      shield: message_support.half(300),
      max_shield: message_support.half(400),
      interrupt_armor: message_support.half(2),
      max_interrupt_armor: message_support.half(3),
      absorption: message_support.half(50),
      max_absorption: message_support.half(60),
      mana: message_support.half(250),
      max_mana: message_support.half(500),
      healing_absorb: 0,
      max_healing_absorb: 0,
      phases_in: 1,
      phases_seen: 1,
      path: 2,
    )
  let identity = fn(number) {
    GroupIdentity(realm_id: groups.realm, character_id: number)
  }
  let position = fn(number) {
    GroupPosition(
      x: float32.to_bits(int.to_float(number)),
      y: float32.to_bits(2.0),
      z: float32.to_bits(3.0),
    )
  }
  assert places_in(written)
    == [
      GroupMemberPositions(
        group_id: the_group,
        world_id: 870,
        members: [identity(2), identity(3)],
        positions: [position(2), position(3)],
        flags: [2, 0],
        world_zone_ids: [1417, 1417],
      ),
      GroupMemberPositions(
        group_id: the_group,
        world_id: 51,
        members: [identity(4)],
        positions: [position(4)],
        flags: [0],
        world_zone_ids: [1417],
      ),
    ]
}

pub fn member_news_after_leaving_writes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let one = news([#(2, 870, False)])
  let #(state, before) = feature_support.delivered(joined(), one)
  assert list.length(stats_in(feature_support.frames(before))) == 1
    as "a member is written its group's news"

  let #(_, another) =
    feature_support.delivered(
      state,
      groups_rule.MemberNews(group: GroupId(8), members: [
        Changed(member: groups.id(2), values: values(2, 870, False)),
      ]),
    )
  assert feature_support.frames(another) == [] as "nor another group's"

  let #(out, _) =
    feature_support.delivered(
      state,
      groups_rule.Left(
        group: GroupId(the_group),
        reason: group_remove_reason.Left,
      ),
    )
  let #(_, after) = feature_support.delivered(out, one)
  assert feature_support.frames(after) == [] as "after leaving"

  let #(camped, _) = group.left(group: state, connection: ConnectionId(1))
  let #(_, late) = feature_support.delivered(camped, one)
  assert feature_support.frames(late) == [] as "after a camp"
}

/// The number and values of each report the effects tell the service.
fn told(effects: List(Effect)) -> List(#(Int, MemberValues)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(TellGroups(message:, ..)) ->
        case message.command {
          groups_rule.Report(request:, values:, ..) -> Ok(#(request, values))
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

fn reports(state: State, number: Int) -> #(State, List(Effect)) {
  group.reported(
    group: state,
    connection: ConnectionId(1),
    values: values(number, 870, False),
  )
}

pub fn a_connection_holds_only_the_newest_report_until_the_last_is_acknowledged_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, first) = reports(joined(), 2)
  let assert [#(request, sent)] = told(first) as "the first goes at once"
  assert sent == values(2, 870, False)
  let #(state, second) = reports(state, 3)
  let #(state, third) = reports(state, 4)
  assert told(second) == [] && told(third) == [] as "one report out"

  let #(state, stale) =
    feature_support.delivered(
      state,
      groups_rule.ReportTaken(request: request + 1000),
    )
  assert told(stale) == [] as "another report's answer changes nothing"
  let #(state, taken) =
    feature_support.delivered(state, groups_rule.ReportTaken(request:))
  let assert [#(next, newest)] = told(taken) as "one more"
  assert newest == values(4, 870, False) as "with the last values"
  assert next != request
  let #(state, none) =
    feature_support.delivered(state, groups_rule.ReportTaken(request: next))
  assert told(none) == []
  let #(state, at_once) = reports(state, 5)
  assert list.length(told(at_once)) == 1 as "none out, so it goes at once"

  // The service dies with a report out: the held one and the wait are dropped.
  let #(state, held) = reports(state, 6)
  assert told(held) == []
  let #(state, lost) = feature_support.crashed(state)
  assert told(lost) == []
  let #(state, down) = reports(state, 7)
  assert told(down) == [] as "no service"
  let #(state, retried) =
    group.retry_due(group: state, connection: ConnectionId(1), card: fn(_) {
      groups.card(1)
    })
  assert told(retried) == [] as "nothing held is sent to the new service"
  let roster =
    Roster(group: GroupId(9), leader: groups.id(1), max_size: 5, members: [
      groups.member(1),
      groups.member(2),
    ])
  let #(state, _) =
    feature_support.delivered(state, groups_rule.Joined(roster:))
  let #(_, again) = reports(state, 8)
  let assert [#(_, fresh)] = told(again) as "the wait was dropped too"
  assert fresh == values(8, 870, False)
}

// ---- the service and four connections together ----

/// The players of the property.
const players = [1, 2, 3, 4]

type Inbound {
  Delivered(addressed: Addressed)
  ServiceGone(watch: WatchId)
}

/// One player's connection, the frames held back while a level is unapplied, what waits in the
/// connection's mailbox and the group its client holds.
type Client {
  Client(
    connection: Int,
    feature: State,
    barrier: Barrier,
    level: Int,
    inbox: List(Inbound),
    in_world: Bool,
    watched_start: Int,
    group: Option(Int),
    members: List(Identity),
  )
}

type Server {
  Server(
    service: groups_rule.State,
    start: Int,
    watches: Dict(Int, WatchId),
    timers: List(TimerId),
    clients: Dict(Int, Client),
    connections: Int,
    values_written: Int,
    places_written: Int,
  )
}

fn new_client(connection: Int) -> Client {
  let revisions =
    Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 0,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    )
  Client(
    connection:,
    feature: group.new(),
    barrier: barrier.new(revisions:),
    level: 0,
    inbox: [],
    in_world: False,
    watched_start: 0,
    group: None,
    members: [],
  )
}

fn new_server() -> Server {
  Server(
    service: groups.empty(),
    start: 0,
    watches: dict.new(),
    timers: [],
    clients: dict.from_list(
      list.map(players, fn(number) { #(number, new_client(number)) }),
    ),
    connections: 0,
    values_written: 0,
    places_written: 0,
  )
}

fn client(server: Server, number: Int) -> Client {
  let assert Ok(client) = dict.get(server.clients, number)
  client
}

fn put(server: Server, number: Int, client: Client) -> Server {
  Server(..server, clients: dict.insert(server.clients, number, client))
}

/// What the client keeps of one frame; a value or a place of a character its group does not
/// hold fails the test.
fn read(server: Server, number: Int, frame: Frame) -> Server {
  let held = client(server, number)
  let identity = fn(realm_id, character_id) {
    Identity(realm_id:, character_id:)
  }
  let holds = fn(group_id, member) {
    assert held.group == Some(group_id) as "the frame's group is the client's"
    assert list.contains(held.members, member)
      as "the frame names a member of the client's group"
  }
  let one = [frame]
  case
    bot_frames.decoded(one, group_join.message_id, group_join.decode),
    bot_frames.decoded(one, group_add.message_id, group_add.decode),
    bot_frames.decoded(one, group_remove.message_id, group_remove.decode),
    bot_frames.decoded(one, group_left.message_id, group_left.decode),
    stats_in(one),
    places_in(one)
  {
    [join], _, _, _, _, _ ->
      put(
        server,
        number,
        Client(
          ..held,
          group: Some(join.group.group_id),
          members: list.map(join.group.members, fn(member) {
            identity(member.realm_id, member.character_id)
          }),
        ),
      )
    _, [add], _, _, _, _ ->
      case held.group == Some(add.group_id) {
        True ->
          put(
            server,
            number,
            Client(..held, members: [
              identity(add.member.realm_id, add.member.character_id),
              ..held.members
            ]),
          )
        False -> server
      }
    _, _, [removed], _, _, _ ->
      case held.group == Some(removed.group_id) {
        True ->
          put(
            server,
            number,
            Client(
              ..held,
              members: list.filter(held.members, fn(member) {
                member != identity(removed.realm_id, removed.character_id)
              }),
            ),
          )
        False -> server
      }
    _, _, _, [left], _, _ ->
      case held.group == Some(left.group_id) {
        True -> put(server, number, Client(..held, group: None, members: []))
        False -> server
      }
    _, _, _, _, [stats], _ -> {
      holds(stats.group_id, identity(stats.realm_id, stats.character_id))
      Server(..server, values_written: server.values_written + 1)
    }
    _, _, _, _, _, [places] -> {
      list.each(places.members, fn(member) {
        holds(places.group_id, identity(member.realm_id, member.character_id))
      })
      Server(..server, places_written: server.places_written + 1)
    }
    _, _, _, _, _, _ -> server
  }
}

/// The sends, watches and timers of one step of the service: each send waits in the mailbox of
/// the connection it goes to, if that is still a player's.
fn serviced(server: Server, done: #(groups_rule.State, groups.Step)) -> Server {
  let #(service, step) = done
  let server = Server(..server, service:)
  let server =
    list.fold(support.watches(step), server, fn(server, watched) {
      case watched {
        #(watch, Connection(ConnectionId(connection))) ->
          Server(
            ..server,
            watches: dict.insert(server.watches, connection, watch),
          )
        _ -> server
      }
    })
  // A cancelled timer is taken off, as the service's own never fires.
  let server =
    list.fold(support.service_timers(step), server, fn(server, started) {
      let timers = case started {
        #(timer, Some(_)) -> list.append(server.timers, [timer])
        #(timer, None) ->
          list.filter(server.timers, fn(other) { other != timer })
      }
      Server(..server, timers:)
    })
  list.fold(support.sends(step), server, fn(server, send) {
    let #(connection, addressed) = send
    list.fold(players, server, fn(server, number) {
      let held = client(server, number)
      case held.connection == connection {
        True ->
          put(
            server,
            number,
            Client(
              ..held,
              inbox: list.append(held.inbox, [Delivered(addressed)]),
            ),
          )
        False -> server
      }
    })
  })
}

fn tell(server: Server, connection: Int, command: Command) -> Server {
  serviced(server, groups.told(state: server.service, connection:, command:))
}

/// What the connection of the player `number` carries out of its feature's step.
fn carried(
  server: Server,
  number: Int,
  done: #(State, List(Effect)),
) -> Server {
  let #(feature, effects) = done
  let server = put(server, number, Client(..client(server, number), feature:))
  list.fold(effects, server, fn(server, effect) {
    let held = client(server, number)
    case effect {
      Send(frame:) -> {
        let #(barrier, now) =
          barrier.own_frames(barrier: held.barrier, frames: [frame])
        list.fold(
          now,
          put(server, number, Client(..held, barrier:)),
          fn(server, frame) { read(server, number, frame) },
        )
      }
      Shell(Watch(target: step.Groups, ..)) ->
        put(server, number, Client(..held, watched_start: server.start))
      Shell(TellGroups(message:, ..)) ->
        case held.watched_start == server.start {
          True -> {
            let ConnectionId(connection) = message.connection
            tell(server, connection, message.command)
          }
          False -> server
        }
      _ -> server
    }
  })
}

/// The player `target` joins the group of `inviter`, or makes one with it.
fn join(server: Server, inviter: Int, target: Int) -> Server {
  let from = client(server, inviter)
  let to = client(server, target)
  case inviter != target && from.in_world && to.in_world {
    False -> server
    True -> {
      let #(service, offered) =
        groups.told(
          state: server.service,
          connection: to.connection,
          command: groups_rule.Offer(
            from: groups.card(inviter),
            to: groups.card(target),
          ),
        )
      let invites =
        list.filter_map(support.sends(offered), fn(send) {
          case { send.1 }.delivery {
            groups_rule.Invited(invite:, ..) -> Ok(invite)
            _ -> Error(Nil)
          }
        })
      let server = serviced(server, #(service, offered))
      case invites {
        [invite] ->
          tell(
            server,
            to.connection,
            groups_rule.Answer(invite:, accept: True, card: groups.card(target)),
          )
        _ -> server
      }
    }
  }
}

fn asked(server: Server, number: Int, asked: group.Asked) -> Server {
  let held = client(server, number)
  carried(
    server,
    number,
    group.asked(
      group: held.feature,
      player: player(number, held.connection),
      asked:,
    ),
  )
}

fn deliver(server: Server, number: Int) -> Server {
  let held = client(server, number)
  case held.inbox {
    [] -> server
    [first, ..inbox] -> {
      let server = put(server, number, Client(..held, inbox:))
      case first {
        Delivered(addressed:) ->
          carried(
            server,
            number,
            group.delivered(
              group: held.feature,
              connection: ConnectionId(held.connection),
              card: fn(_) { groups.card(number) },
              addressed:,
              may_play: fn(_) { False },
              world_of: finder.world_of(fixture_tables.shared(), _),
            ),
          )
        ServiceGone(watch:) ->
          case
            group.watch_ended(group: held.feature, watch:, end: step.Crashed)
          {
            Ok(done) -> carried(server, number, done)
            Error(Nil) -> server
          }
      }
    }
  }
}

/// The player `number` enters the world. The character is a new one, with a barrier of its own,
/// and its client comes from character select with no group.
fn enter(server: Server, number: Int) -> Server {
  let held = client(server, number)
  let fresh = new_client(held.connection)
  case held.in_world {
    True -> server
    False ->
      carried(
        put(
          server,
          number,
          Client(
            ..fresh,
            feature: held.feature,
            inbox: held.inbox,
            in_world: True,
          ),
        ),
        number,
        group.entered(
          group: held.feature,
          connection: ConnectionId(held.connection),
          card: groups.card(number),
          map: map_id.MapId(world_id: 870, instance: 0),
          stand: residence_map.NoDungeonCopy,
        ),
      )
  }
}

/// A connection the player `number` logs in on anew: nothing of the old one is kept.
fn fresh_connection(server: Server, number: Int) -> Server {
  let connections = server.connections + 1
  put(
    Server(..server, connections:),
    number,
    new_client(connections * 100 + number),
  )
}

/// One event of the property: its kind and two players.
fn took(server: Server, event: #(Int, Int, Int)) -> Server {
  let #(kind, a, b) = event
  let held = client(server, a)
  let group_id = group.held_id(group: held.feature)
  case kind {
    0 -> join(server, a, b)
    1 -> asked(server, a, group.Leaves(GroupLeave(group_id:, disband: 0)))
    2 -> asked(server, a, group.Leaves(GroupLeave(group_id:, disband: 1)))
    3 ->
      asked(
        server,
        a,
        group.Kicks(GroupKick(
          group_id:,
          realm_id: groups.realm,
          character_id: b,
        )),
      )
    4 | 5 ->
      carried(
        server,
        a,
        group.reported(
          group: held.feature,
          connection: ConnectionId(held.connection),
          values: values(a, 870 + b % 2, False),
        ),
      )
    // A level held back, or applied: the frames made meanwhile wait and then go in order.
    6 -> {
      let #(barrier, level) =
        barrier.sent(barrier: held.barrier, kind: LevelKind)
      put(server, a, Client(..held, barrier:, level:))
    }
    7 -> {
      let #(barrier, release) =
        barrier.applied(
          barrier: held.barrier,
          kind: LevelKind,
          revision: held.level,
        )
      list.fold(
        release.frames,
        put(server, a, Client(..held, barrier:)),
        fn(server, frame) { read(server, a, frame) },
      )
    }
    8 ->
      case list.drop(server.timers, b - 1) {
        [timer, ..] -> {
          let server =
            Server(
              ..server,
              timers: list.filter(server.timers, fn(other) { other != timer }),
            )
          serviced(server, groups.fired(state: server.service, timer:))
        }
        [] -> server
      }
    9 ->
      case held.in_world {
        True -> {
          let done =
            group.left(
              group: held.feature,
              connection: ConnectionId(held.connection),
            )
          // The client holds its group until character select, so the frames a level held can
          // still reach it; `enter` is what ends that.
          let server = put(server, a, Client(..held, in_world: False))
          carried(server, a, done)
        }
        False -> server
      }
    10 -> enter(server, a)
    // The character logs in again while its old connection still holds it.
    11 -> enter(fresh_connection(server, a), a)
    // The connection ends by a crash.
    12 ->
      case dict.get(server.watches, held.connection) {
        Ok(watch) ->
          serviced(
            fresh_connection(server, a),
            groups.ended(state: server.service, watch:, end: step.Crashed),
          )
        Error(Nil) -> server
      }
    13 -> {
      let start = server.start + 1
      let server =
        list.fold(players, server, fn(server, number) {
          let held = client(server, number)
          case held.feature.service, held.watched_start == server.start {
            group.Up(watch:, ..), True ->
              put(
                server,
                number,
                Client(
                  ..held,
                  inbox: list.append(held.inbox, [ServiceGone(watch)]),
                ),
              )
            _, _ -> server
          }
        })
      let settings = groups_rule.rule(start:).settings
      Server(
        ..server,
        start:,
        service: groups_rule.new(settings),
        watches: dict.new(),
        timers: [],
      )
    }
    14 ->
      carried(
        server,
        a,
        group.retry_due(
          group: held.feature,
          connection: ConnectionId(held.connection),
          card: fn(_) { groups.card(a) },
        ),
      )
    _ -> deliver(server, a)
  }
}

fn delivered_all(server: Server) -> Server {
  case list.any(players, fn(number) { client(server, number).inbox != [] }) {
    True -> delivered_all(list.fold(players, server, deliver))
    False -> server
  }
}

/// The players 1 to 3 in one group and 4 alone, all in the world.
fn started() -> Server {
  let server = list.fold(players, new_server(), enter)
  server |> join(1, 2) |> join(1, 3) |> delivered_all
}

pub fn no_client_frame_names_a_character_outside_its_group_test() -> Nil {
  use <- owned_test.run(60_000)
  // The control: in a run with no surprise, values and places do reach the clients.
  let reported =
    started()
    |> took(#(4, 1, 1))
    |> took(#(4, 2, 1))
    |> took(#(8, 1, 1))
    |> took(#(8, 1, 1))
    |> delivered_all
  assert reported.values_written > 0 && reported.places_written > 0
    as "the run writes member values and places"

  let events =
    qcheck.generic_list(
      elements_from: qcheck.tuple3(
        qcheck.bounded_int(from: 0, to: 24),
        qcheck.bounded_int(from: 1, to: 4),
        qcheck.bounded_int(from: 1, to: 4),
      ),
      length_from: qcheck.bounded_int(from: 0, to: 80),
    )
  qcheck.given(events, fn(drawn) {
    let _end = drawn |> list.fold(started(), took) |> delivered_all
    Nil
  })
}
