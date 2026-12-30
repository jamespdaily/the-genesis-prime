//// The guilds service under 500 members, each in one of 10 guilds of 50 and in five of 50
//// circles of 50 (the numbers are this project's guess): its restart, a steady rate of changes and roster requests, and the same rate while its
//// store asks are held.
////
//// ```
//// gleam run -m load/load_guilds -- restart        the accounts are `load-0` up to `load-499`
//// gleam run -m load/load_guilds -- rate
//// gleam run -m load/load_guilds -- held 500       the accounts start at `load-500`
//// ```
////
//// The environment and the two nodes are `load/load_run`'s. The server runs with the
//// development commands on: a leader summons a guild banker where every player stands, two
//// members of each guild take credits by `!currency`, two more open the first bank tab, each
//// with an item of its own there, and all keep the banker's window open.
////
//// ```
////  this node (the client)                          peer node (the server)
////   500 players, each reading its socket ── TCP ──▶  connections ──▶ guilds service ──▶ store
////   one driver: what to ask next                     a sampler counts its mailbox every 10 ms
//// ```
////
//// Every run first enters the players, writes the guilds and circles to the database, times the
//// store's settle of them all and kills the service, so each connection enters again and is
//// sent its whole list. The requests asked after that are of the guilds.
////
//// While the rate is asked, the server's node tells the service each second a kill paid to each
//// guild's leader with a mover in its group, on the leader's own connection, so the batches of
//// influence run beside the requests. No creature is fought: the message is the one a
//// connection sends after such a kill.
////
//// - `restart`: every player is sent its guild and circles within `restart_limit_ms` of the
////   kill.
//// - `rate`: `requests_per_second` for `window_ms`, half roster requests and half changes (a
////   member leaves, its leader invites it again, it accepts), a quarter of the changes made
////   money moves with the guild bank instead and a quarter item moves, each a withdrawal of the
////   mover's item or its return. Over the same window one player moves `sorted_stacks` stacks
////   of a tab one after the other. None is refused, the 99th percentile of the answers, and
////   those of the money moves, the item moves and the sorter's moves on their own, is under
////   `latency_limit_ms`, no connection ends, the service's mailbox never holds over
////   `mailbox_bound` and every guild has earned influence.
//// - `held`: the same rate, and halfway through a lock holds the store asks of two changes, one
////   after the other, for `hold_ms`: one held ask ends before a request behind it is too old. A
////   request that waited past `age_limit_ms` is refused, and the mailbox is under
////   `mailbox_recovered` within `recovered_within_ms` of the release. A bank move with no
////   certain answer ends its connection, and the run says how many did.

import argv
import bots/game_client.{type Game}
import bots/guild_bot
import bots/login_client.{type Ports}
import genesis_prime
import genesis_prime/character/guild/founding
import genesis_prime/character/interaction
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_bank_bag_move.{GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_added
import genesis_prime/data/message/guild_bank_item_move.{GuildBankItemMove}
import genesis_prime/data/message/guild_invite
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_own_bank_state
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/message/guild_roster
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/platform/game_settings
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/guild_requests
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store
import genesis_prime/platform/store/unit_of_work
import genesis_prime/root/server.{type Settings}
import genesis_prime/shared/item/item_frame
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

/// How many places the circles of one round are shifted from those of the round before, so
/// that no two groups hold the same members.
const circle_shift = 10

/// The places in each guild, from 1, of the members who move money with the bank; they neither
/// leave nor ask a roster.
const bank_movers_per_guild = 2

/// The places, after the money movers', of the members who take an item from the first bank
/// tab and put it back; they neither leave nor ask a roster.
const item_movers_per_guild = 2

/// The place in the first guild of the member who sorts the stacks of the second tab.
const sorter = 5

/// The stacks the sorter moves, from slot 0 on to the slots from `sorted_stacks` on.
const sorted_stacks = 20

/// The Item2 row of each item of the bank, one that may be given.
const bank_item = 1139

/// The Creature2 id of Thayd's Guild Banker.
const banker = 52_533

/// The credits each mover is given, and what each of its moves puts in or takes out.
const mover_credits = 100_000

const moved_credits = 100

/// Every this many ticks a change is a money move instead.
const bank_every = 8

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

/// How long after the first held leave the second is sent. Each is written by its player's own
/// process within `look_ms`, so sent together the second may reach the service first, before
/// its lock is taken, and nothing is then held past the first ask.
const second_leave_ms = 100

/// What the mailbox is back under after a hold, and within how long of the release.
const mailbox_recovered = 10

const recovered_within_ms = 5000

/// The most a player waits between two looks at its socket, in milliseconds.
const look_ms = 10

/// The longest the players' entries into the world may take, in milliseconds.
const enter_ms = 120_000

/// How long after the last request its answer is still waited for, in milliseconds.
const drain_ms = 10_000

/// The experience of one told kill.
pub const kill_experience = 3750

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
  Joined(realm_id: Int, guild_id: Int, guild_type: Int)
  Told(result: GuildResult)
  Invited
  RosterEnded
  /// The guild banker is in sight as this unit.
  Banker(unit_id: Int)
  /// The player's own money move was made.
  BankMoved
  /// The item `guid` left the player's bags for the bank.
  Banked(guid: Int)
  /// The item `guid` came from the bank to the bag slot `slot`.
  Withdrawn(guid: Int, slot: Int)
  /// The item `guid` is new in a slot of a tab the player has open.
  Placed(guid: Int)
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
  BankOut(sent_ms: Int)
  ItemOut(sent_ms: Int, guid: Int)
  SortOut(sent_ms: Int, guid: Int)
}

