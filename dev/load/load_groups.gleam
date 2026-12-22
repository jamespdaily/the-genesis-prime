//// The groups service under offers and leaves: how long its mailbox gets while pairs of players
//// form a group and leave it at a stated rate.
////
//// ```
//// gleam run -m load/load_groups             the accounts are `load-0` up to `load-99`
//// gleam run -m load/load_groups -- 100      the accounts start at `load-100`
//// ```
////
//// The environment and the two nodes are `load/load_run`'s.
////
//// ```
////  this node (the client)                        peer node (the server)
////   50 pairs: invite, accept, leave ── TCP ──▶   connections ──▶ groups service
////                                                a sampler counts its mailbox every 10 ms
//// ```
////
//// - A round is one invite, its accept and one leave, three actions, each sent once the frames
////   of the one before are read. The pairs start their rounds spread out, so together they send
////   `actions_per_second` for `window_ms` (both numbers are this project's guess).
//// - The run fails when the rounds made are under nine tenths of the stated rate's, when the
////   service was not found in a sample, or when its mailbox ever held over `mailbox_bound`
////   messages (a guess: one from each pair).

import argv
import bots/game_client.{type Game}
import bots/group_bot
import bots/login_client.{type Ports}
import genesis_prime
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/platform/step/runtime
import genesis_prime/root/server.{type Settings}
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import load/load_judged.{type Condition, Condition, Judged}
import load/load_player.{type Account}
import load/load_queue
import load/load_run
import load/load_wait_lock
import mug
import pog

const pairs = 50

/// How many invites, accepts and leaves the pairs send between them each second.
const actions_per_second = 500

const actions_per_round = 3

const window_ms = 60_000

/// The most messages the service's mailbox may hold.
const mailbox_bound = pairs

/// The longest the pairs' entries into the world may take, in milliseconds.
const enter_ms = 120_000

/// What the samples of the service's mailbox say: (ms, messages waiting) since the run
/// started, judged against `bound` messages.
pub fn judged_mailbox(
  series series: List(#(Int, Int)),
  bound bound: Int,
) -> Condition {
  case load_queue.peak(series:) {
    Error(Nil) ->
      Condition(
        held: False,
        said: "the groups service's mailbox was never sampled",
      )
    Ok(load_queue.Second(second:, longest:)) -> {
      let held = longest <= bound
      Condition(
        held:,
        said: "the groups service's mailbox is "
          <> case held {
          True -> "bounded"
          False -> "unbounded"
        }
          <> ": longest "
          <> int.to_string(longest)
          <> " messages, in second "
          <> int.to_string(second)
          <> " of the run, against a bound of "
          <> int.to_string(bound),
      )
    }
  }
}

pub fn main() -> Nil {
  let first = case argv.load().arguments {
    [] -> 0
    [number] ->
      case int.parse(number) {
        Ok(first) -> first
        Error(Nil) -> panic as "the argument is the number of the first account"
      }
    _ -> panic as "the only argument is the number of the first account"
  }
  load_run.start_clients()
  let peer = load_run.start_peer()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the pool for the accounts started",
    )
  let accounts = load_player.accounts(first:, count: 2 * pairs)
  load_player.seed(pool: started.data, accounts:)
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_with(change: load_run.on_free_ports)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let finder = load_run.in_peer(peer, fn() { service(settings) })
  // Every pair is in the world before the first round, so the samples are of rounds alone.
  let ready = process.new_subject()
  let done = process.new_subject()
  list.sized_chunk(accounts, 2)
  |> list.index_map(fn(pair, index) {
    process.spawn(fn() { play(pair:, index:, ports:, ready:, done:) })
  })
  let goes =
    list.repeat(Nil, pairs)
    |> list.map(fn(_) {
      load_wait_lock.expect(
        process.receive(ready, within: enter_ms),
        "a pair entered the world",
      )
    })
  let sampler =
    load_run.in_peer(peer, fn() {
      load_queue.start_mailboxes(finder:, read_cap: 0)
    })
  let begin_ms = runtime.now().monotonic_ms
  list.each(goes, fn(go) { process.send(go, begin_ms) })
  let rounds =
    list.repeat(Nil, pairs)
    |> list.fold(0, fn(total, _) {
      total
      + load_wait_lock.expect(
        process.receive(done, within: window_ms + enter_ms),
        "a pair ended its rounds",
      )
    })
  let sampled =
    load_run.in_peer(peer, fn() { load_queue.stop_mailboxes(finder:, sampler:) })
  load_run.stop_peer(peer)
  report(rounds:, sampled:)
}

/// The finder of the groups service, by the name its supervisor registers it under.
fn service(settings: Settings) -> load_queue.Finder {
  load_queue.Finder(kind: "groups service", find: fn() {
    case process.named(settings.groups) {
      Ok(pid) -> [pid]
      Error(Nil) -> []
    }
  })
}

