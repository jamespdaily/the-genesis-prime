//// The guilds service under 500 members in 10 guilds (the numbers are this project's guess):
//// its restart, a steady rate of changes and roster requests, and the same rate while its
//// store asks are held.
////
//// ```
//// gleam run -m load/load_guilds -- restart        the accounts are `load-0` up to `load-499`
//// gleam run -m load/load_guilds -- rate
//// gleam run -m load/load_guilds -- held 500       the accounts start at `load-500`
//// ```
////
//// The environment and the two nodes are `load/load_run`'s.
////
//// ```
////  this node (the client)                          peer node (the server)
////   500 players, each reading its socket ── TCP ──▶  connections ──▶ guilds service ──▶ store
////   one driver: what to ask next                     a sampler counts its mailbox every 10 ms
//// ```
////
//// Every run first enters the players, writes the guilds to the database and kills the service,
//// so each connection enters again and is sent its guild.
////
//// - `restart`: every player is sent its guild within `restart_limit_ms` of the kill.
//// - `rate`: `requests_per_second` for `window_ms`, half roster requests and half changes (a
////   member leaves, its leader invites it again, it accepts). None is refused, the 99th
////   percentile of the answers is under `latency_limit_ms` and the service's mailbox never
////   holds over `mailbox_bound`.
//// - `held`: the same rate, and halfway through a lock holds the store asks of two changes, one
////   after the other, for `hold_ms`: one held ask ends before a request behind it is too old. A
////   request that waited past `age_limit_ms` is refused, and the mailbox is under
////   `mailbox_recovered` within `recovered_within_ms` of the release.

import argv
import bots/game_client.{type Game}
import bots/guild_bot
import bots/login_client.{type Ports}
import genesis_prime
import genesis_prime/character/guild/founding
import genesis_prime/data/message/guild_invite
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/message/guild_roster
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/sql
import genesis_prime/root/server.{type Settings}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import load/load_judged.{type Condition, Condition, Judged}
import load/load_player.{type Account}
import load/load_queue
import load/load_run
import load/load_step
import load/load_wait_lock
import pog

const guilds = 10

const members_per_guild = 50

const requests_per_second = 20

const window_ms = 60_000

const restart_limit_ms = 10_000

const latency_limit_ms = 1000

/// The most messages the service's mailbox may hold.
const mailbox_bound = 100

/// The age at which the service refuses a request (`guilds_rule.rule`).
const age_limit_ms = 5000

/// The first held ask ends at the store's limit, about 4500 ms; the second is held to the release.
/// The pool ends a transaction 5000 ms after its checkout, so two locks make the hold: the
/// second leaver's is taken `second_lock_ms` into it, the first leaver's let go at
/// `first_unlock_ms`.
const hold_ms = 8000

const second_lock_ms = 4000

const first_unlock_ms = 4700

/// What the mailbox is back under after a hold, and within how long of the release.
const mailbox_recovered = 10

const recovered_within_ms = 5000

/// The most a player waits between two looks at its socket, in milliseconds.
const look_ms = 10

/// The longest the players' entries into the world may take, in milliseconds.
const enter_ms = 120_000

/// How long after the last request its answer is still waited for, in milliseconds.
const drain_ms = 10_000

/// What the run judges.
type Row {
  Restart
  Rate
  Held
}

/// A player in the world, which takes what it is to send on `commands`.
type Entry {
  Ready(
    player: Int,
    commands: Subject(fn(Game) -> Nil),
    character_id: Int,
    name: String,
  )
}

/// What a player tells the driver.
type Event {
  Entered(entry: Entry)
  /// The player read `heard` at this time on the monotonic clock.
  Read(player: Int, at_ms: Int, heard: Heard)
}

/// A frame of the guild feature the driver acts on.
type Heard {
  Joined(realm_id: Int, guild_id: Int)
  Told(result: GuildResult)
  Invited
  RosterEnded
}

