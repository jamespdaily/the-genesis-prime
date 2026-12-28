//// The guilds service under its members' kills: how long its mailbox gets, and how long a
//// bank move waits, when 5,000 members in 200 guilds tell 1,000 kills a second (the numbers
//// are this project's guess).
////
//// ```
//// gleam run -m load/load_guild_kills          an empty migrated database
//// ```
////
//// The environment is the other load runs' (`load/load_run`): the server's content is loaded
//// as its start loads it, and only the database pool, the store, the connection registry and
//// the guilds service are started. The characters and their guilds are written to the
//// database.
////
//// ```
////  this process ── Enter, Earned, BankMoney ──▶ guilds service (the server's own) ──▶ store
////  stand-in connections, one a member  ◀── deliveries ──┘   sampled every 10 ms
//// ```
////
//// - A stand-in joins the connection registry as a connection does and tells this process when
////   it is sent its guild. No client and no socket takes part.
//// - Each second `kills_per_second` kills are told, spread over the second, each by the next
////   member round all of them with the next member of its guild in its group.
//// - Meanwhile `bank_asks_per_second` money moves are asked, round one member of each guild,
////   which puts credits in and takes them out in turn.
//// - One process sends every kill and ask, one after the other, while real ones come from
////   every connection at once.
//// - The 99th percentile of a bank ask's wait is under `latency_limit_ms`, every ask is
////   answered with its move and every guild has earned influence.

import genesis_prime
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import load/load_guilds
import load/load_judged.{Condition, Judged}
import load/load_player
import load/load_queue
import load/load_step
import load/load_wait_lock
import pog
import tools/add_account

const guilds = 200

const members_per_guild = 25

const kills_per_second = 1000

/// How often the kills of a second are sent, a tenth of them each time.
const turn_ms = 100

const bank_asks_per_second = 20

/// How many seconds of kills the run sends.
const seconds = 60

const latency_limit_ms = 1000

/// How long a connection waits for a bank move's answer.
const answer_ms = 5000

/// The credits each mover starts with, and what each of its moves puts in or takes out.
const mover_credits = 100_000

const moved_credits = 100

const most_credits = 1_000_000_000

/// The longest wait for the guilds to be settled, and for the last answers.
const settle_ms = 120_000

/// A member of a guild: its connection's number, its character, its login's epoch and the
/// guild it was sent.
type Member {
  Member(
    number: Int,
    character_id: Int,
    session_epoch: store.SessionEpoch,
    account_id: Int,
  )
}

/// A bank ask's answer: how long it took and whether the credits moved.
type Waited {
  Waited(ms: Int, moved: Bool)
}