/// One pair: both enter the world, wait for the start's time, and go round until the window
/// ends; tells `done` the rounds it made.
fn play(
  pair pair: List(Account),
  index index: Int,
  ports ports: Ports,
  ready ready: process.Subject(process.Subject(Int)),
  done done: process.Subject(Int),
) -> Nil {
  let #(inviter, invitee) = case pair {
    [inviter, invitee] -> #(inviter, invitee)
    _ -> panic as "the accounts go in twos"
  }
  let #(game, auth) = enter(account: inviter, ports:)
  let #(other, other_auth) = enter(account: invitee, ports:)
  let go = process.new_subject()
  process.send(ready, go)
  let begin_ms =
    load_wait_lock.expect(
      process.receive(go, within: enter_ms),
      "the pairs were all in the world",
    )
  let round_ms = pairs * actions_per_round * 1000 / actions_per_second
  let rounds =
    go_round(
      game:,
      other:,
      name: invitee.character_name,
      next_ms: begin_ms + index * round_ms / pairs,
      round_ms:,
      end_ms: begin_ms + window_ms,
      made: 0,
    )
  process.send(done, rounds)
  game_client.close(game:)
  game_client.close(game: other)
  let _closed = mug.shutdown(auth)
  let _other_closed = mug.shutdown(other_auth)
  Nil
}

/// A player in the world. The frames the server still writes after the entry's last message
/// are taken here, so no round reads them.
fn enter(account account: Account, ports ports: Ports) -> #(Game, mug.Socket) {
  let #(game, auth, _character_id, kept) = load_player.enter(account:, ports:)
  process.sleep(1000)
  let #(_late, _have) = game_client.drain(game:, have: kept)
  #(game, auth)
}

fn go_round(
  game game: Game,
  other other: Game,
  name name: String,
  next_ms next_ms: Int,
  round_ms round_ms: Int,
  end_ms end_ms: Int,
  made made: Int,
) -> Int {
  process.sleep(int.max(0, next_ms - runtime.now().monotonic_ms))
  case runtime.now().monotonic_ms >= end_ms {
    True -> made
    False -> {
      round(game:, other:, name:)
      go_round(
        game:,
        other:,
        name:,
        next_ms: next_ms + round_ms,
        round_ms:,
        end_ms:,
        made: made + 1,
      )
    }
  }
}

/// One group formed and left. Each step waits for the frames of the one before, on both
/// connections, so no frame of this round is left for the next.
fn round(game game: Game, other other: Game, name name: String) -> Nil {
  group_bot.invite(game:, name:, realm_name: "")
  let #(invited, have) =
    group_bot.await(
      game: other,
      have: <<>>,
      message_id: group_invited.message_id,
      decode: group_invited.decode,
    )
  group_bot.accept(game: other, invite_id: invited.invite_id)
  let #(joined, _have) =
    group_bot.await(
      game: other,
      have:,
      message_id: group_join.message_id,
      decode: group_join.decode,
    )
  let #(_roster, inviter_have) =
    group_bot.await(
      game:,
      have: <<>>,
      message_id: group_join.message_id,
      decode: group_join.decode,
    )
  group_bot.leave(game: other, group_id: joined.group.group_id, disband: 0)
  let #(_left, _have) =
    group_bot.await(
      game: other,
      have: <<>>,
      message_id: group_left.message_id,
      decode: group_left.decode,
    )
  let #(_disbanded, _have) =
    group_bot.await(
      game:,
      have: inviter_have,
      message_id: group_left.message_id,
      decode: group_left.decode,
    )
  Nil
}

fn report(rounds rounds: Int, sampled sampled: load_queue.Mailboxes) -> Nil {
  let series =
    list.map(sampled.samples, fn(sample) {
      #(
        sample.at_ms,
        list.fold(sample.mailboxes, 0, fn(queued, mailbox) {
          queued + mailbox.queued
        }),
      )
    })
  let ages = load_queue.ages(mailboxes: sampled)
  io.println(
    int.to_string(rounds)
    <> " rounds in "
    <> int.to_string(window_ms / 1000)
    <> " s by "
    <> int.to_string(pairs)
    <> " pairs: "
    <> int.to_string(rounds * actions_per_round * 1000 / window_ms)
    <> " actions a second of the "
    <> int.to_string(actions_per_second)
    <> " asked",
  )
  io.println(
    "the service's mailbox over "
    <> int.to_string(ages.samples)
    <> " samples, one every 10 ms: mean "
    <> load_queue.per(total: ages.queue_sum, count: ages.samples)
    <> " messages",
  )
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.GroupsFormed,
          count: rounds,
          minimum: actions_per_second
            * window_ms
            / 1000
            / actions_per_round
            * 9
            / 10,
        ),
      ],
      conditions: [
        judged_mailbox(series:, bound: mailbox_bound),
        load_judged.processes_found_in_every_sample(
          kind: sampled.kind,
          fewest: ages.fewest_found,
          needed: 1,
        ),
      ],
    )
  list.each(verdict.lines, io.println)
  load_judged.require(verdict: verdict)
}