type Member {
  Member(
    commands: Subject(fn(Game) -> Nil),
    character_id: Int,
    name: String,
    realm_id: Int,
    guild_id: Int,
  )
}

/// A request out, with the time it was sent.
type Out {
  RosterOut(sent_ms: Int)
  LeaveOut(sent_ms: Int)
  JoinOut(sent_ms: Int)
}

/// What one request took, and whether it was refused.
type Answer {
  Answer(ms: Int, refused: Bool)
}

/// The driver's view of the players while it asks at the rate.
type Load {
  Load(
    members: Dict(Int, Member),
    /// The request each player has out.
    asked: Dict(Int, Out),
    /// The players who left and are not back.
    away: Set(Int),
    /// The players each guild's leader is still to invite, and the guilds whose leader has an
    /// invite out.
    to_invite: Dict(Int, List(Int)),
    inviting: Set(Int),
    /// The players who hold an invite and have not accepted it, the oldest first.
    invited: List(Int),
    next_roster: Int,
    next_leaver: Int,
    ticks: Int,
    answers: List(Answer),
  )
}

/// What the samples of the service's mailbox say: (ms, messages waiting) since the sampler
/// started, judged against `bound` messages.
pub fn judged_mailbox(
  series series: List(#(Int, Int)),
  bound bound: Int,
) -> Condition {
  load_judged.mailbox_bounded(series:, bound:, service: "the guilds service")
}

/// Whether every sample taken `within_ms` or more after the release at `released_ms` has
/// fewer than `under` messages waiting, with at least one such sample.
pub fn judged_recovery(
  series series: List(#(Int, Int)),
  released_ms released_ms: Int,
  within_ms within_ms: Int,
  under under: Int,
) -> Condition {
  let after =
    list.filter(series, fn(sample) { sample.0 >= released_ms + within_ms })
  let longest =
    list.fold(after, 0, fn(longest, sample) { int.max(longest, sample.1) })
  case after {
    [] ->
      Condition(
        held: False,
        said: "no sample was taken after the release's limit",
      )
    [_, ..] ->
      Condition(
        held: longest < under,
        said: "from "
          <> int.to_string(within_ms)
          <> " ms after the release the mailbox held at most "
          <> int.to_string(longest)
          <> " messages, to be under "
          <> int.to_string(under),
      )
  }
}

pub fn main() -> Nil {
  let #(row, first) = case argv.load().arguments {
    [row] -> #(row_named(row), 0)
    [row, first] -> #(
      row_named(row),
      load_wait_lock.expect(
        int.parse(first),
        "the second argument is the number of the first account",
      ),
    )
    _ -> panic as "the arguments are restart, rate or held, and a first account"
  }
  load_run.start_clients()
  let peer = load_run.start_peer()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the pool for the accounts started",
    )
  let accounts = load_player.accounts(first:, count: guilds * members_per_guild)
  load_player.seed(pool: started.data, accounts:)
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_with(change: load_run.on_free_ports)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let finder =
    load_run.in_peer(peer, fn() {
      load_queue.registered(kind: "guilds service", name: settings.guilds)
    })
  let events = process.new_subject()
  let players =
    list.index_map(accounts, fn(account, player) {
      let pid = process.spawn(fn() { play(account:, player:, ports:, events:) })
      process.sleep(20)
      pid
    })
  let entered = entries(events:, left: list.length(accounts), taken: dict.new())
  write_guilds(pool: started.data, entered:, first:)
  let killed_ms = runtime.monotonic_ms()
  load_run.in_peer(peer, fn() { kill_service(settings) })
  let #(members, standings_ms) =
    standings(events:, entered:, killed_ms:, members: dict.new(), taken: [])
  let held_in_time = list.count(standings_ms, fn(ms) { ms <= restart_limit_ms })
  io.println(
    "restart: the last of "
    <> int.to_string(list.length(standings_ms))
    <> " players was sent its guild after "
    <> int.to_string(list.fold(standings_ms, 0, int.max))
    <> " ms",
  )
  let judge = case row {
    Restart -> fn() { judged_restart(held_in_time) }
    Rate | Held -> {
      let sampler =
        load_run.in_peer(peer, fn() {
          load_queue.start_mailboxes(finder:, read_cap: 0)
        })
      let sampled_from_ms = load_run.in_peer(peer, runtime.monotonic_ms)
      let #(load, released_ms) =
        drive(
          load: Load(
            members:,
            asked: dict.new(),
            away: set.new(),
            to_invite: dict.new(),
            inviting: set.new(),
            invited: [],
            next_roster: 0,
            next_leaver: 0,
            ticks: 0,
            answers: [],
          ),
          events:,
          pool: started.data,
          peer:,
          row:,
        )
      let sampled =
        load_run.in_peer(peer, fn() {
          load_queue.stop_mailboxes(finder:, sampler:)
        })
      fn() {
        judged_requests(
          row:,
          load:,
          sampled:,
          released_ms: released_ms - sampled_from_ms,
        )
      }
    }
  }
  // The server's stop closes every player's socket, which ends the player and must not end the
  // run before its verdict.
  list.each(players, process.unlink)
  load_run.stop_peer(peer)
  judge()
}

