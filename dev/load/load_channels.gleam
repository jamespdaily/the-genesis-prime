//// The channels service and the who list at 5,000 simulated players: 100,000 memberships, and
//// one channel that holds them all.
////
//// ```
//// gleam run -m load/load_channels -- storm      500 entries a second for 10 s
//// gleam run -m load/load_channels -- restart    the service is killed with all of them in
//// gleam run -m load/load_channels -- held       20 changes and lists a second for 60 s; the
////                                               full channel's line, kick and member list, and
////                                               then an 8 s lock on the service's writes
//// gleam run -m load/load_channels -- who        a /who that 5,000 rows match, and the round of
////                                               100 account friends among them
//// ```
////
//// The environment is the other load runs' (`load/load_run`): PGDATABASE names a migrated
//// database with no rows, one for each run. One node runs the server's own registry, store and
//// channels service (the who case its who table), and the players.
////
//// ```
////  driver ── enter, ask ──▶ 5,000 stand-ins ── tells ──▶ channels service ──▶ store ──▶ Postgres
////                           registry, channel groups ◀── deliveries ──┘   sampled every 10 ms
//// ```
////
//// - A stand-in is a connection without a socket or a client: it joins the registry, runs the
////   connection's channel feature (`character/chat/custom_channels`) on what it is sent and
////   carries out that feature's effects. So no packet is written, and a figure here holds no
////   time a socket takes.
//// - The settle's figure is one settle of all the players asked of the store by itself, before
////   the service holds anyone: the longest the service's own can be.
//// - 20 channels each is the most a character has: 19 of 100 members and the one of everyone.
//// - The limits are `load/load_guilds`' where it has one; the rest are this project's choice.

import argv
import genesis_prime
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/who_list
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/who_request.{type WhoRequest, WhoRequest}
import genesis_prime/data/message/who_response
import genesis_prime/data/table/loader/store.{type Tables} as _
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/deadline
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/chat/who
import genesis_prime/unit/exchange
import gleam/bool
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process.{type Monitor, type Name, type Pid, type Subject}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import load/load_group_news
import load/load_guilds
import load/load_judged.{type Condition, Condition, Judged}
import load/load_queue
import load/load_sample
import load/load_step
import load/load_wait_lock
import pog
import tools/add_account
import tools/log_capture
import tools/pad_characters

const players = 5000

/// The channels each player is in, the one of everyone among them.
const channels_each = 20

/// The members of each channel but the one of everyone.
const small_members = 100

const storm_per_second = 500

const storm_latency_ms = 1000

const restart_limit_ms = 10_000

const who_latency_us = 50_000

const who_rows = 50

const who_reads_in_turn = 200

const who_per_second = 50

const who_window_ms = 30_000

const requests_per_second = 20

const window_ms = 60_000

/// When, in the `held` window, the full channel's line, kick and member list are asked, and the
/// lock is taken and let go.
const line_at_ms = 10_000

const kick_at_ms = 15_000

const members_at_ms = 20_000

const hold_at_ms = 30_000

const hold_ms = 8000

/// What a request taken just inside the service's age limit may still take.
const late_slack_ms = 1000

const mailbox_recovered = 10

const recovered_within_ms = 5000

const room_latency_ms = 1000

/// The most members a list holds besides its asker.
const room_listed = 1000

/// How long after the last request its answer is still waited for.
const drain_ms = 10_000

/// The longest wait for every player's list.
const lists_ms = 60_000

/// The zone every row of the who case stands in, a WorldZone row of the client's.
const who_zone = 13

type Case {
  Storm
  Restart
  Held
  Who
}

/// What a stand-in is told.
type Command {
  EnterWorld
  Ask(request: channel_rule.Request)
  RetryDue
  WatchFailed
}

type Mail {
  Told(Command)
  FromServer(exchange.Message)
  ServiceDown(process.Down)
}

/// What a stand-in tells the driver.
type Event {
  Ready(number: Int, commands: Subject(Command))
  /// A list reached the player `waited_ms` after it entered.
  Listed(at_ms: Int, waited_ms: Int, channels: Int)
  Answered(outcome: channels_rule.Outcome, waited_ms: Int)
  /// The line of a change of the channel `channel_id` reached a member.
  Noticed(channel_id: Int, at_ms: Int)
  /// A line said on a channel reached a member.
  Heard(at_ms: Int)
}

type Stand {
  Stand(
    player: custom_channels.Player,
    feature: custom_channels.State,
    entered_ms: Int,
    /// When each request that is out was sent.
    sent: Dict(Int, Int),
    watch: Option(Monitor),
    settings: server.Settings,
    commands: Subject(Command),
    events: Subject(Event),
  )
}

/// The seeded server and what the driver holds of it.
type World {
  World(
    settings: server.Settings,
    pool: pog.Connection,
    ids: List(Int),
    /// The channel of everyone.
    room: Int,
    /// The other channels by their number, 19 for each 100 players.
    small: Dict(Int, Int),
  )
}

/// What the samplers of the service saw.
type Sampled {
  Sampled(mailboxes: load_queue.Mailboxes, bytes: Int)
}

pub fn main() -> Nil {
  let case_ = case argv.load().arguments {
    ["storm"] -> Storm
    ["restart"] -> Restart
    ["held"] -> Held
    ["who"] -> Who
    _ -> panic as "the argument is storm, restart, held or who"
  }
  let #(tables, _count) = genesis_prime.load_tables()
  let spawns = genesis_prime.load_content(tables:)
  let settings = genesis_prime.settings(tables:, spawns:)
  case case_ {
    Storm -> storm(seeded(settings))
    Restart -> restart(seeded(settings))
    Held -> stalled(seeded(settings))
    Who -> who_reads(settings:, tables:)
  }
}

// The conditions of each case.

/// The conditions of the `storm` case: how long each player waited for its list, and how many
/// settles ended with no certain answer.
pub fn storm_conditions(
  listed_ms listed_ms: List(Int),
  unsettled unsettled: Int,
) -> List(Condition) {
  [
    p99_under(
      values: listed_ms,
      limit: storm_latency_ms,
      what: "the wait for a list, in ms",
    ),
    all_settled(unsettled),
  ]
}

