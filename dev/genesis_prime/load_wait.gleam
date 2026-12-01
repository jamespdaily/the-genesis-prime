//// The store-wait load run: how the server keeps its players' moves flowing while a buyer's
//// connection waits on the store.
////
//// ```
//// gleam run -m genesis_prime/load_wait                     100 players, the buyers' rows locked
//// gleam run -m genesis_prime/load_wait -- 100 nowait       the same scene with no lock
//// gleam run -m genesis_prime/load_wait -- 100 34.7 12.0    the paired run's delay and mailbox-age 99th, ms
//// ```
////
//// The environment, the two nodes and the step are `genesis_prime/load_moves`': 100 walkers that
//// send a move every 125 ms and read nothing, arriving over 5 s, and probes that join the same
//// map when they have, for a window of 10 s: two movers that send tagged moves and two buyers that
//// send none and read and stamp every frame (`genesis_prime/load_move_delay`).
////
//// ```
////  this node (clients)                                  peer node (the server)
////   walkers x100 ── moves ──────────────────────────▶   game listener, map, connections
////   movers x2 ── tagged moves ──▶                        map relays 0x0638 to every connection
////   buyers x2 ◀── 0x0638 stamped; 0xBE at each hold ──   connection ── asks ─▶ store worker ─▶ Postgres
////   holder: its own pool, one transaction, `for update` on the buyers' rows ──────────▲ waits
////                                                        sampler: each connection's queue and the
////                                                        age of its head, every 10 ms
//// ```
////
//// - The window holds `hold_ms` holds, one every `hold_ms` + `gap_ms`, from its start
////   (`holds`). In each the holder locks the buyers' character rows
////   (`genesis_prime/load_wait_lock`) and the buyers buy a stackable item from the vendor
////   they opened the window of when they entered; every item statement of the store takes the
////   character's row lock first, so the buy waits until the hold ends and its connection takes
////   no message meanwhile. The `nowait` run is the same scene with no lock.
//// - The vendor is Supplier Ingavak (Creature2 28739, faction 171, friendly to the buyers'
////   faction 167, Faction2Relationship 771) at 3.0 from where every character starts: the run
////   adds him to the spawn table of its database, which has none in reach, before the server
////   starts. Each buyer is given the faction and the credits by SQL before it plays.
//// - The hold is 2,000 ms, under the 5,000 ms the connection waits for the store's answer
////   (`genesis_prime.gleam` ask deadline), after which the buy is refused and the connection
////   ends; a buyer's connection that ended stops the run (`load_move_delay.reported`).
//// - A hold's wait is seen in `pg_stat_activity` (`load_wait_lock.waiting`), read every
////   10 ms; the age of the message at the head of each connection's mailbox is read
////   by the sampler (`genesis_prime/load_queue`), over the window.
////
//// What is printed: the step (`load_run.describe`), the connections' queue and message age, the
//// holds and the statements seen waiting, the buys, the delay of a mover's move to a buyer (as
//// `load_move_delay` stamps it), and the judged lines (`genesis_prime/load_judged`): the moves
//// the buyers read, the buys answered and, locked, held, and the conditions on the age and the
//// delay against the baselines given, the processes the sampler found in every sample (at least
//// the run's players), the store, the age's reading and the step. The arguments are the players,
//// `nowait`, `noage` (the sampler counts each queue and copies no message out, to set its own
//// cost against a run that reads), and the two baselines; an argument that is not one of these
//// stops the run before it starts (`run_of`).

import argv
import exception
import genesis_prime
import genesis_prime/load_judged.{Judged}
import genesis_prime/load_move_delay.{type Buy}
import genesis_prime/load_player
import genesis_prime/load_queue
import genesis_prime/load_run
import genesis_prime/load_sample
import genesis_prime/load_step
import genesis_prime/load_wait_lock
import genesis_prime/message/vendor_item.{type VendorItem}
import genesis_prime/step/runtime
import genesis_prime/table/id.{Item2Id}
import genesis_prime/table/item2
import gleam/bool
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import pog

/// How many players walk on the one map when the run is given no number.
const default_players = 100

/// The walkers' arrival, how long they walk after the last has, how long after the arrival the
/// probes are in the world, and how long they run (`genesis_prime/load_moves`').
const arrival_ms = 5000

const walk_ms = 20_000

const probes_in_world_ms = 6000

const window_ms = 10_000