fn judged_restart(held_in_time: Int) -> Nil {
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.GuildStandingsHeld,
          count: held_in_time,
          minimum: guilds * members_per_guild,
        ),
      ],
      conditions: [],
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}

fn row_named(name: String) -> Row {
  case name {
    "restart" -> Restart
    "rate" -> Rate
    "held" -> Held
    _ -> panic as { "the run is restart, rate or held, not " <> name }
  }
}

fn kill_service(settings: Settings) -> Nil {
  process.kill(load_wait_lock.expect(
    process.named(settings.guilds),
    "the guilds service is running",
  ))
}

/// One player: enters the world, then sends what it is told and reads its socket until the
/// run ends.
fn play(
  account account: Account,
  player player: Int,
  ports ports: Ports,
  events events: Subject(Event),
) -> Nil {
  let #(game, _auth, character_id, have) = load_player.enter(account:, ports:)
  let commands = process.new_subject()
  process.send(
    events,
    Entered(Ready(
      player:,
      commands:,
      character_id:,
      name: account.character_name,
    )),
  )
  listen(game:, have:, player:, commands:, events:)
}

fn listen(
  game game: Game,
  have have: BitArray,
  player player: Int,
  commands commands: Subject(fn(Game) -> Nil),
  events events: Subject(Event),
) -> Nil {
  case process.receive(commands, within: look_ms) {
    Ok(command) -> command(game)
    Error(Nil) -> Nil
  }
  let #(outers, have) = game_client.drain(game:, have:)
  list.each(game_client.opened(game:, outers:), fn(frame) {
    case heard(frame) {
      Ok(heard) ->
        process.send(
          events,
          Read(player:, at_ms: runtime.monotonic_ms(), heard:),
        )
      Error(Nil) -> Nil
    }
  })
  listen(game:, have:, player:, commands:, events:)
}

