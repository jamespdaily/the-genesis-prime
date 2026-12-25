//// The groups service under its members' reports: how long its mailbox gets, and how long one
//// send of the news takes, when every member reports in the same instant once a second, with
//// leaves, joins and party lines between the reports.
////
//// ```
//// gleam run -m load/load_group_news            5000 members
//// gleam run -m load/load_group_news -- 500     500 members
//// ```
////
//// The environment is the other load runs' (`load/load_run`): the server's content is loaded as
//// its start loads it, and only the connection registry and the groups service are started.
////
//// ```
////  this process ── reports, leaves, offers, lines ──▶ groups service (the server's own)
////  stand-in connections, one a member  ◀── deliveries ──┘   sampled every 10 ms
//// ```
////
//// - A stand-in joins the connection registry as a connection does, accepts each invite it is
////   shown and tells this process when its news comes. No client and no socket takes part.
//// - The members form groups of 5. Each second every member reports a new value, one group in
////   ten loses a member and asks it back the next second, and one group in five says a party
////   line. Those rates are this project's guess.
//// - A send of the news is the news that reaches stand-ins with under 100 ms between one and
////   the next; its time is from the first to the last.
//// - The run prints and judges nothing: the bound on the service's mailbox is set from what it
////   prints.

import argv
import genesis_prime
import genesis_prime/data/message/group_character.{
  type GroupCharacter, GroupCharacter,
}
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/group_stat.{GroupStat}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/groups_rule.{
  type Card, type Command, type GroupId,
}
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/io
import gleam/list
import gleam/otp/static_supervisor as supervisor
import load/load_queue
import load/load_wait_lock

const default_members = 5000

const group_size = 5

/// How many seconds of reports the run sends.
const seconds = 30

/// One group in this many loses a member each second.
const one_group_in_leaves = 10

/// One group in this many says a party line each second.
const one_group_in_speaks = 5

/// The longest wait for the groups to form, and for one delivery of them.
const forming_ms = 60_000

/// News this far apart belongs to two sends.
const between_sends_ms = 100

pub fn main() -> Nil {
  let members = case argv.load().arguments {
    [given] -> {
      let assert Ok(members) = int.parse(given) as "the argument is a count"
      members / group_size * group_size
    }
    _ -> default_members
  }
  let settings = started()
  let joined = process.new_subject()
  let news = process.new_subject()
  let numbers = count(from: 1, to: members)
  list.each(numbers, stand_in(settings:, number: _, joined:, news:))
  list.each(numbers, fn(number) {
    tell(settings, number, groups_rule.Present(card(number)))
  })
  let leaders = list.filter(numbers, fn(number) { number % group_size == 1 })
  list.each(leaders, fn(leader) {
    count(from: leader + 1, to: leader + group_size - 1)
    |> list.each(offer(settings:, inviter: leader, target: _))
  })
  let groups = formed(joined:, left: members, held: dict.new())
  io.println(
    int.to_string(members)
    <> " members in groups of "
    <> int.to_string(group_size)
    <> "; "
    <> int.to_string(seconds)
    <> " s of reports",
  )
  let finder =
    load_queue.registered(kind: "groups service", name: settings.groups)
  let sampler = load_queue.start_mailboxes(finder:, read_cap: 0)
  let begin_ms = now_ms()
  list.each(count(from: 0, to: seconds - 1), fn(second) {
    process.sleep(int.max(0, begin_ms + second * 1000 - now_ms()))
    burst(settings:, leaders:, groups:, second:)
  })
  // The last reports' send comes a second after them.
  process.sleep(3000)
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  report(sampled:, news_at: received(news, []))
}

/// The connection registry and the groups service, as the server's tree starts them.
fn started() -> server.Settings {
  let #(tables, _count) = genesis_prime.load_tables()
  let spawns = genesis_prime.load_content(tables:)
  let settings = genesis_prime.settings(tables:, spawns:)
  let _tree =
    load_wait_lock.expect(
      supervisor.new(supervisor.OneForOne)
        |> supervisor.add(registry.supervised(settings.registry))
        |> supervisor.add(server.groups(settings))
        |> supervisor.start,
      "the registry and the groups service started",
    )
  settings
}