/// A hold lasts `hold_ms` and is followed by `gap_ms`. A buyer buys `buy_after_ms` after a
/// hold begins, so the holder has the lock by then.
const hold_ms = 2000

const gap_ms = 1000

const buy_after_ms = 100

/// The movers and the buyers among the probes.
const movers = 2

const buyers = 2

/// Supplier Ingavak, Creature2 28739, and the faction the buyers are of (Faction2Relationship
/// 771: his faction 171 is friendly to the Exiles' 167).
const vendor_creature_id = 28_739

const exile_faction_id = 167

/// How many credits a buyer is given, far above the price of what it buys.
const credits = 100_000

/// How far from where the characters start the vendor stands, within the 9.0 a vendor
/// request is answered up to (opcode.0x7ea).
const vendor_distance = 3.0

/// A span of the window in which the buyers' characters are locked, in milliseconds after
/// the window begins; the lock is released at `end_ms`.
pub type Hold {
  Hold(begin_ms: Int, end_ms: Int)
}

/// What a buy came to.
pub type BuyKind {
  Held
  NotHeld
  Unanswered
}

/// Why the command line is refused.
pub type Refused {
  Refused(reason: String)
}

/// What the command line asks for: the walkers, whether the buyers' rows are locked, whether the
/// sampler reads the age of the messages (`noage` counts the queues only, so the sampler's own
/// cost of copying them out can be set against a run that reads), and the paired run's delay 99th
/// percentile in microseconds and mailbox-age 99th in milliseconds.
pub type Run {
  Run(
    players: Int,
    locked: Bool,
    read_ages: Bool,
    delay_baseline_p99_us: Option(Int),
    age_baseline_p99_ms: Option(Int),
  )
}

/// The holds of a window of `window_ms`: the first begins with it, each lasts `hold_ms` and is
/// followed by `gap_ms`, and a hold that would end after the window is not made.
pub fn holds(
  window_ms window_ms: Int,
  hold_ms hold_ms: Int,
  gap_ms gap_ms: Int,
) -> List(Hold) {
  holds_from(begin_ms: 0, window_ms:, hold_ms:, gap_ms:, made: [])
}

fn holds_from(
  begin_ms begin_ms: Int,
  window_ms window_ms: Int,
  hold_ms hold_ms: Int,
  gap_ms gap_ms: Int,
  made made: List(Hold),
) -> List(Hold) {
  use <- bool.guard(
    when: begin_ms + hold_ms > window_ms,
    return: list.reverse(made),
  )
  holds_from(
    begin_ms: begin_ms + hold_ms + gap_ms,
    window_ms:,
    hold_ms:,
    gap_ms:,
    made: [Hold(begin_ms:, end_ms: begin_ms + hold_ms), ..made],
  )
}

/// What `buy` came to against the `holds`: held when it was sent inside a hold (from its
/// beginning to before its end) and answered at or after that hold's end, unanswered when it
/// never was, else not held. `window_begins_us` is the microsecond the holds' times count from.
pub fn classify(
  buy buy: Buy,
  holds holds: List(Hold),
  window_begins_us window_begins_us: Int,
) -> BuyKind {
  let at_us = fn(ms) { window_begins_us + ms * 1000 }
  case buy.answered_us {
    None -> Unanswered
    Some(answered_us) ->
      case
        list.find(holds, fn(hold) {
          buy.sent_us >= at_us(hold.begin_ms)
          && buy.sent_us < at_us(hold.end_ms)
        })
      {
        Ok(hold) ->
          case answered_us >= at_us(hold.end_ms) {
            True -> Held
            False -> NotHeld
          }
        Error(Nil) -> NotHeld
      }
  }
}

/// The first item of a vendor's window the buyer can buy `buys` times into one stack: an item
/// (kind 0) of unlimited stock or stock of at least `buys`, whose Item2 holds `buys` or more
/// (`max_stack` gives the row's maxStackCount); none when the window has no such item.
pub fn buyer_item(
  window window: List(VendorItem),
  max_stack max_stack: fn(Int) -> Result(Int, Nil),
  buys buys: Int,
) -> Result(VendorItem, Nil) {
  list.find(window, fn(item) {
    item.kind == 0
    && { item.stock_count == 0 || item.stock_count >= buys }
    && result.unwrap(max_stack(item.entry_id), 0) >= buys
  })
}