fn heard(frame: Frame) -> Result(Heard, Nil) {
  case frame.message_id {
    id if id == guild_joined.message_id -> {
      let joined =
        load_wait_lock.expect(guild_joined.decode(frame.body), "0x493 decodes")
      Ok(Joined(
        realm_id: joined.member.realm_id,
        guild_id: joined.guild.guild_id,
      ))
    }
    id if id == guild_result_notice.message_id -> {
      let notice =
        load_wait_lock.expect(
          guild_result_notice.decode(frame.body),
          "0x4C9 decodes",
        )
      Ok(Told(result: notice.result))
    }
    id if id == guild_invite.message_id -> Ok(Invited)
    id if id == guild_roster.message_id -> {
      let roster =
        load_wait_lock.expect(guild_roster.decode(frame.body), "0x4A0 decodes")
      case roster.done {
        1 -> Ok(RosterEnded)
        _ -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// Waits for every player to be in the world.
fn entries(
  events events: Subject(Event),
  left left: Int,
  taken taken: Dict(Int, Entry),
) -> Dict(Int, Entry) {
  case left {
    0 -> taken
    _ ->
      case
        load_wait_lock.expect(
          process.receive(events, within: enter_ms),
          "a player entered the world",
        )
      {
        Entered(entry:) ->
          entries(
            events:,
            left: left - 1,
            taken: dict.insert(taken, entry.player, entry),
          )
        Read(..) -> entries(events:, left:, taken:)
      }
  }
}

/// Writes the guilds with their ranks and members, as a founding and its joins would leave
/// them: players `0` to `members_per_guild - 1` in the first, the first of each its leader.
fn write_guilds(
  pool pool: pog.Connection,
  entered entered: Dict(Int, Entry),
  first first: Int,
) -> Nil {
  let ranks =
    founding.ranks(leader: "Leader", council: "Council", member: "Member")
  list.each(indices(guilds), fn(guild) {
    // One transaction, since no guild commits without its leader.
    let written =
      pog.transaction(pool, fn(connection) {
        use inserted <- result.try(sql.insert_guild(
          connection,
          "Load " <> int.to_string(first) <> " " <> int.to_string(guild),
        ))
        let guild_id =
          load_wait_lock.expect(
            list.first(inserted.rows),
            "the guild has an id",
          ).guild_id
        use _ <- result.try(sql.insert_guild_ranks(
          connection,
          guild_id,
          list.map(ranks, fn(rank) { rank.rank_index }),
          list.map(ranks, fn(rank) { rank.name }),
          list.map(ranks, fn(rank) { rank.permissions }),
        ))
        list.try_each(indices(members_per_guild), fn(place) {
          let rank_index = case place {
            0 -> 0
            _ -> guild_change.joining_rank
          }
          sql.insert_guild_member(
            connection,
            guild_id,
            ready(entered, guild * members_per_guild + place).character_id,
            rank_index,
          )
        })
      })
    load_wait_lock.expect(written, "the guild was written")
  })
}

fn ready(entered: Dict(Int, Entry), player: Int) -> Entry {
  load_wait_lock.expect(dict.get(entered, player), "the player entered")
}

fn member_of(load: Load, player: Int) -> Member {
  load_wait_lock.expect(dict.get(load.members, player), "a member")
}

/// The numbers from 0 to `count - 1`.
fn indices(count: Int) -> List(Int) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
}

/// Waits for every player to be sent its guild, and gives the members and how long after the
/// kill each was sent its.
fn standings(
  events events: Subject(Event),
  entered entered: Dict(Int, Entry),
  killed_ms killed_ms: Int,
  members members: Dict(Int, Member),
  taken taken: List(Int),
) -> #(Dict(Int, Member), List(Int)) {
  use <- bool.guard(when: dict.size(members) == dict.size(entered), return: #(
    members,
    taken,
  ))
  case
    load_wait_lock.expect(
      process.receive(events, within: enter_ms),
      "every player was sent its guild",
    )
  {
    Read(player:, at_ms:, heard: Joined(realm_id:, guild_id:)) -> {
      let Ready(commands:, character_id:, name:, ..) = ready(entered, player)
      standings(
        events:,
        entered:,
        killed_ms:,
        members: dict.insert(
          members,
          player,
          Member(commands:, character_id:, name:, realm_id:, guild_id:),
        ),
        taken: [at_ms - killed_ms, ..taken],
      )
    }
    Read(..) | Entered(..) ->
      standings(events:, entered:, killed_ms:, members:, taken:)
  }
}

/// Asks at the rate for the window, holding two changes' store asks halfway in the `held` row,
/// and takes the answers until `drain_ms` after. Gives what was read and when the hold was
/// released, on the server's clock, 0 with no hold.
fn drive(
  load load: Load,
  events events: Subject(Event),
  pool pool: pog.Connection,
  peer peer: load_run.Peer,
  row row: Row,
) -> #(Load, Int) {
  let begin_ms = runtime.monotonic_ms()
  let run =
    Run(
      events:,
      pool:,
      peer:,
      next_ms: begin_ms,
      hold_at_ms: case row {
        Held -> begin_ms + window_ms / 2
        Restart | Rate -> begin_ms + window_ms + drain_ms
      },
      release: fn() { Nil },
      release_at_ms: begin_ms + window_ms + drain_ms,
      released_ms: 0,
      end_ms: begin_ms + window_ms,
    )
  step(load:, run:)
}