/// The conditions of the `restart` case: how long after the kill each player was sent its list.
pub fn restart_conditions(
  listed_ms listed_ms: List(Int),
  unsettled unsettled: Int,
) -> List(Condition) {
  [
    all_within(
      values: listed_ms,
      limit: restart_limit_ms,
      what: "the lists after the kill, in ms",
    ),
    all_settled(unsettled),
  ]
}

/// The conditions of the `who` case: the time of each read and its answer, in microseconds, and
/// the rows each answer held.
pub fn who_conditions(
  answer_us answer_us: List(Int),
  rows rows: List(Int),
) -> List(Condition) {
  [
    p99_under(
      values: answer_us,
      limit: who_latency_us,
      what: "a read and its answer, in microseconds",
    ),
    all_within(values: rows, limit: who_rows, what: "the rows of an answer"),
  ]
}

/// The conditions of the lock in the `held` case: how old each request was when it ended
/// carried out, and when it ended not run, how many changes were stored and how many the channel
/// rule refused, whether the service ended, and the samples of its mailbox as `#(ms, messages)`
/// with the lock let go at `released_ms`. Each change is one its asker may make, so none is
/// refused.
pub fn held_conditions(
  carried_ms carried_ms: List(Int),
  refused_ms refused_ms: List(Int),
  changed changed: Int,
  change_refusals change_refusals: Int,
  ended ended: Bool,
  series series: List(#(Int, Int)),
  released_ms released_ms: Int,
) -> List(Condition) {
  // The age at which the service does not run a request.
  let age_limit_ms = channels_rule.rule().settings.request_ms
  let aged = list.count(refused_ms, fn(ms) { ms > age_limit_ms })
  [
    all_within(
      values: carried_ms,
      limit: age_limit_ms + late_slack_ms,
      what: "the requests carried out, in ms from their sending",
    ),
    Condition(
      held: aged > 0,
      said: int.to_string(aged)
        <> " requests older than the age limit were not run",
    ),
    Condition(
      held: changed > 0 && change_refusals == 0,
      said: int.to_string(changed)
        <> " changes were stored and "
        <> int.to_string(change_refusals)
        <> " refused, to be 0",
    ),
    Condition(held: !ended, said: case ended {
      True -> "the channels service ended"
      False -> "the channels service did not end"
    }),
    load_guilds.judged_recovery(
      series:,
      released_ms:,
      within_ms: recovered_within_ms,
      under: mailbox_recovered,
    ),
  ]
}

/// The conditions of the full channel: when its line and its kick's notice reached each member,
/// in ms from their sending, and the members each list held.
pub fn room_conditions(
  line_ms line_ms: List(Int),
  kick_ms kick_ms: List(Int),
  listed listed: List(Int),
) -> List(Condition) {
  [
    all_within(
      values: line_ms,
      limit: room_latency_ms,
      what: "the full channel's line, in ms",
    ),
    all_within(
      values: kick_ms,
      limit: room_latency_ms,
      what: "the full channel's notice of a kick, in ms",
    ),
    Condition(
      held: listed != [] && list.all(listed, fn(size) { size == room_listed }),
      said: "the full channel's lists held ["
        <> string.join(list.map(listed, int.to_string), ", ")
        <> "] members, to be "
        <> int.to_string(room_listed),
    ),
  ]
}

fn longest(values: List(Int)) -> Int {
  list.fold(values, 0, int.max)
}

fn p99_under(
  values values: List(Int),
  limit limit: Int,
  what what: String,
) -> Condition {
  let p99 = load_step.percentile(values:, percent: 99)
  Condition(
    held: values != [] && p99 < limit,
    said: what
      <> ": "
      <> int.to_string(list.length(values))
      <> " measured, 99th percentile "
      <> int.to_string(p99)
      <> ", to be under "
      <> int.to_string(limit),
  )
}

fn all_within(
  values values: List(Int),
  limit limit: Int,
  what what: String,
) -> Condition {
  Condition(
    held: values != [] && longest(values) <= limit,
    said: what
      <> ": "
      <> int.to_string(list.length(values))
      <> " measured, the longest "
      <> int.to_string(longest(values))
      <> ", to be at most "
      <> int.to_string(limit),
  )
}

fn all_settled(unsettled: Int) -> Condition {
  Condition(
    held: unsettled == 0,
    said: int.to_string(unsettled) <> " settles ended with no certain answer",
  )
}

// The cases.

/// Every player enters at the storm's rate.
fn storm(world: World) -> Nil {
  let settle = settle_ms(world)
  let logged = capture_log()
  let events = process.new_subject()
  let stands = stand_ins(world:, events:)
  let sampling = start_sampling(world.settings)
  enter_all(stands)
  let listed = lists(events:, left: players, found: [])
  process.sleep(2000)
  let sampled = stop_sampling(sampling)
  let waits = list.map(listed, fn(one) { one.1 })
  report_lists(
    world:,
    timed: "from entry to a list, ms",
    waits:,
    listed:,
    settle:,
    sampled:,
    conditions: [
      load_judged.processes_found_in_every_sample(
        kind: sampled.mailboxes.kind,
        fewest: fewest_found(sampled),
        needed: 1,
      ),
      ..storm_conditions(waits, unsettled: unsettled(logged))
    ],
  )
}

/// The service is killed with every player in, and each enters again.
fn restart(world: World) -> Nil {
  let settle = settle_ms(world)
  let events = process.new_subject()
  let stands = stand_ins(world:, events:)
  enter_all(stands)
  let _first = lists(events:, left: players, found: [])
  let logged = capture_log()
  let sampling = start_sampling(world.settings)
  let killed_ms = runtime.monotonic_ms()
  process.kill(service_pid(world.settings))
  let listed = lists(events:, left: players, found: [])
  process.sleep(2000)
  let sampled = stop_sampling(sampling)
  let after = list.map(listed, fn(one) { one.0 - killed_ms })
  report_lists(
    world:,
    timed: "from the kill to a list, ms",
    waits: after,
    listed:,
    settle:,
    sampled:,
    conditions: restart_conditions(after, unsettled: unsettled(logged)),
  )
}

/// Prints and judges a case that waits for every player's list: the waits, which `timed`
/// names, the service's samples and the conditions.
fn report_lists(
  world world: World,
  timed timed: String,
  waits waits: List(Int),
  listed listed: List(#(Int, Int, Int)),
  settle settle: Int,
  sampled sampled: Sampled,
  conditions conditions: List(Condition),
) -> Nil {
  report_counts(world)
  report_times(timed, waits)
  report_service(settle:, sampled:)
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.ChannelListsSent,
          count: complete(listed),
          minimum: players,
        ),
      ],
      conditions:,
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}