pub fn main() -> Nil {
  let #(settings, pool) = started()
  let members = seeded(pool)
  let by_number =
    dict.from_list(list.map(members, fn(member) { #(member.number, member) }))
  let settled = process.new_subject()
  list.each(members, stand_in(settings:, member: _, settled:))
  list.each(members, fn(member) {
    tell(
      settings,
      member,
      guilds_rule.Enter(level: 50, arrived: True, enter_number: 1),
    )
  })
  let sent = all_settled(settled:, left: list.length(members), held: dict.new())
  io.println(
    int.to_string(list.length(members))
    <> " members in "
    <> int.to_string(guilds)
    <> " guilds; "
    <> int.to_string(seconds)
    <> " s of "
    <> int.to_string(kills_per_second)
    <> " kills and "
    <> int.to_string(bank_asks_per_second)
    <> " bank moves a second",
  )
  let finder =
    load_queue.registered(kind: "guilds service", name: settings.guilds)
  let sampler = load_queue.start_mailboxes(finder:, read_cap: 0)
  let answers = process.new_subject()
  let begin_ms = runtime.monotonic_ms()
  let turns = seconds * 1000 / turn_ms
  list.each(count(turns), fn(turn) {
    process.sleep(int.max(0, begin_ms + turn * turn_ms - runtime.monotonic_ms()))
    kills(settings:, members: by_number, turn:)
    moves(settings:, members: by_number, guild_of: sent, turn:, answers:)
  })
  let asked = seconds * bank_asks_per_second
  let waited = answered(answers:, left: asked, held: [])
  // The last batch is asked 10 s after its first kill.
  process.sleep(12_000)
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  let earned =
    load_guilds.guilds_with_influence(
      pool:,
      groups: list.map(count(guilds), fn(guild) {
        [member_of(by_number, guild * members_per_guild + 1).character_id]
      }),
    )
  report(sampled:, waited:, asked:, earned:)
}

/// The pool, the store, the connection registry and the guilds service, as the server's tree
/// starts them.
fn started() -> #(server.Settings, pog.Connection) {
  let #(tables, _count) = genesis_prime.load_tables()
  let spawns = genesis_prime.load_content(tables:)
  let settings = genesis_prime.settings(tables:, spawns:)
  let pool = pog.named_connection(settings.pool.pool_name)
  let _tree =
    load_wait_lock.expect(
      supervisor.new(supervisor.OneForOne)
        |> supervisor.add(pog.supervised(settings.pool))
        |> supervisor.add(worker.supervised(name: settings.store, pool:))
        |> supervisor.add(registry.supervised(settings.registry))
        |> supervisor.add(server.guilds(settings))
        |> supervisor.start,
      "the store, the registry and the guilds service started",
    )
  #(settings, pool)
}

/// The members of every guild, each a character of one account, written to the database with
/// their guilds: member `n`, from 1, is in guild `(n - 1) / members_per_guild`.
fn seeded(pool: pog.Connection) -> List(Member) {
  let #(_game_account_id, add) =
    add_account.new_account(login_name: "load-kills", password: "load-kills")
  let added = load_wait_lock.expect(add(pool), "the account was added")
  let account_id =
    load_wait_lock.expect(list.first(added.rows), "the account has an id").account_id
  let accounts =
    load_player.accounts(first: 0, count: guilds * members_per_guild)
  let members =
    list.index_map(accounts, fn(account, index) {
      character(
        pool:,
        account_id:,
        name: account.character_name,
        number: index + 1,
      )
    })
  list.sized_chunk(members, members_per_guild)
  |> list.index_map(fn(guild, index) {
    load_guilds.write_guild(
      pool:,
      name: "Kill " <> int.to_string(index),
      members: list.map(guild, fn(member) { member.character_id }),
    )
  })
  members
}

/// A character of the account, taken by a login as one that entered the world is.
fn character(
  pool pool: pog.Connection,
  account_id account_id: Int,
  name name: String,
  number number: Int,
) -> Member {
  let made =
    load_wait_lock.expect(
      sql.create_character(
        pool,
        account_id,
        name,
        // Gender, race, class, faction and path, then no look.
        0,
        1,
        1,
        166,
        1,
        [],
        [],
        [],
        // The account's slots, and where the character stands.
        guilds * members_per_guild,
        870,
        1417,
        0.0,
        0.0,
        0.0,
        // The level, the facing, the experience, the credits and the time of the save.
        50,
        0.0,
        0.0,
        0.0,
        0,
        mover_credits,
        0,
      ),
      "the character was made",
    )
  let character_id =
    load_wait_lock.expect(list.first(made.rows), "the character has an id").character_id
  let loaded =
    load_wait_lock.expect(
      sql.load_character(pool, character_id, account_id),
      "the character was taken by a login",
    )
  let row =
    load_wait_lock.expect(list.first(loaded.rows), "the character is loaded")
  let session_epoch =
    load_wait_lock.expect(
      store.session_epoch(row.session_epoch),
      "a login's epoch",
    )
  Member(number:, character_id:, session_epoch:, account_id:)
}

fn member_of(members: Dict(Int, Member), number: Int) -> Member {
  load_wait_lock.expect(dict.get(members, number), "a member")
}

/// The numbers from 0 to `count - 1`.
fn count(count: Int) -> List(Int) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
}

/// The stand-in connection of the member, once it has joined the registry.
fn stand_in(
  settings settings: server.Settings,
  member member: Member,
  settled settled: Subject(#(Int, store.GuildId)),
) -> Nil {
  let ready = process.new_subject()
  let _pid =
    process.spawn(fn() {
      registry.join(
        registry: settings.registry,
        connection: ConnectionId(member.number),
      )
      process.send(ready, Nil)
      stand(settings:, number: member.number, settled:)
    })
  load_wait_lock.expect(
    process.receive(ready, within: settle_ms),
    "a stand-in joined the registry",
  )
}

fn stand(
  settings settings: server.Settings,
  number number: Int,
  settled settled: Subject(#(Int, store.GuildId)),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry: settings.registry,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case process.selector_receive_forever(selector) {
    exchange.SentByGuilds(addressed:) ->
      case addressed.delivery {
        guilds_rule.Standing(guild: Some(standing), ..) ->
          process.send(settled, #(number, standing.guild_id))
        guilds_rule.Standing(guild: None, ..) -> Nil
        _ -> Nil
      }
    _ -> Nil
  }
  stand(settings:, number:, settled:)
}

/// Each member's guild, once every member has been sent it.
fn all_settled(
  settled settled: Subject(#(Int, store.GuildId)),
  left left: Int,
  held held: Dict(Int, store.GuildId),
) -> Dict(Int, store.GuildId) {
  case left {
    0 -> held
    _ -> {
      let #(number, guild) =
        load_wait_lock.expect(
          process.receive(settled, within: settle_ms),
          "every member was sent its guild",
        )
      all_settled(
        settled:,
        left: left - 1,
        held: dict.insert(held, number, guild),
      )
    }
  }
}

fn tell(
  settings: server.Settings,
  member: Member,
  command: guilds_rule.Command,
) -> Nil {
  let _sent =
    load_wait_lock.expect(
      service.send_by_name(
        name: settings.guilds,
        message: TellCall(message: guilds_rule.FromCharacter(
          connection: ConnectionId(member.number),
          character: store.character_id(member.character_id),
          command:,
        )),
      ),
      "the guilds service is running",
    )
  Nil
}

/// One turn's kills, round all the members.
fn kills(
  settings settings: server.Settings,
  members members: Dict(Int, Member),
  turn turn: Int,
) -> Nil {
  let each = kills_per_second * turn_ms / 1000
  list.each(count(each), fn(kill) {
    let index = { turn * each + kill } % { guilds * members_per_guild }
    let first = index / members_per_guild * members_per_guild
    let partner = first + { index - first + 1 } % members_per_guild
    let member = member_of(members, index + 1)
    load_guilds.tell_kill(
      settings:,
      connection: member.number,
      character: member.character_id,
      group: [member.character_id, member_of(members, partner + 1).character_id],
    )
  })
}

/// The bank moves due in this turn, round the guilds' second members: a mover puts in on its
/// even moves and takes out on its odd ones.
fn moves(
  settings settings: server.Settings,
  members members: Dict(Int, Member),
  guild_of guild_of: Dict(Int, store.GuildId),
  turn turn: Int,
  answers answers: Subject(Waited),
) -> Nil {
  let every = 1000 / bank_asks_per_second
  let due = fn(ms: Int) { ms / every }
  let from = due(turn * turn_ms)
  list.each(count(due({ turn + 1 } * turn_ms) - from), fn(step) {
    let move = from + step
    let number = move % guilds * members_per_guild + 2
    let member = member_of(members, number)
    let puts_in = move / guilds % 2 == 0
    let #(amount, held) = case puts_in {
      True -> #(0 - moved_credits, mover_credits)
      False -> #(moved_credits, mover_credits - moved_credits)
    }
    let guild =
      load_wait_lock.expect(dict.get(guild_of, number), "the mover's guild")
    let sent_ms = runtime.monotonic_ms()
    let _sent =
      load_wait_lock.expect(
        service.call(
          name: settings.guilds,
          message: guilds_rule.FromCharacter(
            connection: ConnectionId(number),
            character: store.character_id(member.character_id),
            command: guilds_rule.BankMoney(
              guild:,
              amount:,
              held:,
              cap: most_credits,
              account_id: store.AccountId(member.account_id),
              session_epoch: member.session_epoch,
              answer_by_ms: sent_ms + answer_ms,
            ),
          ),
          reply: fn(addressed: guilds_rule.Addressed) {
            let moved = case addressed.delivery {
              guilds_rule.BankAnswered(answer: guilds_rule.Moved(..)) -> True
              _ -> False
            }
            process.send(
              answers,
              Waited(ms: runtime.monotonic_ms() - sent_ms, moved:),
            )
          },
        ),
        "the guilds service is running",
      )
    Nil
  })
}

/// The answers of the asks, those that came.
fn answered(
  answers answers: Subject(Waited),
  left left: Int,
  held held: List(Waited),
) -> List(Waited) {
  case left {
    0 -> held
    _ ->
      case process.receive(answers, within: answer_ms * 2) {
        Ok(waited) -> answered(answers:, left: left - 1, held: [waited, ..held])
        Error(Nil) -> held
      }
  }
}

fn report(
  sampled sampled: load_queue.Mailboxes,
  waited waited: List(Waited),
  asked asked: Int,
  earned earned: Int,
) -> Nil {
  let ages = load_queue.ages(mailboxes: sampled)
  let times = list.map(waited, fn(one) { one.ms })
  let p99 = load_step.percentile(values: times, percent: 99)
  let moved = list.count(waited, fn(one) { one.moved })
  io.println(
    "the service's longest mailbox: "
    <> int.to_string(ages.longest_queue)
    <> " messages, over "
    <> int.to_string(ages.samples)
    <> " samples, one every 10 ms",
  )
  io.println(
    int.to_string(list.length(waited))
    <> " of "
    <> int.to_string(asked)
    <> " bank asks answered, "
    <> int.to_string(moved)
    <> " moved; a wait's 99th percentile "
    <> int.to_string(p99)
    <> " ms, longest "
    <> int.to_string(list.fold(times, 0, int.max))
    <> " ms",
  )
  io.println(
    int.to_string(earned)
    <> " of "
    <> int.to_string(guilds)
    <> " guilds earned influence",
  )
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.GuildBankAsksAnswered,
          count: moved,
          minimum: asked,
        ),
      ],
      conditions: [
        load_judged.processes_found_in_every_sample(
          kind: sampled.kind,
          fewest: ages.fewest_found,
          needed: 1,
        ),
        Condition(
          held: p99 < latency_limit_ms,
          said: "the 99th percentile of a bank ask's wait is "
            <> int.to_string(p99)
            <> " ms, to be under "
            <> int.to_string(latency_limit_ms),
        ),
        Condition(
          held: earned == guilds,
          said: int.to_string(earned)
            <> " of "
            <> int.to_string(guilds)
            <> " guilds earned influence",
        ),
      ],
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}