type Run {
  Run(
    events: Subject(Event),
    pool: pog.Connection,
    peer: load_run.Peer,
    next_ms: Int,
    hold_at_ms: Int,
    release: fn() -> Nil,
    release_at_ms: Int,
    released_ms: Int,
    end_ms: Int,
  )
}

fn step(load load: Load, run run: Run) -> #(Load, Int) {
  let now = runtime.monotonic_ms()
  let stop_ms = run.end_ms + drain_ms
  use <- bool.guard(when: now >= stop_ms, return: #(load, run.released_ms))
  case now {
    _ if now >= run.release_at_ms -> {
      run.release()
      step(
        load:,
        run: Run(
          ..run,
          release_at_ms: stop_ms,
          released_ms: load_run.in_peer(run.peer, runtime.monotonic_ms),
        ),
      )
    }
    _ if now >= run.hold_at_ms -> {
      let first = free(load, load.next_leaver)
      let second = free(load, first + members_per_guild)
      let leavers = [first, second]
      let members = list.map(leavers, member_of(load, _))
      let release =
        hold_in_turn(
          pool: run.pool,
          first: member_of(load, first).character_id,
          second: member_of(load, second).character_id,
        )
      // These leaves are the asks the lock holds, so their answers are not judged.
      list.each(members, operate(_, guild_operation.Leave, ""))
      step(
        load: Load(..load, away: list.fold(leavers, load.away, set.insert)),
        run: Run(
          ..run,
          release:,
          hold_at_ms: stop_ms,
          release_at_ms: now + hold_ms,
        ),
      )
    }
    _ if now >= run.next_ms && now < run.end_ms ->
      step(
        load: tick(load, now),
        run: Run(..run, next_ms: run.next_ms + 1000 / requests_per_second),
      )
    _ -> {
      let until =
        int.min(
          int.min(run.hold_at_ms, run.release_at_ms),
          case now < run.end_ms {
            True -> run.next_ms
            False -> stop_ms
          },
        )
      let load = case
        process.receive(run.events, within: int.max(0, until - now))
      {
        Ok(Read(player:, at_ms:, heard:)) -> took(load, player, at_ms, heard)
        Ok(Entered(..)) | Error(Nil) -> load
      }
      step(load:, run:)
    }
  }
}

/// Locks the row of `first`, then that of `second`, so one of them is locked for all of
/// `hold_ms`. Returns once the first is locked, with the wait for the end of the hold.
fn hold_in_turn(
  pool pool: pog.Connection,
  first first: Int,
  second second: Int,
) -> fn() -> Nil {
  let locked = process.new_subject()
  let ended = process.new_subject()
  process.spawn(fn() {
    let unlock_first = load_wait_lock.hold(pool:, character_ids: [first])
    process.send(locked, Nil)
    process.sleep(second_lock_ms)
    let unlock_second = load_wait_lock.hold(pool:, character_ids: [second])
    process.sleep(first_unlock_ms - second_lock_ms)
    unlock_first()
    process.sleep(hold_ms - first_unlock_ms)
    unlock_second()
    process.send(ended, Nil)
  })
  process.receive_forever(locked)
  fn() { process.receive_forever(ended) }
}