/// The run the arguments ask for: the number of players (100 when none is given), `nowait`,
/// then the delay's and the mailbox age's baselines as numbers with a decimal point; why when
/// they are anything else.
pub fn run_of(arguments arguments: List(String)) -> Result(Run, Refused) {
  case arguments {
    [] ->
      Ok(Run(
        players: default_players,
        locked: True,
        read_ages: True,
        delay_baseline_p99_us: None,
        age_baseline_p99_ms: None,
      ))
    [number, ..words] -> {
      use players <- result.try(case int.parse(number) {
        Ok(players) if players >= 1 -> Ok(players)
        _ ->
          Error(Refused("the number of players is a whole number of 1 or more"))
      })
      let #(locked, words) = case words {
        ["nowait", ..rest] -> #(False, rest)
        _ -> #(True, words)
      }
      let #(read_ages, baselines) = case words {
        ["noage", ..rest] -> #(False, rest)
        _ -> #(True, words)
      }
      let run =
        Run(
          players:,
          locked:,
          read_ages:,
          delay_baseline_p99_us: None,
          age_baseline_p99_ms: None,
        )
      case baselines {
        [] -> Ok(run)
        [delay] -> {
          use delay_ms <- result.map(baseline(delay))
          Run(
            ..run,
            delay_baseline_p99_us: Some(float.round(delay_ms *. 1000.0)),
          )
        }
        [delay, age] -> {
          use delay_ms <- result.try(baseline(delay))
          use age_ms <- result.map(baseline(age))
          Run(
            ..run,
            delay_baseline_p99_us: Some(float.round(delay_ms *. 1000.0)),
            age_baseline_p99_ms: Some(float.round(age_ms)),
          )
        }
        [_, _, _, ..] ->
          Error(Refused(
            "at most two baselines: the delay's and the mailbox age's",
          ))
      }
    }
  }
}

/// A baseline: a number of milliseconds written with a decimal point, so it cannot be taken for
/// the number of players.
fn baseline(text: String) -> Result(Float, Refused) {
  let refused =
    Refused(
      "`"
      <> text
      <> "` is no argument: the run takes the players, `nowait`, the delay's baseline and the mailbox age's baseline, in milliseconds with a decimal point",
    )
  case string.contains(text, ".") {
    True -> result.replace_error(float.parse(text), refused)
    False -> Error(refused)
  }
}