/// Every line the node logs from here on, sent to the subject this gives.
fn capture_log() -> Subject(#(String, String, List(#(String, String)))) {
  let logged = process.new_subject()
  let _capture = log_capture.start_all(into: logged)
  logged
}

/// The service's warnings of a settle with no certain answer among the captured lines.
fn unsettled(
  logged: Subject(#(String, String, List(#(String, String)))),
) -> Int {
  load_queue.drain(logged, [])
  |> list.count(fn(line) {
    string.contains(line.1, channels_rule.settle_failed)
  })
}

/// What the driver of the `held` window does at one time of it.
type Action {
  Request(player: Int, request: channel_rule.Request)
  SayInRoom
  Hold
}

/// Every player in, then the window of requests, with the full channel's three and the lock.
fn stalled(world: World) -> Nil {
  let settle = settle_ms(world)
  let events = process.new_subject()
  let stands = stand_ins(world:, events:)
  enter_all(stands)
  let _first = lists(events:, left: players, found: [])
  process.sleep(3000)
  let _before = load_queue.drain(events, [])
  let service = service_pid(world.settings)
  let sampling = start_sampling(world.settings)
  let released = process.new_subject()
  let sampled_from_ms = runtime.monotonic_ms()
  let #(line_ms, kick_ms) =
    play(
      world:,
      stands:,
      released:,
      actions: actions(world),
      begin_ms: sampled_from_ms,
    )
  process.sleep(int.max(
    0,
    sampled_from_ms + window_ms + drain_ms - runtime.monotonic_ms(),
  ))
  let sampled = stop_sampling(sampling)
  let released_ms =
    load_wait_lock.expect(
      process.receive(released, within: drain_ms),
      "the lock was let go",
    )
  let ended = process.named(world.settings.channels) != Ok(service)
  let heard = load_queue.drain(events, [])
  let answers =
    list.filter_map(heard, fn(event) {
      case event {
        Answered(outcome:, waited_ms:) -> Ok(#(outcome, waited_ms))
        _ -> Error(Nil)
      }
    })
  let carried =
    list.filter_map(answers, fn(answer) {
      case answer.0 {
        channels_rule.Changed
        | channels_rule.Members(..)
        | channels_rule.Left(..) -> Ok(answer.1)
        channels_rule.ChangeRefused(..)
        | channels_rule.NotRun
        | channels_rule.Uncertain
        | channels_rule.Unhandled
        | channels_rule.Joined(..)
        | channels_rule.JoinRefused(..) -> Error(Nil)
      }
    })
  let refused =
    list.filter_map(answers, fn(answer) {
      case answer.0 {
        channels_rule.NotRun -> Ok(answer.1)
        _ -> Error(Nil)
      }
    })
  let changed =
    list.count(answers, fn(answer) { answer.0 == channels_rule.Changed })
  let change_refusals =
    list.count(answers, fn(answer) {
      case answer.0 {
        channels_rule.ChangeRefused(..) -> True
        _ -> False
      }
    })
  let room_lists =
    list.filter_map(answers, fn(answer) {
      case answer.0 {
        channels_rule.Members(channel_id:, members:, ..)
          if channel_id == world.room
        -> Ok(list.length(members))
        _ -> Error(Nil)
      }
    })
  let lines_heard =
    list.filter_map(heard, fn(event) {
      case event {
        Heard(at_ms:) -> Ok(at_ms - line_ms)
        _ -> Error(Nil)
      }
    })
  let notices =
    list.filter_map(heard, fn(event) {
      case event {
        Noticed(channel_id:, at_ms:) if channel_id == world.room ->
          Ok(at_ms - kick_ms)
        _ -> Error(Nil)
      }
    })
  report_counts(world)
  report_times("a request, ms", list.map(answers, fn(answer) { answer.1 }))
  io.println(
    int.to_string(list.length(carried))
    <> " carried out, "
    <> int.to_string(list.length(refused))
    <> " not run, "
    <> int.to_string(
      list.length(answers)
      - list.length(carried)
      - list.length(refused)
      - change_refusals,
    )
    <> " of unknown end",
  )
  report_times("the full channel's line, ms", lines_heard)
  report_times("the full channel's notice of a kick, ms", notices)
  report_service(settle:, sampled:)
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.ChannelRequestsAnswered,
          count: list.length(answers),
          minimum: requests_per_second * window_ms / 1000 * 9 / 10,
        ),
        Judged(
          event: load_judged.RoomDeliveries,
          count: list.length(lines_heard) + list.length(notices),
          minimum: 2 * players,
        ),
      ],
      conditions: list.flatten([
        [
          load_judged.processes_found_in_every_sample(
            kind: sampled.mailboxes.kind,
            fewest: fewest_found(sampled),
            needed: 1,
          ),
        ],
        held_conditions(
          carried_ms: carried,
          refused_ms: refused,
          changed:,
          change_refusals:,
          ended:,
          series: load_queue.queued_series(mailboxes: sampled.mailboxes),
          released_ms: released_ms - sampled_from_ms,
        ),
        room_conditions(lines_heard, kick_ms: notices, listed: room_lists),
      ]),
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}