/// The stand-in connection of the member `number`, once it has joined the registry.
fn stand_in(
  settings settings: server.Settings,
  number number: Int,
  joined joined: Subject(#(Int, GroupId)),
  news news: Subject(Int),
) -> Nil {
  let ready = process.new_subject()
  let _pid =
    process.spawn(fn() {
      registry.join(
        registry: settings.registry,
        connection: ConnectionId(number),
      )
      process.send(ready, Nil)
      stand(settings:, number:, joined:, news:)
    })
  load_wait_lock.expect(
    process.receive(ready, within: forming_ms),
    "a stand-in joined the registry",
  )
}

fn stand(
  settings settings: server.Settings,
  number number: Int,
  joined joined: Subject(#(Int, GroupId)),
  news news: Subject(Int),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry: settings.registry,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case process.selector_receive_forever(selector) {
    exchange.SentByGroups(addressed:) ->
      case addressed.delivery {
        groups_rule.Invited(invite:, ..) ->
          tell(
            settings,
            number,
            groups_rule.Answer(invite:, accept: True, card: card(number)),
          )
        groups_rule.Joined(roster:) ->
          process.send(joined, #(number, roster.group))
        groups_rule.MemberNews(..) -> process.send(news, now_ms())
        _ -> Nil
      }
    _ -> Nil
  }
  stand(settings:, number:, joined:, news:)
}

/// Each member's group, once every member has been shown one.
fn formed(
  joined joined: Subject(#(Int, GroupId)),
  left left: Int,
  held held: Dict(Int, GroupId),
) -> Dict(Int, GroupId) {
  case left {
    0 -> held
    _ -> {
      let #(number, group) =
        load_wait_lock.expect(
          process.receive(joined, within: forming_ms),
          "every member joined a group",
        )
      formed(joined:, left: left - 1, held: dict.insert(held, number, group))
    }
  }
}

/// One second's reports, group by group, with the leaves, offers and lines between them.
fn burst(
  settings settings: server.Settings,
  leaders leaders: List(Int),
  groups groups: Dict(Int, GroupId),
  second second: Int,
) -> Nil {
  list.index_fold(leaders, Nil, fn(_, leader, index) {
    count(from: leader, to: leader + group_size - 1)
    |> list.each(fn(number) {
      tell(
        settings,
        number,
        groups_rule.Report(
          from: card(number).identity,
          request: second,
          values: values(health: second + 1),
        ),
      )
    })
    let last = leader + group_size - 1
    let turn = index % one_group_in_leaves
    case turn == second % one_group_in_leaves, dict.get(groups, last) {
      True, Ok(group) ->
        tell(
          settings,
          last,
          groups_rule.Leave(from: card(last).identity, group:),
        )
      _, _ -> Nil
    }
    case second > 0 && turn == { second - 1 } % one_group_in_leaves {
      True -> offer(settings:, inviter: leader, target: last)
      False -> Nil
    }
    case index % one_group_in_speaks, dict.get(groups, leader) {
      0, Ok(group) ->
        tell(
          settings,
          leader,
          groups_rule.Said(
            from: card(leader).identity,
            group:,
            request: second,
            spoken: spoken(),
          ),
        )
      _, _ -> Nil
    }
  })
}

fn offer(
  settings settings: server.Settings,
  inviter inviter: Int,
  target target: Int,
) -> Nil {
  tell(
    settings,
    target,
    groups_rule.Offer(from: card(inviter), to: card(target)),
  )
}

/// Tells the service what the connection of the member `number` would.
fn tell(settings: server.Settings, number: Int, command: Command) -> Nil {
  let _sent =
    load_wait_lock.expect(
      service.send_by_name(
        name: settings.groups,
        message: TellCall(message: groups_rule.Message(
          connection: ConnectionId(number),
          command:,
        )),
      ),
      "the groups service is running",
    )
  Nil
}

fn received(news: Subject(Int), held: List(Int)) -> List(Int) {
  case process.receive(news, within: 0) {
    Ok(at_ms) -> received(news, [at_ms, ..held])
    Error(Nil) -> held
  }
}

fn report(
  sampled sampled: load_queue.Mailboxes,
  news_at news_at: List(Int),
) -> Nil {
  let series = load_queue.queued_series(mailboxes: sampled)
  let longest = list.fold(series, 0, fn(longest, at) { int.max(longest, at.1) })
  io.println(
    "the service's longest mailbox: "
    <> int.to_string(longest)
    <> " messages, over "
    <> int.to_string(list.length(series))
    <> " samples, one every 10 ms",
  )
  let times =
    sends(list.sort(news_at, int.compare))
    |> list.sort(int.compare)
  case list.drop(times, list.length(times) / 2), list.last(times) {
    [median, ..], Ok(most) ->
      io.println(
        "a send of the news, first to last delivery: median "
        <> int.to_string(median)
        <> " ms, longest "
        <> int.to_string(most)
        <> " ms, over "
        <> int.to_string(list.length(times))
        <> " sends of "
        <> int.to_string(list.length(news_at))
        <> " messages in all",
      )
    _, _ -> io.println("no news was delivered")
  }
}

/// How long each send took, from the arrival times in order.
fn sends(arrivals: List(Int)) -> List(Int) {
  case arrivals {
    [] -> []
    [first, ..rest] -> {
      let #(first, last, times) =
        list.fold(rest, #(first, first, []), fn(so_far, at) {
          let #(first, last, times) = so_far
          case at - last < between_sends_ms {
            True -> #(first, at, times)
            False -> #(at, at, [last - first, ..times])
          }
        })
      [last - first, ..times]
    }
  }
}

fn now_ms() -> Int {
  runtime.now().monotonic_ms
}

/// The whole numbers from `from` to `to`, both in.
fn count(from from: Int, to to: Int) -> List(Int) {
  case from > to {
    True -> []
    False -> [from, ..count(from: from + 1, to:)]
  }
}

fn values(health health: Int) -> groups_rule.MemberValues {
  groups_rule.MemberValues(
    level: 50,
    path: 1,
    health:,
    max_health: 10_000,
    shield: 1000,
    max_shield: 1000,
    interrupt_armor: 0,
    max_interrupt_armor: 0,
    absorption: 0,
    max_absorption: 0,
    mana: 1000.0,
    max_mana: 1000.0,
    world_id: 870,
    world_zone_id: 1417,
    x: 1.0,
    y: 2.0,
    z: 3.0,
    in_combat: False,
  )
}

fn spoken() -> groups_rule.Spoken {
  groups_rule.Spoken(
    name: "Load",
    faction_id: 166,
    unit_id: 1,
    map: MapId(870, 0),
    incarnation: 1,
    text: [0x68, 0x69],
    formats: [],
  )
}

fn card(number: Int) -> Card {
  groups_rule.Card(
    identity: groups_rule.Identity(realm_id: 1, character_id: number),
    details: details(name: "Load" <> int.to_string(number)),
  )
}

/// A member record with every value the service never reads at 0.
fn details(name name: String) -> GroupCharacter {
  let stat = GroupStat(value_16: 0, value_8: 0)
  GroupCharacter(
    name:,
    faction_id: 166,
    race_id: 1,
    class_id: 4,
    sex: 0,
    level: 50,
    effective_level: 50,
    path: 1,
    unnamed_bits: 0,
    member_id: 0,
    stat_1: stat,
    stat_2: stat,
    stat_3: stat,
    stat_4: stat,
    stat_5: stat,
    mentoring_realm_id: 0,
    mentoring_character_id: 0,
    unnamed_value_a: 0,
    word_1: 0,
    word_2: 0,
    word_3: 0,
    word_4: 0,
    word_5: 0,
    word_6: 0,
    word_7: 0,
    word_8: 0,
    word_9: 0,
    word_10: 0,
    word_11: 0,
    word_12: 0,
    place: GroupPlace(realm_id: 1, zone_id: 0, map_id: 0, phase_id: 0),
    unnamed_flag: 0,
    unnamed_value_b: 0,
    unnamed_value_c: 0,
    entries: [],
  )
}