/// What a request was.
type Kind {
  GuildAsk
  MoneyMove
  ItemMove
  SortMove
}

/// Where an item mover's item is.
type Carried {
  InTheBank
  InTheBags(slot: Int)
}

/// An item mover and its item.
type ItemMover {
  ItemMover(player: Int, guid: Int, carried: Carried)
}

/// What one request took, whether it was refused and what it was.
type Answer {
  Answer(ms: Int, refused: Bool, kind: Kind)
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
    /// The members who move money, the next to move first, each with the amount of its next
    /// move: below 0 puts in.
    movers: List(#(Int, Int)),
    /// The item movers, the next to move first.
    item_movers: List(ItemMover),
    /// The guids of the stacks the sorter has not moved, each with its slot.
    unsorted: List(#(Int, Int)),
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
      load_run.start_server_with(change: with_dev_commands)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let finder =
    load_run.in_peer(peer, fn() {
      load_queue.registered(kind: "guilds service", name: settings.guilds)
    })
  let events = process.new_subject()
  // A mover's connection may end with its money move in the held row, which must not end the
  // run.
  let players =
    list.index_map(accounts, fn(account, player) {
      let played = fn() { play(account:, player:, ports:, events:) }
      let pid = case is_banking(player) {
        True -> process.spawn_unlinked(played)
        False -> process.spawn(played)
      }
      process.sleep(20)
      pid
    })
  let entered = entries(events:, left: list.length(accounts), taken: dict.new())
  write_guilds(pool: started.data, entered:, first:)
  let #(item_movers, unsorted) = write_banks(pool: started.data, entered:)
  time_the_settle(pool: started.data, entered:)
  let killed_ms = runtime.monotonic_ms()
  load_run.in_peer(peer, fn() { kill_service(settings) })
  let #(members, standings_ms) =
    standings(
      events:,
      entered:,
      killed_ms:,
      members: dict.new(),
      listed: dict.new(),
      taken: [],
    )
  let held_in_time = list.count(standings_ms, fn(ms) { ms <= restart_limit_ms })
  io.println(
    "restart: the last of "
    <> int.to_string(list.length(standings_ms))
    <> " players was sent its whole list after "
    <> int.to_string(list.fold(standings_ms, 0, int.max))
    <> " ms",
  )
  let judge = case row {
    Restart -> fn() { judged_restart(held_in_time) }
    Rate | Held -> {
      let movers = list.filter(indices(dict.size(members)), is_mover)
      at_the_banker(
        events:,
        members:,
        movers: list.filter(indices(dict.size(members)), is_banking),
      )
      let groups = leaders_with_a_mover(members)
      load_run.in_peer(peer, fn() {
        start_kills(settings:, groups:, seconds: window_ms / 1000)
      })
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
            movers: list.map(movers, fn(player) { #(player, -moved_credits) }),
            item_movers:,
            unsorted:,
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
      let ended =
        list.index_map(players, fn(pid, player) { #(player, pid) })
        |> list.filter(fn(pair) { !process.is_alive(pair.1) })
        |> list.map(fn(pair) { pair.0 })
      let earned =
        guilds_with_influence(
          pool: started.data,
          leaders: list.filter_map(groups, fn(kills) { list.first(kills.1) }),
        )
      fn() {
        judged_requests(
          row:,
          load:,
          ended: set.from_list(ended),
          sampled:,
          released_ms: released_ms - sampled_from_ms,
          earned:,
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

fn with_dev_commands(settings: Settings) -> Settings {
  use game <- load_run.with_game_settings(settings)
  game_settings.GameSettings(..game, dev_commands: True)
}

fn is_mover(player: Int) -> Bool {
  let place = player % members_per_guild
  place >= 1 && place <= bank_movers_per_guild
}

fn is_item_mover(player: Int) -> Bool {
  let place = player % members_per_guild
  place > bank_movers_per_guild
  && place <= bank_movers_per_guild + item_movers_per_guild
}

/// Whether the player keeps the banker's window open: a mover of money or items, or the sorter.
fn is_banking(player: Int) -> Bool {
  is_mover(player) || is_item_mover(player) || player == sorter
}

/// Gives each guild two bank tabs, each item mover an item in its place's slot of the first,
/// and the second tab of the first guild the sorter's stacks. Gives the movers with their
/// items, and the stacks with their slots.
fn write_banks(
  pool pool: pog.Connection,
  entered entered: Dict(Int, Entry),
) -> #(List(ItemMover), List(#(Int, Int))) {
  let run = fn(text, parameters) {
    let query = list.fold(parameters, pog.query(text), pog.parameter)
    load_wait_lock.expect(pog.execute(query, pool), "the bank was written")
  }
  let _tabs =
    run(
      "insert into \"character\".guild_bank_tab (guild_id, tab)
       select guild_id, tab from \"character\".guild, generate_series(0, 1) tab
       where guild_type = 1",
      [],
    )
  // A guid far above any the server's sequence has given.
  let stored = fn(guid, character_id, tab, slot) {
    let _row =
      run(
        "insert into \"character\".guild_bank_item (item_guid, guild_id, tab, slot, item2_id,
           stack_count, random_stats, charges, item_flags, durability_lost)
         select $1, guild_id, $3, $4, $5, 1, 0, 0, 0, 0
         from \"character\".guild_member where character_id = $2 and guild_type = 1",
        list.map([guid, character_id, tab, slot, bank_item], pog.int),
      )
    guid
  }
  let movers =
    list.filter(indices(guilds * members_per_guild), is_item_mover)
    |> list.map(fn(player) {
      let guid =
        stored(
          1_000_000_000 + player,
          ready(entered, player).character_id,
          0,
          player % members_per_guild,
        )
      ItemMover(player:, guid:, carried: InTheBank)
    })
  let stacks =
    list.map(indices(sorted_stacks), fn(slot) {
      let character_id = ready(entered, sorter).character_id
      #(stored(2_000_000_000 + slot, character_id, 1, slot), slot)
    })
  #(movers, stacks)
}

/// Each guild, with its leader and its first mover, neither of which leaves.
fn leaders_with_a_mover(
  members: Dict(Int, Member),
) -> List(#(store.GuildId, List(Int))) {
  list.map(indices(guilds), fn(guild) {
    let leader = guild * members_per_guild
    let member = fn(player) {
      load_wait_lock.expect(dict.get(members, player), "a member")
    }
    #(
      store.GuildId(member(leader).guild_id),
      list.map([leader, leader + 1], fn(player) { member(player).character_id }),
    )
  })
}

/// In the server's node: tells the service, once a second for `seconds`, a kill paid to the
/// first of each of the `groups`, on the connection the service holds it under.
fn start_kills(
  settings settings: Settings,
  groups groups: List(#(store.GuildId, List(Int))),
  seconds seconds: Int,
) -> Nil {
  let service =
    load_wait_lock.expect(
      process.named(settings.guilds),
      "the guilds service is running",
    )
  let held = dict.from_list(connections(service))
  let _pid =
    process.spawn_unlinked(fn() {
      list.each(indices(seconds), fn(_) {
        list.each(groups, fn(kills) {
          let #(guild, group) = kills
          let character =
            load_wait_lock.expect(list.first(group), "a group has members")
          let connection =
            load_wait_lock.expect(
              dict.get(held, character),
              "the service holds the leader",
            )
          tell_kill(settings:, connection:, character:, group:, guild:)
        })
        process.sleep(1000)
      })
    })
  Nil
}

/// Tells the service what the connection of `character` does after a kill paid in full.
pub fn tell_kill(
  settings settings: Settings,
  connection connection: Int,
  character character: Int,
  group group: List(Int),
  guild guild: store.GuildId,
) -> Nil {
  let group = list.map(group, store.character_id)
  tell(
    settings:,
    connection:,
    character:,
    command: guilds_rule.Earned(experience: kill_experience, group:, guild:),
  )
}

/// Tells the service `command` as the connection of `character` does.
pub fn tell(
  settings settings: Settings,
  connection connection: Int,
  character character: Int,
  command command: guilds_rule.Command,
) -> Nil {
  let _sent =
    load_wait_lock.expect(
      service.send_by_name(
        name: settings.guilds,
        message: TellCall(message: guilds_rule.FromCharacter(
          connection: ConnectionId(connection),
          character: store.character_id(character),
          command:,
        )),
      ),
      "the guilds service is running",
    )
  Nil
}

@external(erlang, "load_guilds_ffi", "connections")
fn connections(service: process.Pid) -> List(#(Int, Int))

/// How many of the guilds of the `leaders` hold influence.
pub fn guilds_with_influence(
  pool pool: pog.Connection,
  leaders leaders: List(Int),
) -> Int {
  let read =
    load_wait_lock.expect(
      sql.load_guild_standings(pool, leaders),
      "the leaders' standings were read",
    )
  list.count(read.rows, fn(row) { row.influence > 0 })
}

/// The first leader summons a guild banker, and each mover, once it sees it, takes its credits
/// and clicks it, which the server answers with nothing: the window is held from then on.
fn at_the_banker(
  events events: Subject(Event),
  members members: Dict(Int, Member),
  movers movers: List(Int),
) -> Nil {
  let leader = load_wait_lock.expect(dict.get(members, 0), "a leader")
  process.send(leader.commands, fn(game) {
    game_client.say(
      game:,
      text: "!summon " <> int.to_string(banker),
      chat_message_id: 1,
    )
  })
  let unit_id = banker_seen(events:, unseen: set.from_list(movers), unit: 0)
  list.each(movers, fn(player) {
    let mover = load_wait_lock.expect(dict.get(members, player), "a mover")
    process.send(mover.commands, fn(game) {
      game_client.say(
        game:,
        text: "!currency 1 " <> int.to_string(mover_credits),
        chat_message_id: 1,
      )
      game_client.click(game:, unit_id:, kind: interaction.guild_bank_kind)
      let tab = case player == sorter {
        True -> store.bank_location(1)
        False -> store.bank_location(0)
      }
      guild_bot.open_tab(
        game:,
        realm_id: mover.realm_id,
        guild_id: mover.guild_id,
        location: tab,
      )
    })
  })
  // The credits are saved and the click taken before the first move.
  process.sleep(drain_ms / 2)
}

fn banker_seen(
  events events: Subject(Event),
  unseen unseen: Set(Int),
  unit unit: Int,
) -> Int {
  use <- bool.guard(when: set.is_empty(unseen), return: unit)
  case
    load_wait_lock.expect(
      process.receive(events, within: enter_ms),
      "every mover saw the banker",
    )
  {
    Read(player:, heard: Banker(unit_id:), ..) ->
      banker_seen(events:, unseen: set.delete(unseen, player), unit: unit_id)
    Read(..) | Entered(..) -> banker_seen(events:, unseen:, unit:)
  }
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
        guild_type: joined.guild.guild_type,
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
    id if id == guild_own_bank_state.message_id -> Ok(BankMoved)
    id if id == guild_bank_item_added.message_id ->
      game_client.bank_items_added_in(frames: [frame])
      |> list.first
      |> result.map(fn(added) { Placed(guid: added.item.item_guid) })
    id if id == item_removed.message_id -> {
      let removed =
        load_wait_lock.expect(item_removed.decode(frame.body), "0x148 decodes")
      case removed.reason == item_frame.guild_bank {
        True -> Ok(Banked(guid: removed.item_guid))
        False -> Error(Nil)
      }
    }
    id if id == item_added.message_id ->
      game_client.held_items_in(frames: [frame])
      |> list.find(fn(held) { held.reason == item_frame.guild_bank })
      |> result.map(fn(held) {
        Withdrawn(guid: held.item.item_guid, slot: held.item.bag_index)
      })
    id if id == guild_roster.message_id -> {
      let roster =
        load_wait_lock.expect(guild_roster.decode(frame.body), "0x4A0 decodes")
      case roster.done {
        1 -> Ok(RosterEnded)
        _ -> Error(Nil)
      }
    }
    _ ->
      game_client.creatures_created_in(frames: [frame])
      |> list.find(fn(unit) { unit.creature_id == banker })
      |> result.map(fn(unit) { Banker(unit_id: unit.unit_id) })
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

/// Writes the guilds, players `0` to `members_per_guild - 1` in the first, the first of each
/// its leader, then five circles for each player.
fn write_guilds(
  pool pool: pog.Connection,
  entered entered: Dict(Int, Entry),
  first first: Int,
) -> Nil {
  list.each(indices(guilds), fn(guild) {
    let members =
      list.map(indices(members_per_guild), fn(place) {
        ready(entered, guild * members_per_guild + place).character_id
      })
    write_guild(
      pool:,
      kind: guild_kind.guild,
      name: "Load " <> int.to_string(first) <> " " <> int.to_string(guild),
      members:,
    )
  })
  write_circles(
    pool:,
    name: "Ring " <> int.to_string(first),
    characters: character_ids(entered),
  )
}

/// The character ids of the players entered, in the players' order.
fn character_ids(entered: Dict(Int, Entry)) -> List(Int) {
  list.map(indices(dict.size(entered)), fn(player) {
    ready(entered, player).character_id
  })
}

/// Writes circles of `members_per_guild` that put each of these characters in five.
pub fn write_circles(
  pool pool: pog.Connection,
  name name: String,
  characters characters: List(Int),
) -> Nil {
  list.each(indices(guild_kind.circle.memberships), fn(round) {
    let #(head, tail) = list.split(characters, { round + 1 } * circle_shift)
    list.append(tail, head)
    |> list.sized_chunk(members_per_guild)
    |> list.index_map(fn(members, index) {
      write_guild(
        pool:,
        kind: guild_kind.circle,
        name: name <> " " <> int.to_string(round) <> " " <> int.to_string(index),
        members:,
      )
    })
  })
}

/// Prints how long the store's settle of every player takes, and the query of it that reads
/// their memberships. The settle takes the service's writer epoch, which the service takes
/// anew after the kill that follows.
fn time_the_settle(
  pool pool: pog.Connection,
  entered entered: Dict(Int, Entry),
) -> Nil {
  let ids = character_ids(entered)
  let begin_ms = runtime.monotonic_ms()
  let read =
    load_wait_lock.expect(
      sql.load_guild_standings(pool, ids),
      "the standings were read",
    )
  let read_ms = runtime.monotonic_ms()
  let _settled =
    load_wait_lock.expect(
      guild_requests.run(
        unit_of_work.Pool(connection: pool, ends_at_ms: read_ms + drain_ms),
        store.SettleGuilds(list.map(ids, store.character_id)),
      ),
      "the players were settled",
    )
  io.println(
    "settle: the store's settle of "
    <> int.to_string(list.length(ids))
    <> " players took "
    <> int.to_string(runtime.monotonic_ms() - read_ms)
    <> " ms, and its query of "
    <> int.to_string(list.length(read.rows))
    <> " memberships "
    <> int.to_string(read_ms - begin_ms)
    <> " ms",
  )
}

/// Writes a guild or circle of this name with its ranks and these members, the first its
/// leader, as a founding and its joins would leave it. Every rank of a guild may take from the
/// bank, for the movers, who take what they put in.
pub fn write_guild(
  pool pool: pog.Connection,
  kind kind: guild_kind.Kind,
  name name: String,
  members members: List(Int),
) -> Nil {
  let ranks =
    founding.ranks(
      kind:,
      leader: "Leader",
      council: "Council",
      member: "Member",
    )
    |> list.map(fn(rank) {
      case kind.holds_things && rank.rank_index == guild_change.joining_rank {
        True -> store.GuildRank(..rank, bank: guild_change.full_bank)
        False -> rank
      }
    })
  // One transaction, since no guild commits without its leader.
  let written =
    pog.transaction(pool, fn(connection) {
      use inserted <- result.try(sql.insert_guild(
        connection,
        kind.guild_type,
        name,
        store.banner_numbers(store.no_banner),
      ))
      let guild_id =
        load_wait_lock.expect(list.first(inserted.rows), "the guild has an id").guild_id
      use _ <- result.try(guild_requests.insert_ranks(
        connection,
        guild_id,
        ranks,
      ))
      list.index_map(members, fn(character_id, place) { #(place, character_id) })
      |> list.try_each(fn(member) {
        let rank_index = case member.0 {
          0 -> 0
          _ -> guild_change.joining_rank
        }
        sql.insert_guild_member(connection, guild_id, member.1, rank_index)
      })
    })
  load_wait_lock.expect(written, "the guild was written")
}

fn ready(entered: Dict(Int, Entry), player: Int) -> Entry {
  load_wait_lock.expect(dict.get(entered, player), "the player entered")
}

fn member_of(load: Load, player: Int) -> Member {
  load_wait_lock.expect(dict.get(load.members, player), "a member")
}

/// The numbers from 0 to `count - 1`.
pub fn indices(count: Int) -> List(Int) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
}

/// Waits for every player to be sent its guild and circles, and gives the members and how long
/// after the kill each had its whole list. `listed` counts what each was sent of its list.
fn standings(
  events events: Subject(Event),
  entered entered: Dict(Int, Entry),
  killed_ms killed_ms: Int,
  members members: Dict(Int, Member),
  listed listed: Dict(Int, Int),
  taken taken: List(Int),
) -> #(Dict(Int, Member), List(Int)) {
  use <- bool.guard(when: list.length(taken) == dict.size(entered), return: #(
    members,
    taken,
  ))
  case
    load_wait_lock.expect(
      process.receive(events, within: enter_ms),
      "every player was sent its whole list",
    )
  {
    Read(player:, at_ms:, heard: Joined(realm_id:, guild_id:, guild_type:)) -> {
      let count = { dict.get(listed, player) |> result.unwrap(0) } + 1
      let members = case guild_type == guild_kind.guild.guild_type {
        True -> {
          let Ready(commands:, character_id:, name:, ..) =
            ready(entered, player)
          dict.insert(
            members,
            player,
            Member(commands:, character_id:, name:, realm_id:, guild_id:),
          )
        }
        False -> members
      }
      let taken = case count == guild_kind.most_memberships() {
        True -> [at_ms - killed_ms, ..taken]
        False -> taken
      }
      standings(
        events:,
        entered:,
        killed_ms:,
        members:,
        listed: dict.insert(listed, player, count),
        taken:,
      )
    }
    Read(..) | Entered(..) ->
      standings(events:, entered:, killed_ms:, members:, listed:, taken:)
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
      list.each(members, fn(member) {
        operate(member, guild_operation.Leave, "")
        process.sleep(second_leave_ms)
      })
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
      && !is_banking(player)
      && !set.contains(load.away, player)
      && !dict.has_key(load.asked, player)
    })
  load_wait_lock.expect(found, "a member is free to ask")
}

fn next_leaver(load: Load) -> #(Load, Int) {
  let leaver = free(load, load.next_leaver)
  #(Load(..load, next_leaver: leaver + 1), leaver)
}

/// One request: a roster request on the even ticks; on the odd ones a money move every
/// `bank_every` ticks, else the oldest held invite's accept, or a leave when none is held.
fn tick(load: Load, now: Int) -> Load {
  let load = Load(..load, ticks: load.ticks + 1)
  let load = sort(load, now)
  use <- bool.lazy_guard(when: load.ticks % bank_every == 1, return: fn() {
    move(load, now)
  })
  use <- bool.lazy_guard(when: load.ticks % bank_every == 5, return: fn() {
    move_item(load, now)
  })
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

/// The next mover with no move out puts in, or takes out what it put in last.
fn move(load: Load, now: Int) -> Load {
  case
    list.split_while(load.movers, fn(mover) {
      dict.has_key(load.asked, mover.0)
    })
  {
    #(busy, [#(player, amount), ..rest]) -> {
      let member = member_of(load, player)
      process.send(member.commands, fn(game) {
        guild_bot.bank(
          game:,
          realm_id: member.realm_id,
          guild_id: member.guild_id,
          amount:,
        )
      })
      Load(
        ..load,
        movers: list.flatten([rest, busy, [#(player, -amount)]]),
        asked: dict.insert(load.asked, player, BankOut(now)),
      )
    }
    #(_, []) -> load
  }
}

/// The next item mover with no move out takes its item from the first tab to any free bag
/// slot, or puts it back in its slot there.
fn move_item(load: Load, now: Int) -> Load {
  case
    list.split_while(load.item_movers, fn(mover) {
      dict.has_key(load.asked, mover.player)
    })
  {
    #(busy, [mover, ..rest]) -> {
      let member = member_of(load, mover.player)
      let banked =
        ItemPlace(
          location: store.bank_location(0),
          bag_index: mover.player % members_per_guild,
        )
      let #(bank_item_guid, bag_item_guid, source, destination, any_free_slot) = case
        mover.carried
      {
        InTheBank -> #(
          mover.guid,
          0,
          banked,
          ItemPlace(location: store.inventory_location, bag_index: 0),
          1,
        )
        InTheBags(slot:) -> #(
          0,
          mover.guid,
          ItemPlace(location: store.inventory_location, bag_index: slot),
          banked,
          0,
        )
      }
      let message =
        GuildBankBagMove(
          realm_id: member.realm_id,
          guild_id: member.guild_id,
          bank_item_guid:,
          bag_item_guid:,
          item_id: 0,
          destination:,
          source:,
          any_free_slot:,
          count: 0,
        )
      process.send(member.commands, guild_bot.move_bag_item(_, message))
      Load(
        ..load,
        item_movers: list.flatten([rest, busy, [mover]]),
        asked: dict.insert(load.asked, mover.player, ItemOut(now, mover.guid)),
      )
    }
    #(_, []) -> load
  }
}

/// The sorter's next move, when it has none out: its next stack to the slot `sorted_stacks`
/// after its own.
fn sort(load: Load, now: Int) -> Load {
  case dict.has_key(load.asked, sorter), load.unsorted {
    False, [#(guid, slot), ..unsorted] -> {
      let member = member_of(load, sorter)
      let place = fn(slot) {
        ItemPlace(location: store.bank_location(1), bag_index: slot)
      }
      let message =
        GuildBankItemMove(
          realm_id: member.realm_id,
          guild_id: member.guild_id,
          item_guid: guid,
          destination_item_guid: 0,
          source: place(slot),
          destination: place(slot + sorted_stacks),
          count: 0,
        )
      process.send(member.commands, guild_bot.move_item(_, message))
      Load(
        ..load,
        unsorted:,
        asked: dict.insert(load.asked, sorter, SortOut(now, guid)),
      )
    }
    True, _ | False, [] -> load
  }
}

/// The item mover's item is now `carried`.
fn carrying(load: Load, player: Int, carried: Carried) -> Load {
  let item_movers =
    list.map(load.item_movers, fn(mover) {
      case mover.player == player {
        True -> ItemMover(..mover, carried:)
        False -> mover
      }
    })
  Load(..load, item_movers:)
}

/// Takes what a player read.
fn took(load: Load, player: Int, at_ms: Int, heard: Heard) -> Load {
  let guild = player / members_per_guild
  case heard, dict.get(load.asked, player) {
    Invited, _ -> Load(..load, invited: list.append(load.invited, [player]))
    RosterEnded, Ok(RosterOut(..) as out) ->
      answered(load, player, out, at_ms, refused: False)
    Told(result: guild_result.YouQuit), Ok(LeaveOut(..) as out) ->
      load
      |> answered(player, out, at_ms, refused: False)
      |> to_invite(guild, player)
    Told(result: guild_result.YouJoined), Ok(JoinOut(..) as out) -> {
      let load = answered(load, player, out, at_ms, refused: False)
      Load(..load, away: set.delete(load.away, player))
    }
    BankMoved, Ok(BankOut(..) as out) ->
      answered(load, player, out, at_ms, refused: False)
    Banked(guid:), Ok(ItemOut(..) as out) if out.guid == guid ->
      answered(load, player, out, at_ms, refused: False)
      |> carrying(player, InTheBank)
    Withdrawn(guid:, slot:), Ok(ItemOut(..) as out) if out.guid == guid ->
      answered(load, player, out, at_ms, refused: False)
      |> carrying(player, InTheBags(slot:))
    // The sorter's next move follows its answer at once.
    Placed(guid:), Ok(SortOut(..) as out) if out.guid == guid ->
      answered(load, player, out, at_ms, refused: False)
      |> sort(at_ms)
    Told(result: guild_result.BankItemMoved), Ok(ItemOut(..) as out)
    | Told(result: guild_result.CannotDepositBankItem), Ok(ItemOut(..) as out)
    | Told(result: guild_result.CannotWithdrawBankItem), Ok(ItemOut(..) as out)
    | Told(result: guild_result.BankerOutOfRange), Ok(ItemOut(..) as out)
    | Told(result: guild_result.BankItemMoved), Ok(SortOut(..) as out)
    | Told(result: guild_result.BankerOutOfRange), Ok(SortOut(..) as out)
    -> answered(load, player, out, at_ms, refused: True)
    Told(result: guild_result.UnableToProcess), Ok(BankOut(..) as out)
    | Told(result: guild_result.BankerOutOfRange), Ok(BankOut(..) as out)
    | Told(result: guild_result.NotInThatGuild), Ok(BankOut(..) as out)
    | Told(result: guild_result.InsufficientMoneyOnCharacter),
      Ok(BankOut(..) as out)
    | Told(result: guild_result.InsufficientMoneyInGuild),
      Ok(BankOut(..) as out)
    | Told(result: guild_result.ExceededMoneyWithdrawLimitToday),
      Ok(BankOut(..) as out)
    -> answered(load, player, out, at_ms, refused: True)
    Told(result: guild_result.UnableToProcess), Ok(out) -> {
      let load = answered(load, player, out, at_ms, refused: True)
      case out {
        BankOut(..) | ItemOut(..) | SortOut(..) -> load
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
    Told(..), _
    | RosterEnded, _
    | Joined(..), _
    | Banker(..), _
    | BankMoved, _
    | Banked(..), _
    | Withdrawn(..), _
    | Placed(..), _
    -> load
  }
}

/// The player's ask `out` got its answer at `at_ms`.
fn answered(
  load: Load,
  player: Int,
  out: Out,
  at_ms: Int,
  refused refused: Bool,
) -> Load {
  let kind = case out {
    BankOut(..) -> MoneyMove
    ItemOut(..) -> ItemMove
    SortOut(..) -> SortMove
    RosterOut(..) | LeaveOut(..) | JoinOut(..) -> GuildAsk
  }
  let answer = Answer(ms: at_ms - out.sent_ms, refused:, kind:)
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
  ended ended: Set(Int),
  sampled sampled: load_queue.Mailboxes,
  released_ms released_ms: Int,
  earned earned: Int,
) -> Nil {
  let series = load_queue.queued_series(mailboxes: sampled)
  let ages = load_queue.ages(mailboxes: sampled)
  let times = list.map(load.answers, fn(answer) { answer.ms })
  let p99 = load_step.percentile(values: times, percent: 99)
  let refused = list.count(load.answers, fn(answer) { answer.refused })
  // A connection that ended took its ask with it; the held row says how many did.
  let lost =
    dict.keys(load.asked)
    |> list.count(fn(player) { !set.contains(ended, player) })
  let moved =
    list.map(
      [
        #(MoneyMove, "money moves"),
        #(ItemMove, "item moves"),
        #(SortMove, "moves of the sorter"),
      ],
      fn(row) {
        let #(kind, name) = row
        let moves =
          list.filter(load.answers, fn(answer) { answer.kind == kind })
        let p99 =
          load_step.percentile(
            values: list.map(moves, fn(answer) { answer.ms }),
            percent: 99,
          )
        io.println(
          int.to_string(list.length(moves))
          <> " "
          <> name
          <> " answered, "
          <> int.to_string(list.count(moves, fn(answer) { answer.refused }))
          <> " refused, 99th percentile "
          <> int.to_string(p99)
          <> " ms",
        )
        Condition(
          held: moves != [] && p99 < latency_limit_ms,
          said: "the 99th percentile of the "
            <> name
            <> " is "
            <> int.to_string(p99)
            <> " ms, to be under "
            <> int.to_string(latency_limit_ms),
        )
      },
    )
  io.println(int.to_string(set.size(ended)) <> " connections ended")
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
        held: earned == guilds,
        said: int.to_string(earned)
          <> " of "
          <> int.to_string(guilds)
          <> " guilds earned influence from the told kills",
      ),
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
      Condition(
        held: list.count(load.answers, fn(answer) { answer.kind == SortMove })
          == sorted_stacks,
        said: "the sorter moved its "
          <> int.to_string(sorted_stacks)
          <> " stacks",
      ),
      Condition(
        held: set.is_empty(ended),
        said: int.to_string(set.size(ended)) <> " connections ended",
      ),
      judged_mailbox(series:, bound: mailbox_bound),
      ..moved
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