/// What the window does, as `#(ms into it, action)`: a change by a channel's owner and a list
/// by a member in turn, at the rate, with the full channel's three and the lock among them.
fn actions(world: World) -> List(#(Int, Action)) {
  let every_ms = 1000 / requests_per_second
  let asked =
    list.map(
      load_group_news.count(from: 0, to: window_ms / every_ms - 1),
      fn(n) {
        let half = n / 2
        let action = case n % 2 {
          0 -> change(world, half)
          _ -> members(world, half)
        }
        #(n * every_ms, action)
      },
    )
  let room_owner = 1
  let full = [
    #(line_at_ms, SayInRoom),
    #(
      kick_at_ms,
      Request(
        player: room_owner,
        request: channel_rule.Kick(
          channel_type: channel_rule.custom_channel_type,
          channel_id: world.room,
          name: pad_characters.name(2),
        ),
      ),
    ),
    #(
      members_at_ms,
      Request(
        player: room_owner,
        request: channel_rule.ListMembers(
          channel_type: channel_rule.custom_channel_type,
          channel_id: world.room,
        ),
      ),
    ),
    #(hold_at_ms, Hold),
  ]
  list.append(asked, full)
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The `n`th change: the owner of a channel makes its second member a moderator or silences it,
/// and takes it back the next time round.
fn change(world: World, n: Int) -> Action {
  let blocks = players / small_members
  let block = n % blocks
  let owner = block * small_members + 1
  let channel_id = small_channel(world, block, 0)
  let name = pad_characters.name(owner + 1)
  let round = n / blocks
  let on = round % 4 < 2
  let request = case round % 2 {
    0 ->
      channel_rule.SetModerator(
        channel_type: channel_rule.custom_channel_type,
        channel_id:,
        name:,
        on:,
      )
    _ ->
      channel_rule.SetMute(
        channel_type: channel_rule.custom_channel_type,
        channel_id:,
        name:,
        on:,
      )
  }
  Request(player: owner, request:)
}

/// The `n`th list: a player asks for the members of one of its channels.
fn members(world: World, n: Int) -> Action {
  // A step prime to the players, so no player is asked for twice in a row.
  let player = { n * 7 } % players + 1
  let block = { player - 1 } / small_members
  let channel_id = small_channel(world, block, n % { channels_each - 1 })
  Request(
    player:,
    request: channel_rule.ListMembers(
      channel_type: channel_rule.custom_channel_type,
      channel_id:,
    ),
  )
}

fn small_channel(world: World, block: Int, place: Int) -> Int {
  load_wait_lock.expect(
    dict.get(world.small, block * { channels_each - 1 } + place),
    "the channel was seeded",
  )
}

/// Carries out the actions at their times, and gives when the full channel's line and its kick
/// were sent. The window's one kick is the full channel's.
fn play(
  world world: World,
  stands stands: Dict(Int, Subject(Command)),
  released released: Subject(Int),
  actions actions: List(#(Int, Action)),
  begin_ms begin_ms: Int,
) -> #(Int, Int) {
  use sent, #(at_ms, action) <- list.fold(actions, #(0, 0))
  process.sleep(int.max(0, begin_ms + at_ms - runtime.monotonic_ms()))
  let now = runtime.monotonic_ms()
  case action {
    SayInRoom -> {
      say(world)
      #(now, sent.1)
    }
    Hold -> {
      hold_writes(world.pool, released)
      sent
    }
    Request(player:, request:) -> {
      tell(stands, player, Ask(request:))
      case request {
        channel_rule.Kick(..) -> #(sent.0, now)
        _ -> sent
      }
    }
  }
}

/// One line on the full channel, as its owner's connection tells the channel's group.
fn say(world: World) -> Nil {
  let speaker =
    chat_tell.Speaker(
      realm_id: 1,
      character_id: load_wait_lock.expect(list.first(world.ids), "a player"),
      name: pad_characters.name(1),
      faction_id: 166,
      unit_id: 1,
      map: MapId(world_id: 1387, instance: 0),
      incarnation: 1,
      presence: friendship_presence.Available,
    )
  let line =
    chat_tell.Line(
      channel_type: chat_channel.Custom,
      channel_id: world.room,
      text: bit_stream.utf16_units("To everyone on the channel"),
      formats: [],
    )
  load_wait_lock.expect(
    registry.deliver_group(
      registry: world.settings.registry,
      address: step.CustomChannel(world.room),
      message: exchange.SentByChat(chat_tell.RealmLine(speaker:, line:)),
    ),
    "the full channel's group has members",
  )
}

/// Holds the row every write and settle of the channels service takes for `hold_ms`, in one
/// statement, which the pool gives the time a transaction would not get, and tells `released`
/// when it ended. The row is locked in a materialized query of its own, so that the sleep
/// follows the lock, and the sleep's result is read as text, which the driver can decode.
fn hold_writes(pool: pog.Connection, released: Subject(Int)) -> Nil {
  let _holder =
    process.spawn(fn() {
      let _rows =
        load_wait_lock.expect(
          pog.query(
            "with held as materialized (select epoch from \"character\".service_writer where service = 'channels' for update) select epoch, pg_sleep($1)::text from held",
          )
            |> pog.parameter(pog.float(int.to_float(hold_ms / 1000)))
            |> pog.timeout(2 * hold_ms)
            |> pog.execute(pool),
          "the writes were held",
        )
      process.send(released, runtime.monotonic_ms())
    })
  Nil
}

