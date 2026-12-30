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

import genesis_prime/data/kind/guild_kind
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/io
import gleam/list
import gleam/otp/static_supervisor as supervisor
import gleam/result
import load/load_guilds
import load/load_judged.{Condition, Judged}
import load/load_queue
import load/load_run
import load/load_step
import load/load_wait_lock
import pog
import tools/add_account
import tools/pad_characters
import tools/stand_in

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

/// A member of a guild: its connection's number, its character, and its login's epoch and
/// account.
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
  list.each(members, fn(member) {
    stand_in.connect(
      registry: settings.registry,
      number: member.number,
      deliveries: settled,
      kept: guild_sent,
    )
  })
  list.each(members, fn(member) {
    load_guilds.tell(
      settings:,
      connection: member.number,
      character: member.character_id,
      command: guilds_rule.Enter(
        level: 50,
        path: 1,
        arrived: True,
        enter_number: 1,
      ),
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
  list.each(load_guilds.indices(turns), fn(turn) {
    process.sleep(int.max(0, begin_ms + turn * turn_ms - runtime.monotonic_ms()))
    kills(settings:, members: by_number, guild_of: sent, turn:)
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
      leaders: list.map(load_guilds.indices(guilds), fn(guild) {
        member_of(by_number, guild * members_per_guild + 1).character_id
      }),
    )
  report(sampled:, waited:, asked:, earned:)
}

/// The pool, the store, the connection registry and the guilds service, as the server's tree
/// starts them.
fn started() -> #(server.Settings, pog.Connection) {
  let settings = load_run.loaded_settings()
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

/// The members of every guild, each a character of one account taken by a login, written to
/// the database with their guilds: member `n`, from 1, is in guild
/// `(n - 1) / members_per_guild`.
fn seeded(pool: pog.Connection) -> List(Member) {
  let #(_game_account_id, add) =
    add_account.new_account(login_name: "load-kills", password: "load-kills")
  let added = load_wait_lock.expect(add(pool), "the account was added")
  let account_id =
    load_wait_lock.expect(list.first(added.rows), "the account has an id").account_id
  let run = fn(sql) {
    load_wait_lock.expect(
      pog.query(sql) |> pog.execute(pool),
      "the statement ran",
    )
  }
  run(pad_characters.insert_statement(
    account_id:,
    count: guilds * members_per_guild,
  ))
  run("update \"character\".\"character\" set session_epoch = 1")
  run(
    "insert into \"character\".character_currency (character_id, currency_type_id, amount) select character_id, 1, "
    <> int.to_string(mover_credits)
    <> " from \"character\".\"character\"",
  )
  let made =
    load_wait_lock.expect(
      pog.query(
        "select character_id from \"character\".\"character\" order by character_id",
      )
        |> pog.returning(decode.at([0], decode.int))
        |> pog.execute(pool),
      "the characters were read",
    )
  let session_epoch =
    load_wait_lock.expect(store.session_epoch(1), "a login's epoch")
  list.sized_chunk(made.rows, members_per_guild)
  |> list.index_map(fn(members, index) {
    load_guilds.write_guild(
      pool:,
      kind: guild_kind.guild,
      name: "Kill " <> int.to_string(index),
      members:,
    )
  })
  load_guilds.write_circles(pool:, name: "Kill ring", characters: made.rows)
  list.index_map(made.rows, fn(character_id, index) {
    Member(number: index + 1, character_id:, session_epoch:, account_id:)
  })
}

fn member_of(members: Dict(Int, Member), number: Int) -> Member {
  load_wait_lock.expect(dict.get(members, number), "a member")
}

/// The guild a stand-in connection is sent.
fn guild_sent(message: exchange.Message) -> Result(store.GuildId, Nil) {
  case message {
    exchange.SentByGuilds(addressed: guilds_rule.Addressed(
      delivery: guilds_rule.Standing(guilds:, ..),
      ..,
    )) ->
      list.find(guilds, fn(one) { one.guild.kind == guild_kind.guild })
      |> result.map(fn(one) { one.guild.guild_id })
    _ -> Error(Nil)
  }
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

/// One turn's kills, round all the members.
fn kills(
  settings settings: server.Settings,
  members members: Dict(Int, Member),
  guild_of guild_of: Dict(Int, store.GuildId),
  turn turn: Int,
) -> Nil {
  let each = kills_per_second * turn_ms / 1000
  list.each(load_guilds.indices(each), fn(kill) {
    let index = { turn * each + kill } % { guilds * members_per_guild }
    let first = index / members_per_guild * members_per_guild
    let partner = first + { index - first + 1 } % members_per_guild
    let member = member_of(members, index + 1)
    load_guilds.tell_kill(
      settings:,
      connection: member.number,
      character: member.character_id,
      group: [member.character_id, member_of(members, partner + 1).character_id],
      guild: load_wait_lock.expect(
        dict.get(guild_of, member.number),
        "the member was sent its guild",
      ),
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
  list.each(load_guilds.indices(due({ turn + 1 } * turn_ms) - from), fn(step) {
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