/// What the holder saw: each poll of the statements waiting on a lock, as the millisecond after
/// the window began and how many.
type Polled {
  Polled(polls: List(#(Int, Int)))
}

/// The holds in which a poll saw a statement waiting, and the most seen waiting at once.
fn waited_in(holds: List(Hold), polls: List(#(Int, Int))) -> #(Int, Int) {
  #(
    list.count(holds, fn(hold) {
      list.any(polls, fn(poll) {
        poll.0 >= hold.begin_ms && poll.0 < hold.end_ms && poll.1 > 0
      })
    }),
    list.fold(polls, 0, fn(most, poll) { int.max(most, poll.1) }),
  )
}

/// Takes the buyers' ids as they come, waits for the window and, in each hold, locks their rows
/// when `locked`, and reads the statements waiting every 10 ms until the hold ends; reports what
/// it read to `report`. The pool is its own, so the lock and the reads are none of the server's.
fn watch(
  pool pool: pog.Connection,
  locked locked: Bool,
  window_begins_ms window_begins_ms: Int,
  holds holds: List(Hold),
  report report: process.Subject(Result(Polled, String)),
) -> process.Subject(Int) {
  let handshake = process.new_subject()
  let _watcher =
    process.spawn_unlinked(fn() {
      // A subject is received from by the process that made it.
      let ids = process.new_subject()
      process.send(handshake, ids)
      let reported =
        exception.rescue(fn() {
          watched_polls(pool:, locked:, ids:, window_begins_ms:, holds:)
        })
      process.send(report, case reported {
        Ok(polled) -> Ok(polled)
        Error(crash) -> Error(string.inspect(crash))
      })
    })
  load_wait_lock.expect(
    process.receive(handshake, within: 5000),
    "the holder made the subject the buyers tell their ids to",
  )
}

fn watched_polls(
  pool pool: pog.Connection,
  locked locked: Bool,
  ids ids: process.Subject(Int),
  window_begins_ms window_begins_ms: Int,
  holds holds: List(Hold),
) -> Polled {
  let character_ids =
    list.map(list.repeat(Nil, buyers), fn(_) {
      load_wait_lock.expect(
        process.receive(ids, within: 120_000),
        "each buyer gave its character's id",
      )
    })
  let polls =
    list.flat_map(holds, fn(hold) {
      sleep_until(window_begins_ms + hold.begin_ms)
      let poll = fn() {
        poll_until(pool:, window_begins_ms:, end_ms: hold.end_ms, polls: [])
      }
      case locked {
        True -> load_wait_lock.holding(pool:, character_ids:, body: poll)
        False -> poll()
      }
    })
  Polled(polls:)
}

fn sleep_until(at_ms: Int) -> Nil {
  process.sleep(int.max(0, at_ms - runtime.now().monotonic_ms))
}

fn poll_until(
  pool pool: pog.Connection,
  window_begins_ms window_begins_ms: Int,
  end_ms end_ms: Int,
  polls polls: List(#(Int, Int)),
) -> List(#(Int, Int)) {
  let at_ms = runtime.now().monotonic_ms - window_begins_ms
  use <- bool.guard(when: at_ms >= end_ms, return: list.reverse(polls))
  let polls = [#(at_ms, load_wait_lock.waiting(pool:)), ..polls]
  process.sleep(10)
  poll_until(pool:, window_begins_ms:, end_ms:, polls:)
}

/// Adds Supplier Ingavak to the database's spawn table at `vendor_distance` from where the
/// characters start, unless the world holds him within the 9.0 a vendor request is answered up
/// to (opcode.0x7ea) of the start already. His display info 29772 and outfit info 9029 are
/// Creature2 28739's: display group 32495 holds entry 32988 (Creature2DisplayInfo 29772) and
/// outfit group 9725 holds entry 9738 (Creature2OutfitInfo 9029), each the group's only entry.
/// The row stays in the database the run used.
fn seed_vendor(pool pool: pog.Connection) -> Nil {
  let _seeded =
    pog.query(
      "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id)
select 'server_choice', 0, $1, 3460, 0, $2, $3, $4, 0, 0, 0, 29772, 9029, 171, 171, 0, 0
where not exists (select 1 from spawn where creature_id = $1 and world_id = 3460 and (x - $5)^2 + (y - $6)^2 + (z - $7)^2 <= 81.0)",
    )
    |> pog.parameter(pog.int(vendor_creature_id))
    |> pog.parameter(pog.float(load_player.walk_x +. vendor_distance))
    |> pog.parameter(pog.float(load_player.walk_y))
    |> pog.parameter(pog.float(load_player.walk_z))
    |> pog.parameter(pog.float(load_player.walk_x))
    |> pog.parameter(pog.float(load_player.walk_y))
    |> pog.parameter(pog.float(load_player.walk_z))
    |> pog.execute(pool)
    |> load_wait_lock.expect("the vendor's spawn was added")
  Nil
}

/// Gives a new buyer's character the faction the vendor is friendly to and the credits to buy
/// with, before it plays, and tells the holder its id.
fn prepare_buyer(
  pool pool: pog.Connection,
  ids ids: process.Subject(Int),
  character_id character_id: Int,
) -> Nil {
  let _faction =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(exile_faction_id))
    |> pog.execute(pool)
    |> load_wait_lock.expect("the buyer is of the vendor's friendly faction")
  let _credits =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = $2",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(credits))
    |> pog.execute(pool)
    |> load_wait_lock.expect("the buyer holds credits")
  process.send(ids, character_id)
}

/// The mean, 99th percentile and longest of the milliseconds from each answered buy's send to
/// its answer, as a phrase.
fn buy_wait(buys: List(Buy)) -> String {
  let waits_us =
    list.filter_map(buys, fn(buy) {
      option.to_result(buy.answered_us, Nil)
      |> result.map(fn(answered_us) { answered_us - buy.sent_us })
    })
  "send to answer mean "
  <> load_queue.per(
    total: int.sum(waits_us),
    count: int.max(1, list.length(waits_us)) * 1000,
  )
  <> " ms, 99th percentile "
  <> load_queue.per(
    total: load_step.percentile(values: waits_us, percent: 99),
    count: 1000,
  )
  <> " ms, longest "
  <> load_queue.per(total: list.fold(waits_us, 0, int.max), count: 1000)
  <> " ms"
}

pub fn main() -> Nil {
  let Run(
    players:,
    locked:,
    read_ages:,
    delay_baseline_p99_us:,
    age_baseline_p99_ms:,
  ) = case run_of(argv.load().arguments) {
    Ok(run) -> run
    Error(Refused(reason:)) -> panic as reason
  }
  load_run.start_clients()
  let peer = load_run.start_peer()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the pool for the accounts started",
    )
  let locks =
    load_wait_lock.expect(
      pog.start(
        pog.Config(
          ..genesis_prime.pool(),
          pool_name: process.new_name("lock_pool"),
          pool_size: 2,
        ),
      ),
      "the holder's pool of its own started",
    )
  let accounts = load_player.accounts(first: 0, count: players)
  let probe_accounts =
    load_player.accounts(first: players, count: movers + buyers)
  load_player.seed(pool: started.data, accounts:)
  load_player.seed(pool: started.data, accounts: probe_accounts)
  seed_vendor(pool: started.data)
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_with(change: load_run.on_free_ports)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let tables = settings.game.settings.tables
  let max_stack = fn(entry_id) {
    load_run.in_peer(peer, fn() {
      item2.get(tables:, id: Item2Id(entry_id))
      |> result.map(fn(row) { row.max_stack_count })
    })
  }
  let hold_list = holds(window_ms:, hold_ms:, gap_ms:)
  let begin_ms = runtime.now().monotonic_ms
  let window_begins_ms = begin_ms + arrival_ms + probes_in_world_ms
  let watched = process.new_subject()
  let ids =
    watch(
      pool: locks.data,
      locked:,
      window_begins_ms:,
      holds: hold_list,
      report: watched,
    )
  let finder =
    load_run.in_peer(peer, fn() {
      load_queue.connections(settings.game.listener)
    })
  let sampler_started_ms = runtime.now().monotonic_ms
  let read_cap = case read_ages {
    True -> load_queue.read_cap
    False -> 0
  }
  let sampler =
    load_run.in_peer(peer, fn() {
      load_queue.start_mailboxes(finder:, read_cap:)
    })
  let moved = process.new_subject()
  let bought = process.new_subject()
  let #(mover_accounts, buyer_accounts) = list.split(probe_accounts, movers)
  let plan = fn(account, role) {
    load_move_delay.Plan(
      account:,
      role:,
      begin_ms: begin_ms + arrival_ms,
      sync_ms: window_begins_ms,
      window_ms:,
    )
  }
  list.each(mover_accounts, fn(account) {
    load_move_delay.start(
      plan: plan(account, load_move_delay.Mover),
      ports:,
      report: moved,
    )
  })
  list.each(buyer_accounts, fn(account) {
    load_move_delay.start(
      plan: plan(
        account,
        load_move_delay.Buyer(load_move_delay.Buying(
          vendor_creature_id:,
          prepare: fn(character_id) {
            prepare_buyer(pool: started.data, ids:, character_id:)
          },
          choose: fn(window) {
            buyer_item(window:, max_stack:, buys: list.length(hold_list))
          },
          send_at_ms: list.map(hold_list, fn(hold) {
            hold.begin_ms + buy_after_ms
          }),
        )),
      ),
      ports:,
      report: bought,
    )
  })
  let outcome =
    load_run.run_step_walking(
      ports:,
      accounts:,
      arrival_ms:,
      hold_ms: walk_ms,
      walking: True,
      presses_at_ms: [],
      reading: load_player.DropFrames,
      sample_server: fn() {
        load_run.in_peer(peer, fn() { load_sample.take(settings) })
      },
    )
  let sampled =
    load_run.in_peer(peer, fn() { load_queue.stop_mailboxes(finder:, sampler:) })
  load_run.stop_peer(peer)
  // The holder's report comes first: a holder that failed is the cause of a buyer's crash (a
  // buy held past the ask deadline), and the buyers' reports would stop the run on the effect.
  let Polled(polls:) =
    load_wait_lock.expect(
      load_wait_lock.expect(
        process.receive(watched, within: 5000),
        "the holder reported",
      ),
      "the holder crashed",
    )
  let mover_reports =
    list.map(mover_accounts, fn(_) {
      load_move_delay.reported(report: moved, within_ms: 1000)
    })
  let buyer_reports =
    list.map(buyer_accounts, fn(_) {
      load_move_delay.reported(report: bought, within_ms: 1000)
    })
  let step_verdict = load_step.judge(outcome.observation)
  io.println(load_run.describe(
    players:,
    arrival_ms:,
    outcome:,
    verdict: step_verdict,
  ))
  // The samples of the window, in the sampler's own milliseconds. A message already waiting at
  // the window's first sample is aged from that sample, so the window must begin with no queue
  // (the first hold begins with it).
  let window_from_ms = window_begins_ms - sampler_started_ms
  let in_window =
    load_queue.Mailboxes(
      ..sampled,
      samples: list.filter(sampled.samples, fn(sample) {
        sample.at_ms >= window_from_ms
        && sample.at_ms < window_from_ms + window_ms
      }),
    )
  // With the age unread every queue is over the cap, and the age line says nothing.
  list.each(
    case read_ages {
      True -> load_queue.mailbox_lines(mailboxes: in_window)
      False -> list.take(load_queue.mailbox_lines(mailboxes: in_window), 1)
    },
    io.println,
  )
  let ages = load_queue.ages(mailboxes: in_window)
  let #(slow_holds, most_waiting) = waited_in(hold_list, polls)
  io.println(
    "the store held: "
    <> int.to_string(list.length(hold_list))
    <> " holds of "
    <> int.to_string(hold_ms)
    <> " ms"
    <> case locked {
      True -> ""
      False -> " (no lock was taken)"
    }
    <> "; a statement waited in "
    <> int.to_string(slow_holds)
    <> " of them, at most "
    <> int.to_string(most_waiting)
    <> " at once",
  )
  let buys = list.flat_map(buyer_reports, fn(report) { report.bought })
  let window_begins_us = window_begins_ms * 1000
  let kinds =
    list.map(buys, fn(buy) {
      classify(buy:, holds: hold_list, window_begins_us:)
    })
  let answered = list.count(kinds, fn(kind) { kind != Unanswered })
  let held = list.count(kinds, fn(kind) { kind == Held })
  io.println(
    "buys: "
    <> int.to_string(list.length(buys))
    <> " sent, "
    <> int.to_string(answered)
    <> " answered, "
    <> int.to_string(held)
    <> " held; "
    <> buy_wait(buys),
  )
  let delays =
    load_move_delay.delays_to(
      viewers: list.map(buyer_reports, fn(report) { report.probed }),
      from: list.map(mover_reports, fn(report) { report.probed }),
    )
  let summary = load_move_delay.summary(delays:)
  io.println(
    "mover-to-buyer delay (socket): mean "
    <> load_queue.per(total: summary.mean_us, count: 1000)
    <> " ms, 99th percentile "
    <> load_queue.per(total: summary.p99_us, count: 1000)
    <> " ms, longest "
    <> load_queue.per(total: summary.longest_us, count: 1000)
    <> " ms, over "
    <> int.to_string(summary.moves)
    <> " moves read of "
    <> int.to_string(delays.expected)
    <> " sent to a buyer",
  )
  let owed_buys = int.max(1, buyers * list.length(hold_list))
  let judged =
    load_judged.judge(
      judged: list.flatten([
        [
          Judged(
            event: load_judged.MovesRead,
            count: summary.moves,
            minimum: int.max(1, delays.expected),
          ),
          Judged(
            event: load_judged.BuysAnswered,
            count: answered,
            minimum: owed_buys,
          ),
        ],
        case locked {
          True -> [
            Judged(event: load_judged.BuysHeld, count: held, minimum: owed_buys),
          ]
          False -> []
        },
      ]),
      conditions: list.flatten([
        [
          load_judged.delay_within_guard(
            p99_us: summary.p99_us,
            baseline_p99_us: delay_baseline_p99_us,
          ),
          load_judged.processes_found_in_every_sample(
            kind: sampled.kind,
            fewest: ages.fewest_found,
            needed: players + movers + buyers,
          ),
        ],
        case read_ages {
          True -> [
            load_judged.mailbox_within_guard(
              p99_ms: result.unwrap(load_queue.age_p99_ms(ages:), 0),
              baseline_p99_ms: age_baseline_p99_ms,
            ),
            load_judged.age_read_in_every_sample(unread: ages.unread),
          ]
          False -> [load_judged.age_not_read()]
        },
        [
          case locked {
            True ->
              load_judged.store_slow_in_every_hold(
                holds: list.length(hold_list),
                slow: slow_holds,
              )
            False -> load_judged.store_not_slow(slow: slow_holds)
          },
          load_judged.step_verdict(verdict: step_verdict),
        ],
      ]),
    )
  list.each(judged.lines, io.println)
  load_judged.require(verdict: judged)
}