/// A /who with no term, which every row's zone matches, read from the table and answered as a
/// connection does it.
fn who_reads(settings settings: server.Settings, tables tables: Tables) -> Nil {
  start_tree(
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(who_table.supervised(settings.who.table)),
  )
  let rows = list.map(load_group_news.count(from: 1, to: players), who_row)
  list.each(rows, fn(row) {
    load_wait_lock.expect(
      who_table.apply(
        name: settings.who.table,
        from: process.self(),
        change: who_index.Put(row: who_index.WhoRow(
          character_id: row.character_id,
          connection: ConnectionId(row.character_id),
          player: row,
          hides: who_index.hides_nobody(),
          account_id: row.account_id,
        )),
      ),
      "the who table took a row",
    )
  })
  let held = table_rows(settings.who.table, runtime.monotonic_ms() + lists_ms)
  let asker = who_row(1)
  let request = WhoRequest(terms: [], group_values: [])
  let read = fn() {
    read_who(table: settings.who.table, tables:, asker:, request:)
  }
  let finder =
    load_queue.registered(kind: "who table", name: settings.who.table)
  let sampler = load_queue.start_mailboxes(finder:, read_cap: 0)
  let cpu_before = cpu_ms()
  let in_turn =
    list.map(load_group_news.count(from: 1, to: who_reads_in_turn), fn(_) {
      read()
    })
  let cpu_us = { cpu_ms() - cpu_before } * 1000 / who_reads_in_turn
  let begin_ms = runtime.monotonic_ms()
  let paced =
    list.map(
      load_group_news.count(
        from: 0,
        to: who_per_second * who_window_ms / 1000 - 1,
      ),
      fn(n) {
        process.sleep(int.max(
          0,
          begin_ms + n * 1000 / who_per_second - runtime.monotonic_ms(),
        ))
        read()
      },
    )
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  let reads = list.append(in_turn, paced)
  let times = list.map(reads, fn(one) { one.0 })
  let sizes = list.map(reads, fn(one) { one.1 })
  io.println(
    int.to_string(players)
    <> " players, no channel, "
    <> int.to_string(held)
    <> " rows in the who table",
  )
  report_times("one after another, a read and its answer, microseconds", {
    list.map(in_turn, fn(one) { one.0 })
  })
  report_times("at the rate, a read and its answer, microseconds", {
    list.map(paced, fn(one) { one.0 })
  })
  let found =
    who_table.select(
      settings.who.table,
      asker.character_id,
      who.conditions(tables:, asker:, request:),
    )
  io.println(
    int.to_string(words(found))
    <> " words copied and "
    <> int.to_string(cpu_us)
    <> " microseconds of CPU for each answer; the table holds "
    <> megabytes(table_bytes(settings.who.table))
    <> " MB; longest mailbox "
    <> int.to_string(load_queue.ages(mailboxes: sampled).longest_queue)
    <> " messages",
  )
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.WhoAnswers,
          count: list.length(reads),
          minimum: who_per_second * who_window_ms / 1000,
        ),
      ],
      conditions: who_conditions(times, rows: sizes),
    )
  list.each(verdict.lines, io.println)
  list.each([0, 100], account_rounds(
    table: settings.who.table,
    rows:,
    ignoring: _,
  ))
  load_judged.require(verdict: verdict)
}

/// The rounds of an account that has as many account friends as it may, all in the world: the
/// read of their rows by account and the status rule's step on it, with nothing changed since
/// the round before. Each friend's row ignores `ignoring` other characters, none of them the
/// asker, which the read copies with the row. Printed, and judged by no condition.
fn account_rounds(
  table table: Name(who_table.Command(who.WhoPlayer)),
  rows rows: List(who.WhoPlayer),
  ignoring ignoring: Int,
) -> Nil {
  let friends = rows |> list.drop(1) |> list.take(account_friends.friend_limit)
  let ignored =
    int.range(from: 0, to: ignoring, with: dict.new(), run: fn(ignored, n) {
      dict.insert(ignored, players + 1 + n, Nil)
    })
  list.each(friends, fn(friend) {
    load_wait_lock.expect(
      who_table.apply(
        name: table,
        from: process.self(),
        change: who_index.Put(row: who_index.WhoRow(
          character_id: friend.character_id,
          connection: ConnectionId(friend.character_id),
          player: friend,
          hides: who_index.Hides(invisible: False, ignored:),
          account_id: friend.account_id,
        )),
      ),
      "the who table took a row",
    )
  })
  await_ignoring(table, ignoring, runtime.monotonic_ms() + lists_ms)
  let account_ids = list.map(friends, fn(friend) { friend.account_id })
  let #(status, _) =
    account_status.listed(
      state: account_status.new(),
      friends: list.map(friends, fn(friend) {
        store.AccountFriend(
          friendship_id: friend.account_id,
          account_id: store.AccountId(friend.account_id),
          name: friend.name,
          public_note: "",
          last_played_unix_ms: None,
          private_note: "",
        )
      }),
    )
  let round = fn(status) {
    let found =
      who_table.look_up_accounts(table, 1, account_ids)
      |> result.replace_error(Nil)
    account_status.round(state: status, found:, now_ms: 0, realm_id: 1)
  }
  // The first round tells every friend online.
  let #(status, _) = round(status)
  let times =
    list.map(load_group_news.count(from: 1, to: who_reads_in_turn), fn(_) {
      let started = load_sample.microseconds()
      let #(_, effects) = round(status)
      let took = load_sample.microseconds() - started
      case effects {
        [] -> took
        [_, ..] -> panic as "a round with no change sends nothing"
      }
    })
  report_times(
    "a round of "
      <> int.to_string(list.length(friends))
      <> " account friends, each ignoring "
      <> int.to_string(ignoring)
      <> ", microseconds",
    times,
  )
}

/// Waits until the rows of the account friends ignore `ignoring` characters each.
fn await_ignoring(
  name: Name(who_table.Command(who.WhoPlayer)),
  ignoring: Int,
  until_ms: Int,
) -> Nil {
  let held =
    load_wait_lock.expect(who_table.read_all(name), "the who table is there")
  let changed =
    list.count(held, fn(row) { dict.size(row.hides.ignored) == ignoring })
  case
    changed >= account_friends.friend_limit || runtime.monotonic_ms() > until_ms
  {
    True -> Nil
    False -> {
      process.sleep(50)
      await_ignoring(name, ignoring, until_ms)
    }
  }
}

/// The rows in the table, once each the driver sent is there. The table is read itself: its
/// `rows` waits for a writer to end, and the driver is the writer.
fn table_rows(
  name: Name(who_table.Command(who.WhoPlayer)),
  until_ms: Int,
) -> Int {
  let held =
    load_wait_lock.expect(who_table.read_all(name), "the who table is there")
  let held = list.length(held)
  case held >= players || runtime.monotonic_ms() > until_ms {
    True -> held
    False -> {
      process.sleep(50)
      table_rows(name, until_ms)
    }
  }
}

fn who_row(number: Int) -> who.WhoPlayer {
  who.WhoPlayer(
    character_id: number,
    name: pad_characters.name(number),
    realm_name: "Genesis",
    guild_name: Some("Load Guild"),
    level: 1 + number % 50,
    race_id: 3,
    class_id: 1,
    sex: number % 2,
    faction_id: 166,
    path: number % 4,
    world_zone_id: who_zone,
    account_id: number,
    nickname: "",
    public_note: "",
    presence: friendship_presence.Available,
  )
}