fn operate(
  member: Member,
  operation: guild_operation.GuildOperation,
  name: String,
) -> Nil {
  process.send(member.commands, fn(game) {
    guild_bot.operate(
      game:,
      realm_id: member.realm_id,
      guild_id: member.guild_id,
      operation:,
      name:,
    )
  })
}

/// The first player from `from`, round the players, that leads no guild, is in one and has no
/// request out.
fn free(load: Load, from: Int) -> Int {
  let players = guilds * members_per_guild
  let found =
    indices(players)
    |> list.map(fn(step) { { from + step } % players })
    |> list.find(fn(player) {
      player % members_per_guild != 0
      && !set.contains(load.away, player)
      && !dict.has_key(load.asked, player)
    })
  load_wait_lock.expect(found, "a member is free to ask")
}

fn next_leaver(load: Load) -> #(Load, Int) {
  let leaver = free(load, load.next_leaver)
  #(Load(..load, next_leaver: leaver + 1), leaver)
}

/// One request: a roster request on the even ticks, and on the odd ones the oldest held
/// invite's accept, or a leave when none is held.
fn tick(load: Load, now: Int) -> Load {
  let load = Load(..load, ticks: load.ticks + 1)
  let member = member_of(load, _)
  case load.ticks % 2 == 0, load.invited {
    True, _ -> {
      let player = free(load, load.next_roster)
      operate(member(player), guild_operation.RequestRoster, "")
      Load(
        ..load,
        next_roster: player + 1,
        asked: dict.insert(load.asked, player, RosterOut(now)),
      )
    }
    False, [player, ..invited] -> {
      process.send(member(player).commands, guild_bot.accept)
      Load(
        ..load,
        invited:,
        asked: dict.insert(load.asked, player, JoinOut(now)),
      )
    }
    False, [] -> {
      let #(load, player) = next_leaver(load)
      operate(member(player), guild_operation.Leave, "")
      Load(
        ..load,
        away: set.insert(load.away, player),
        asked: dict.insert(load.asked, player, LeaveOut(now)),
      )
    }
  }
}

/// Takes what a player read.
fn took(load: Load, player: Int, at_ms: Int, heard: Heard) -> Load {
  let guild = player / members_per_guild
  case heard, dict.get(load.asked, player) {
    Invited, _ -> Load(..load, invited: list.append(load.invited, [player]))
    RosterEnded, Ok(RosterOut(sent_ms:)) ->
      answered(load, player, Answer(ms: at_ms - sent_ms, refused: False))
    Told(result: guild_result.YouQuit), Ok(LeaveOut(sent_ms:)) ->
      load
      |> answered(player, Answer(ms: at_ms - sent_ms, refused: False))
      |> to_invite(guild, player)
    Told(result: guild_result.YouJoined), Ok(JoinOut(sent_ms:)) -> {
      let load =
        answered(load, player, Answer(ms: at_ms - sent_ms, refused: False))
      Load(..load, away: set.delete(load.away, player))
    }
    Told(result: guild_result.UnableToProcess), Ok(out) -> {
      let load =
        answered(load, player, Answer(ms: at_ms - out.sent_ms, refused: True))
      case out {
        RosterOut(..) -> load
        LeaveOut(..) -> Load(..load, away: set.delete(load.away, player))
        JoinOut(..) -> to_invite(load, guild, player)
      }
    }
    // The leader's invite is held: it may send the next.
    Told(result: guild_result.InviteSent), _ ->
      invite_next(
        Load(..load, inviting: set.delete(load.inviting, guild)),
        guild,
      )
    Told(..), _ | RosterEnded, _ | Joined(..), _ -> load
  }
}

fn answered(load: Load, player: Int, answer: Answer) -> Load {
  Load(..load, asked: dict.delete(load.asked, player), answers: [
    answer,
    ..load.answers
  ])
}

fn to_invite(load: Load, guild: Int, player: Int) -> Load {
  let waiting = case dict.get(load.to_invite, guild) {
    Ok(waiting) -> list.append(waiting, [player])
    Error(Nil) -> [player]
  }
  invite_next(
    Load(..load, to_invite: dict.insert(load.to_invite, guild, waiting)),
    guild,
  )
}

fn invite_next(load: Load, guild: Int) -> Load {
  case set.contains(load.inviting, guild), dict.get(load.to_invite, guild) {
    False, Ok([player, ..waiting]) -> {
      operate(
        member_of(load, guild * members_per_guild),
        guild_operation.Invite,
        string.lowercase(member_of(load, player).name),
      )
      Load(
        ..load,
        inviting: set.insert(load.inviting, guild),
        to_invite: dict.insert(load.to_invite, guild, waiting),
      )
    }
    True, _ | False, Ok([]) | False, Error(Nil) -> load
  }
}

fn judged_requests(
  row row: Row,
  load load: Load,
  sampled sampled: load_queue.Mailboxes,
  released_ms released_ms: Int,
) -> Nil {
  let series = load_queue.queued_series(mailboxes: sampled)
  let ages = load_queue.ages(mailboxes: sampled)
  let times = list.map(load.answers, fn(answer) { answer.ms })
  let p99 = load_step.percentile(values: times, percent: 99)
  let refused = list.count(load.answers, fn(answer) { answer.refused })
  let lost = dict.size(load.asked)
  io.println(
    int.to_string(list.length(load.answers))
    <> " requests answered, "
    <> int.to_string(refused)
    <> " refused, "
    <> int.to_string(lost)
    <> " never answered; 99th percentile "
    <> int.to_string(p99)
    <> " ms, longest "
    <> int.to_string(list.fold(times, 0, int.max))
    <> " ms",
  )
  let answered =
    Condition(
      held: lost == 0,
      said: int.to_string(lost) <> " requests were never answered",
    )
  // A guild whose leader's invite was never held stops rejoining its leavers, so the run
  // would go on with fewer changes than it says.
  let stuck = set.size(load.inviting)
  let invites =
    Condition(
      held: stuck == 0,
      said: int.to_string(stuck) <> " guilds have an invite never held",
    )
  let conditions = case row {
    Restart | Rate -> [
      Condition(
        held: refused == 0,
        said: int.to_string(refused) <> " requests were refused",
      ),
      Condition(
        held: p99 < latency_limit_ms,
        said: "the 99th percentile is "
          <> int.to_string(p99)
          <> " ms, to be under "
          <> int.to_string(latency_limit_ms),
      ),
      judged_mailbox(series:, bound: mailbox_bound),
    ]
    Held -> {
      // A request taken just inside the limit is answered a little after it.
      let late =
        list.count(load.answers, fn(answer) {
          !answer.refused && answer.ms > age_limit_ms + latency_limit_ms
        })
      let refused_for_age =
        list.count(load.answers, fn(answer) {
          answer.refused && answer.ms > age_limit_ms
        })
      [
        Condition(
          held: late == 0 && refused_for_age > 0,
          said: int.to_string(late)
            <> " requests past the age limit were carried out, "
            <> int.to_string(refused_for_age)
            <> " refused",
        ),
        judged_recovery(
          series:,
          released_ms:,
          within_ms: recovered_within_ms,
          under: mailbox_recovered,
        ),
      ]
    }
  }
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.GuildRequestsAnswered,
          count: list.length(load.answers),
          minimum: requests_per_second * window_ms / 1000 * 9 / 10,
        ),
      ],
      conditions: [
        answered,
        invites,
        load_judged.processes_found_in_every_sample(
          kind: sampled.kind,
          fewest: ages.fewest_found,
          needed: 1,
        ),
        ..conditions
      ],
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}