/// One read of the table and its answer, as `#(microseconds, rows answered)`.
fn read_who(
  table table: Name(who_table.Command(who.WhoPlayer)),
  tables tables: Tables,
  asker asker: who.WhoPlayer,
  request request: WhoRequest,
) -> #(Int, Int) {
  let started = load_sample.microseconds()
  let found =
    who_table.select(
      table,
      asker.character_id,
      who.conditions(tables:, asker:, request:),
    )
    |> result.replace_error(Nil)
  let #(_state, effects) =
    who_list.found(state: who_list.new(), tables:, asker:, request:, found:)
  let took = load_sample.microseconds() - started
  let frame = case effects {
    [who_list.Send(frame)] -> frame
    _ -> panic as "a read is answered with one frame"
  }
  let response =
    load_wait_lock.expect(who_response.decode(frame.body), "the answer decodes")
  #(took, list.length(response.entries))
}

// The server, its rows and the stand-ins.

fn start_tree(builder: supervisor.Builder) -> Nil {
  let _tree =
    load_wait_lock.expect(
      supervisor.start(builder),
      "the server's part started",
    )
  Nil
}

/// The registry, the store and the channels service as the server's tree starts them, over a
/// database seeded with the players and their channels.
fn seeded(settings: server.Settings) -> World {
  let driver =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the driver's pool started",
    )
  let pool = driver.data
  seed(pool)
  start_tree(
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(pog.supervised(settings.pool))
    |> supervisor.add(worker.supervised(
      name: settings.store,
      pool: pog.named_connection(settings.pool.pool_name),
    ))
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.channels(settings)),
  )
  let ids =
    rows(
      pool,
      "select character_id from \"character\".\"character\" order by character_id",
      decode.at([0], decode.int),
    )
  let channels =
    rows(
      pool,
      "select channel_id, name from \"character\".character_chat_channel",
      {
        use channel_id <- decode.field(0, decode.int)
        use name <- decode.field(1, decode.string)
        decode.success(#(channel_id, name))
      },
    )
  let room =
    load_wait_lock.expect(
      list.find(channels, fn(channel) { channel.1 == "Everyone" }),
      "the channel of everyone was seeded",
    )
  let small =
    list.filter_map(channels, fn(channel) {
      case string.split(channel.1, " ") {
        ["Load", number] ->
          case int.parse(number) {
            Ok(number) -> Ok(#(number, channel.0))
            Error(Nil) -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
    |> dict.from_list
  World(settings:, pool:, ids:, room: room.0, small:)
}

/// One account, the players as its characters, named by `pad_characters.name`, each in the
/// channel of everyone and in the 19 channels of its hundred. Player 1 owns the first.
fn seed(pool: pog.Connection) -> Nil {
  let #(_game_account_id, insert) =
    add_account.new_account(
      login_name: "load-channels",
      password: "load-channels",
    )
  let inserted =
    load_wait_lock.expect(
      insert(pool),
      "the database took the account (the run needs a database with no rows)",
    )
  let account =
    load_wait_lock.expect(list.first(inserted.rows), "the account has an id")
  let blocks = players / small_members
  let small = channels_each - 1
  run(
    pool,
    pad_characters.insert_statement(
      account_id: account.account_id,
      count: players,
    ),
  )
  run(
    pool,
    "insert into \"character\".character_chat_channel (name) select 'Load ' || n from generate_series(0, "
      <> int.to_string(blocks * small - 1)
      <> ") as n union all select 'Everyone'",
  )
  run(
    pool,
    "insert into \"character\".character_chat_member (channel_id, character_id, is_owner, slot) select channel.channel_id, member.character_id, (member.number - 1) % "
      <> int.to_string(small_members)
      <> " = 0, place + 1 from (select character_id, (row_number() over (order by character_id))::int as number from \"character\".\"character\") as member cross join generate_series(0, "
      <> int.to_string(small - 1)
      <> ") as place join \"character\".character_chat_channel as channel on channel.name = 'Load ' || ((member.number - 1) / "
      <> int.to_string(small_members)
      <> " * "
      <> int.to_string(small)
      <> " + place)",
  )
  run(
    pool,
    "insert into \"character\".character_chat_member (channel_id, character_id, is_owner, slot) select channel.channel_id, character.character_id, row_number() over (order by character.character_id) = 1, "
      <> int.to_string(channels_each)
      <> " from \"character\".\"character\" join \"character\".character_chat_channel as channel on channel.name = 'Everyone'",
  )
  run(pool, "analyze")
}

fn run(pool: pog.Connection, sql: String) -> Nil {
  let _returned =
    load_wait_lock.expect(
      pog.query(sql) |> pog.timeout(60_000) |> pog.execute(pool),
      "the statement ran",
    )
  Nil
}

fn rows(
  pool: pog.Connection,
  sql: String,
  decoder: decode.Decoder(a),
) -> List(a) {
  let returned =
    load_wait_lock.expect(
      pog.query(sql) |> pog.returning(decoder) |> pog.execute(pool),
      "the rows were read",
    )
  returned.rows
}

/// How long the store takes to settle every player at once. It raises the writer epoch, which
/// the service holds none of before the first entry.
fn settle_ms(world: World) -> Int {
  let reply = process.new_subject()
  let started = runtime.monotonic_ms()
  let _sent =
    load_wait_lock.expect(
      worker.ask(
        store: world.settings.store,
        request: store.Chat(
          request: store.SettleChatChannels(
            character_ids: list.map(world.ids, store.character_id),
            channel_ids: [],
          ),
        ),
        deadline: deadline.ending_within(within_ms: lists_ms, now_ms: started),
        reply: fn(answer) { process.send(reply, answer) },
      ),
      "the store took the settle",
    )
  let answer =
    load_wait_lock.expect(
      process.receive(reply, within: lists_ms),
      "the store answered the settle",
    )
  let took = runtime.monotonic_ms() - started
  let memberships = case answer {
    store.ForChat(store.ChatSettled(memberships:, ..)) -> memberships
    _ -> panic as "the players were settled"
  }
  assert list.length(memberships) == players * channels_each
    as "each player has its 20 channels"
  took
}

fn service_pid(settings: server.Settings) -> Pid {
  load_wait_lock.expect(
    process.named(settings.channels),
    "the channels service is running",
  )
}

/// A stand-in for each player, each a member of the registry, by its number.
fn stand_ins(
  world world: World,
  events events: Subject(Event),
) -> Dict(Int, Subject(Command)) {
  // A process is given a copy of all its closure holds, so not the world.
  let settings = world.settings
  list.index_map(world.ids, fn(id, index) {
    let number = index + 1
    let player =
      custom_channels.Player(
        connection: ConnectionId(number),
        character_id: store.character_id(id),
        name: pad_characters.name(number),
      )
    let _stand = process.spawn(fn() { start_stand(settings, player, events) })
    Nil
  })
  |> list.length
  |> ready(events:, left: _, found: dict.new())
}

fn ready(
  events events: Subject(Event),
  left left: Int,
  found found: Dict(Int, Subject(Command)),
) -> Dict(Int, Subject(Command)) {
  use <- bool.guard(when: left == 0, return: found)
  case
    load_wait_lock.expect(
      process.receive(events, within: lists_ms),
      "a stand-in started",
    )
  {
    Ready(number:, commands:) ->
      ready(
        events:,
        left: left - 1,
        found: dict.insert(found, number, commands),
      )
    _ -> ready(events:, left:, found:)
  }
}

fn tell(
  stands: Dict(Int, Subject(Command)),
  number: Int,
  command: Command,
) -> Nil {
  process.send(
    load_wait_lock.expect(dict.get(stands, number), "a stand-in"),
    command,
  )
}

/// Every player enters, at the storm's rate.
fn enter_all(stands: Dict(Int, Subject(Command))) -> Nil {
  let begin_ms = runtime.monotonic_ms()
  list.each(load_group_news.count(from: 1, to: players), fn(number) {
    process.sleep(int.max(
      0,
      begin_ms
        + { number - 1 }
        * 1000
        / storm_per_second
        - runtime.monotonic_ms(),
    ))
    tell(stands, number, EnterWorld)
  })
}

/// The lists the players read, as `#(when, how long after its entry, channels)`, until `left`
/// are in or `lists_ms` brought none.
fn lists(
  events events: Subject(Event),
  left left: Int,
  found found: List(#(Int, Int, Int)),
) -> List(#(Int, Int, Int)) {
  use <- bool.guard(when: left == 0, return: found)
  case process.receive(events, within: lists_ms) {
    Ok(Listed(at_ms:, waited_ms:, channels:)) ->
      lists(events:, left: left - 1, found: [
        #(at_ms, waited_ms, channels),
        ..found
      ])
    Ok(_) -> lists(events:, left:, found:)
    Error(Nil) -> found
  }
}

/// The lists that held every channel.
fn complete(listed: List(#(Int, Int, Int))) -> Int {
  list.count(listed, fn(one) { one.2 == channels_each })
}

fn start_stand(
  settings: server.Settings,
  player: custom_channels.Player,
  events: Subject(Event),
) -> Nil {
  registry.join(registry: settings.registry, connection: player.connection)
  let commands = process.new_subject()
  let ConnectionId(number) = player.connection
  process.send(events, Ready(number:, commands:))
  let selector =
    registry.select_delivered(
      registry: settings.registry,
      selector: process.new_selector(),
      mapping: FromServer,
    )
    |> process.select_map(commands, Told)
    |> process.select_monitors(ServiceDown)
  stand(
    Stand(
      player:,
      feature: custom_channels.new(),
      entered_ms: 0,
      sent: dict.new(),
      watch: None,
      settings:,
      commands:,
      events:,
    ),
    selector,
  )
}

fn stand(one: Stand, selector: process.Selector(Mail)) -> Nil {
  let one = case process.selector_receive_forever(selector) {
    Told(EnterWorld) -> {
      let #(feature, effects) =
        custom_channels.entered(state: one.feature, player: one.player)
      let #(feature, ready) = custom_channels.terrain_ready(state: feature)
      carried(
        Stand(..one, feature:, entered_ms: runtime.monotonic_ms()),
        list.append(effects, ready),
      )
    }
    Told(Ask(request:)) -> {
      let now_ms = runtime.monotonic_ms()
      let #(feature, effects) =
        custom_channels.asked(
          state: one.feature,
          player: one.player,
          request:,
          now_ms:,
        )
      let sent = case feature.next_request > one.feature.next_request {
        True -> dict.insert(one.sent, feature.next_request, now_ms)
        False -> one.sent
      }
      carried(Stand(..one, feature:, sent:), effects)
    }
    Told(RetryDue) -> {
      let #(feature, effects) =
        custom_channels.retry_due(state: one.feature, player: one.player)
      carried(Stand(..one, feature:), effects)
    }
    Told(WatchFailed) | ServiceDown(_) -> watch_ended(one)
    FromServer(exchange.SentByChannels(addressed:)) -> {
      noted(one, addressed)
      let #(feature, effects) =
        custom_channels.delivered(
          state: one.feature,
          player: one.player,
          addressed:,
        )
      carried(Stand(..one, feature:), effects)
    }
    FromServer(exchange.SentByChat(chat_tell.RealmLine(..))) -> {
      process.send(one.events, Heard(runtime.monotonic_ms()))
      one
    }
    FromServer(_) -> one
  }
  stand(one, selector)
}

/// Tells the driver what the delivery is to it.
fn noted(one: Stand, addressed: channels_rule.Addressed) -> Nil {
  let at_ms = runtime.monotonic_ms()
  case addressed {
    channels_rule.ToEntry(delivery: channels_rule.FullList(channels:), ..) ->
      process.send(
        one.events,
        Listed(
          at_ms:,
          waited_ms: at_ms - one.entered_ms,
          channels: list.length(channels),
        ),
      )
    channels_rule.ToEntry(delivery: channels_rule.Done(number:, outcome:), ..) ->
      case dict.get(one.sent, number) {
        Ok(sent_ms) ->
          process.send(
            one.events,
            Answered(outcome:, waited_ms: at_ms - sent_ms),
          )
        Error(Nil) -> Nil
      }
    channels_rule.ToEntry(delivery: channels_rule.Flags(..), ..)
    | channels_rule.ToEntry(delivery: channels_rule.Kicked(..), ..) -> Nil
    channels_rule.ToMembers(channel_id:, ..) ->
      process.send(one.events, Noticed(channel_id:, at_ms:))
  }
}

fn watch_ended(one: Stand) -> Stand {
  case
    custom_channels.watch_ended(
      state: one.feature,
      player: one.player,
      watch: custom_channels.service_watch,
      end: step.Crashed,
    )
  {
    Ok(#(feature, effects)) -> carried(Stand(..one, feature:), effects)
    Error(Nil) -> one
  }
}

/// Carries out what the feature decided, as a connection does, but for what it writes to its
/// client and logs.
fn carried(one: Stand, effects: List(custom_channels.Effect)) -> Stand {
  list.fold(effects, one, fn(one, effect) {
    case effect {
      custom_channels.Send(_) | custom_channels.Log(..) -> one
      custom_channels.Shell(effect) -> shell(one, effect)
    }
  })
}

fn shell(one: Stand, effect: custom_channels.ShellEffect) -> Stand {
  let registry = one.settings.registry
  case effect {
    custom_channels.Watch(..) ->
      case process.named(one.settings.channels) {
        Ok(pid) -> Stand(..one, watch: Some(process.monitor(pid)))
        Error(Nil) -> {
          process.send(one.commands, WatchFailed)
          one
        }
      }
    custom_channels.Unwatch(..) -> {
      case one.watch {
        Some(monitor) -> process.demonitor_process(monitor)
        None -> Nil
      }
      Stand(..one, watch: None)
    }
    custom_channels.TellChannels(message:, ..) -> {
      // A tell that finds no service is dropped, as a connection's is.
      let _sent =
        service.send_by_name(
          name: one.settings.channels,
          message: TellCall(message:),
        )
      one
    }
    custom_channels.JoinGroup(channel_id:) -> {
      registry.join_group(registry:, address: step.CustomChannel(channel_id))
      one
    }
    custom_channels.LeaveGroup(channel_id:) -> {
      registry.leave_group(registry:, address: step.CustomChannel(channel_id))
      one
    }
    custom_channels.StartsRetry(after_ms:) -> {
      let _timer = process.send_after(one.commands, after_ms, RetryDue)
      one
    }
    custom_channels.CancelsRetry -> one
  }
}

// The samples and the report.

type Sampling {
  Sampling(
    finder: load_queue.Finder,
    sampler: load_queue.Sampler,
    stop: Subject(Subject(Int)),
  )
}

/// Samples the service's mailbox every 10 ms and its memory every 100 ms.
fn start_sampling(settings: server.Settings) -> Sampling {
  let finder =
    load_queue.registered(kind: "channels service", name: settings.channels)
  let sampler = load_queue.start_mailboxes(finder:, read_cap: 0)
  let started = process.new_subject()
  let _memory =
    process.spawn(fn() {
      let stop = process.new_subject()
      process.send(started, stop)
      remember(settings.channels, stop, 0)
    })
  let stop = process.receive_forever(started)
  Sampling(finder:, sampler:, stop:)
}

fn remember(
  name: Name(message),
  stop: Subject(Subject(Int)),
  most: Int,
) -> Nil {
  let held = case process.named(name) {
    Ok(pid) -> process_bytes(pid)
    Error(Nil) -> 0
  }
  let most = int.max(most, held)
  case process.receive(stop, within: 100) {
    Ok(reply) -> process.send(reply, most)
    Error(Nil) -> remember(name, stop, most)
  }
}

fn stop_sampling(sampling: Sampling) -> Sampled {
  let bytes = process.call(sampling.stop, drain_ms, fn(reply) { reply })
  Sampled(
    mailboxes: load_queue.stop_mailboxes(
      finder: sampling.finder,
      sampler: sampling.sampler,
    ),
    bytes:,
  )
}

/// The fewest processes a sample of the service found.
fn fewest_found(sampled: Sampled) -> Int {
  load_queue.ages(mailboxes: sampled.mailboxes).fewest_found
}

fn report_counts(world: World) -> Nil {
  io.println(
    int.to_string(list.length(world.ids))
    <> " players, "
    <> int.to_string(dict.size(world.small) + 1)
    <> " channels, "
    <> int.to_string(players * channels_each)
    <> " rows",
  )
}

fn report_times(what: String, times: List(Int)) -> Nil {
  io.println(
    what
    <> ": "
    <> int.to_string(list.length(times))
    <> " measured; 50th percentile "
    <> int.to_string(load_step.percentile(values: times, percent: 50))
    <> ", 99th "
    <> int.to_string(load_step.percentile(values: times, percent: 99))
    <> ", longest "
    <> int.to_string(longest(times)),
  )
}

fn report_service(settle settle: Int, sampled sampled: Sampled) -> Nil {
  io.println(
    "one settle of every player by itself: "
    <> int.to_string(settle)
    <> " ms; the service's longest mailbox "
    <> int.to_string(
      load_queue.ages(mailboxes: sampled.mailboxes).longest_queue,
    )
    <> " messages; its memory at most "
    <> megabytes(sampled.bytes)
    <> " MB",
  )
}

fn megabytes(bytes: Int) -> String {
  int.to_string(bytes / 1_000_000)
  <> "."
  <> int.to_string(bytes % 1_000_000 / 100_000)
}

@external(erlang, "load_health_pair_ffi", "cpu_ms")
fn cpu_ms() -> Int

/// The words a copy of the term takes on a heap: what a read of a table copies to its caller.
@external(erlang, "erts_debug", "flat_size")
fn words(term: a) -> Int

/// The bytes a process holds, 0 for one that is gone.
@external(erlang, "load_walk_ffi", "memory")
fn process_bytes(pid: Pid) -> Int

@external(erlang, "load_channels_ffi", "table_bytes")
fn table_bytes(name: Name(a)) -> Int
