//// The store-wait load run's rules (`load/load_wait`, `load/load_queue`,
//// `load/load_move_delay`), from planted data: when the buyers' rows are held, which
//// buys the store held, which window item a buyer buys, whose moves count as a delay at a buyer,
//// how old the message at the head of a mailbox is, and what the run's arguments ask for.
//// Expected values come from these places.
//// - The hold schedule: a window of 10 s with a hold of 2,000 ms and a gap of 1,000 ms is three
////   holds, the hold being under the 5,000 ms the ask deadline allows
////   (`genesis_prime.gleam` ask deadline), so the connection is not ended.
//// - Item2 rows of the client's table: 14838 has maxStackCount 50, 90021 and 37649 have 1
////   (`test/root/game_connection_dev_command_test.gleam`), read here through the fixture.
//// - A mailbox is first in, first out (the Erlang reference manual, "Process Messages"): a
////   message that was waiting at one sample and is still waiting at the next is the one that
////   waited, and each sample is 10 ms apart in these rows.
//// - The units are milliseconds, the sample's own.

import exception
import genesis_prime/data/message/vendor_item.{type VendorItem, VendorItem}
import genesis_prime/data/message/vendor_price_slot.{VendorPriceSlot}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/platform/group_registry
import genesis_prime/platform/step/step
import genesis_prime/unit/registry as unit_registry
import gleam/dict
import gleam/erlang/process.{type Pid}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import load/load_move_delay.{type Probed, Buy, Probed}
import load/load_queue.{
  Finder, Hashes, Mailbox, MailboxSample, Mailboxes, Unread,
}
import load/load_wait.{Held, Hold, NotHeld, Run, Unanswered}
import map/map_support
import root/ask_support
import support/fixture_tables
import tools/owned_test

// ---- the hold and the buys ----

pub fn a_hold_schedule_gives_each_hold_its_begin_and_end_inside_the_window_with_the_gap_between_them_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "a window of 10 s, a hold of 2,000 ms and a gap of 1,000 ms: three holds",
      10_000,
      [Hold(0, 2000), Hold(3000, 5000), Hold(6000, 8000)],
    ),
    #("a hold that ends with the window is made", 5000, [
      Hold(0, 2000),
      Hold(3000, 5000),
    ]),
    #("a window as long as one hold holds one", 2000, [Hold(0, 2000)]),
    #(
      "a window shorter than one hold gives none, so the run fails its hold condition",
      1999,
      [],
    ),
    #("a window of none gives none", 0, []),
  ]
  list.each(rows, fn(row) {
    let #(reason, window_ms, expected) = row
    assert load_wait.holds(window_ms:, hold_ms: 2000, gap_ms: 1000) == expected
      as reason
  })
}

pub fn a_buy_sent_inside_a_hold_and_answered_after_its_end_is_held_and_one_sent_in_a_gap_or_answered_inside_the_hold_is_not_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = load_wait.holds(window_ms: 10_000, hold_ms: 2000, gap_ms: 1000)
  let begins_us = 7_000_000
  let at = fn(ms) { begins_us + ms * 1000 }
  let rows = [
    #(
      "sent at the start of the first hold, answered after its end",
      Buy(sent_us: at(100), answered_us: Some(at(2100))),
      Held,
    ),
    #(
      "answered exactly at the hold's end is held",
      Buy(sent_us: at(3100), answered_us: Some(at(5000))),
      Held,
    ),
    #(
      "answered inside the hold: the store did not wait",
      Buy(sent_us: at(100), answered_us: Some(at(1900))),
      NotHeld,
    ),
    #(
      "sent in the gap, answered at once",
      Buy(sent_us: at(2500), answered_us: Some(at(2600))),
      NotHeld,
    ),
    #(
      "sent in the gap and answered late is still not sent into a hold",
      Buy(sent_us: at(2500), answered_us: Some(at(5200))),
      NotHeld,
    ),
    #(
      "sent at the hold's end, which the hold no longer covers",
      Buy(sent_us: at(2000), answered_us: Some(at(2001))),
      NotHeld,
    ),
    #(
      "sent in a hold and never answered is counted unanswered, not held",
      Buy(sent_us: at(3100), answered_us: None),
      Unanswered,
    ),
    #(
      "sent in a gap and never answered is unanswered",
      Buy(sent_us: at(2500), answered_us: None),
      Unanswered,
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, buy, expected) = row
    assert load_wait.classify(buy:, holds:, window_begins_us: begins_us)
      == expected
      as reason
  })
}

/// A window item with the entry and the kind, whose stock is `stock_count`.
fn window_item(
  unique_id unique_id: Int,
  kind kind: Int,
  entry_id entry_id: Int,
  stock_count stock_count: Int,
) -> VendorItem {
  let none = VendorPriceSlot(kind: 0, amount: 0, currency_id: 0)
  VendorItem(
    unique_id:,
    kind:,
    entry_id:,
    currency_type_id: 0,
    stock_count:,
    prerequisite_id: 0,
    amount: 0,
    tab_id: 0,
    flags: 0,
    field_10: 0,
    field_11: 0,
    price_slot_1: none,
    price_slot_2: none,
  )
}

pub fn the_buyer_takes_the_first_window_item_it_can_stack_as_many_times_as_it_buys_and_refuses_a_window_with_none_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let max_stack = fn(entry_id) {
    item2.get(tables:, id: Item2Id(entry_id))
    |> result.map(fn(row) { row.max_stack_count })
  }
  assert max_stack(14_838) == Ok(50) && max_stack(90_021) == Ok(1)
    as "Item2 14838 stacks to 50 and 90021 to 1"
  let single =
    window_item(unique_id: 1, kind: 0, entry_id: 90_021, stock_count: 0)
  let stack =
    window_item(unique_id: 2, kind: 0, entry_id: 14_838, stock_count: 0)
  let rows = [
    #("a window of one stackable item", [stack], Ok(stack)),
    #(
      "the first item that stacks, past one that holds only one",
      [single, stack],
      Ok(stack),
    ),
    #(
      "the first of two that stack",
      [
        stack,
        window_item(unique_id: 3, kind: 0, entry_id: 14_838, stock_count: 0),
      ],
      Ok(stack),
    ),
    #("a window of items that hold one each", [single], Error(Nil)),
    #("an empty window", [], Error(Nil)),
    #(
      "an entry that is a spell is not an item, though its id is a stackable item's",
      [window_item(unique_id: 4, kind: 4, entry_id: 14_838, stock_count: 0)],
      Error(Nil),
    ),
    #(
      "a stock of 2 cannot be bought 3 times",
      [window_item(unique_id: 5, kind: 0, entry_id: 14_838, stock_count: 2)],
      Error(Nil),
    ),
    #(
      "a stock of 3 can",
      [window_item(unique_id: 6, kind: 0, entry_id: 14_838, stock_count: 3)],
      Ok(window_item(unique_id: 6, kind: 0, entry_id: 14_838, stock_count: 3)),
    ),
    #(
      "an item with no Item2 row cannot be known to stack",
      [
        window_item(
          unique_id: 7,
          kind: 0,
          entry_id: 999_999_999,
          stock_count: 0,
        ),
      ],
      Error(Nil),
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, window, expected) = row
    assert load_wait.buyer_item(window:, max_stack:, buys: 3) == expected
      as reason
  })
}

/// A probe with the unit, the steps it sent (each at the microsecond 1,000 times the step) and
/// the moves it read, each as the unit, the step and the microsecond of its receipt.
fn probe(
  unit_id unit_id: Int,
  sent sent: List(Int),
  seen seen: List(#(Int, Int, Int)),
) -> Probed {
  Probed(
    unit_id:,
    sent_us: dict.from_list(list.map(sent, fn(step) { #(step, step * 1000) })),
    seen:,
  )
}

pub fn a_move_is_a_delay_at_a_buyer_only_from_a_mover_and_the_moves_expected_are_the_movers_sends_times_the_buyers_test() -> Nil {
  use <- owned_test.run(5000)
  let mover_one = probe(unit_id: 10, sent: [1, 2], seen: [])
  let mover_two = probe(unit_id: 20, sent: [1], seen: [])
  // Each buyer read the movers' moves, 7 ms after each was sent, and a move of the other buyer's
  // unit 40, which a buyer never sends but a probe's own list would hold.
  let reads = [#(10, 1, 7000), #(10, 2, 9000), #(20, 1, 8000), #(40, 1, 5000)]
  let buyer_one = probe(unit_id: 30, sent: [], seen: reads)
  let buyer_two = probe(unit_id: 40, sent: [], seen: reads)
  let delays =
    load_move_delay.delays_to(viewers: [buyer_one, buyer_two], from: [
      mover_one,
      mover_two,
    ])
  assert list.sort(delays.microseconds, by: int.compare)
    == [6000, 6000, 7000, 7000, 7000, 7000]
    as "each buyer's read of a mover's move is a delay, and a buyer's unit is no sender"
  assert delays.expected == 6
    as "the movers sent 3 moves in all, to each of 2 buyers"
}

// ---- the mailbox age ----

/// Processes to name in the samples: each is a different pid, and none runs.
fn pids() -> #(Pid, Pid) {
  #(process.spawn_unlinked(fn() { Nil }), process.spawn_unlinked(fn() { Nil }))
}

/// The messages `hashes` waiting in the mailbox of `pid`.
fn waiting(pid pid: Pid, hashes hashes: List(Int)) -> load_queue.Mailbox {
  Mailbox(pid:, queued: list.length(hashes), read: Hashes(hashes))
}

/// A sample at `at_ms` of these mailboxes.
fn sample(
  at_ms at_ms: Int,
  mailboxes mailboxes: List(load_queue.Mailbox),
) -> load_queue.MailboxSample {
  MailboxSample(at_ms:, found: 2, mailboxes:)
}

/// The ages of the samples of connections.
fn ages_of(samples samples: List(load_queue.MailboxSample)) -> load_queue.Ages {
  load_queue.ages(mailboxes: Mailboxes(kind: "connection", samples:))
}

pub fn a_message_that_stays_at_the_head_across_samples_is_as_old_as_the_first_sample_it_was_seen_in_to_the_last_test() -> Nil {
  use <- owned_test.run(5000)
  let #(connection, _) = pids()
  let ages =
    ages_of(
      samples: list.map([0, 10, 20, 30], fn(at_ms) {
        sample(at_ms:, mailboxes: [waiting(pid: connection, hashes: [7])])
      }),
    )
  assert ages.ages_ms == [0, 10, 20, 30]
    as "the message first seen at 0 is 0, 10, 20 and 30 ms old at the four samples"
}

pub fn a_message_taken_between_samples_gives_the_new_head_the_age_from_its_own_first_sample_test() -> Nil {
  use <- owned_test.run(5000)
  let #(connection, _) = pids()
  let at = fn(at_ms, hashes) {
    sample(at_ms:, mailboxes: [waiting(pid: connection, hashes:)])
  }
  let ages =
    ages_of(samples: [
      at(0, [1]),
      at(10, [1, 2]),
      at(20, [2, 3]),
      at(30, [3]),
    ])
  assert ages.ages_ms == [0, 10, 10, 10]
    as "message 1 is 0 and 10 ms old; 2 arrived at 10 and is the head at 20, 10 ms old; 3 arrived at 20 and is the head at 30, 10 ms old"
  let middle = ages_of(samples: [at(0, [1, 2, 3]), at(10, [1, 3]), at(20, [3])])
  assert middle.ages_ms == [0, 10, 20]
    as "a message taken from the middle (a selective receive) leaves the others their first sample"
}

pub fn two_equal_messages_in_a_row_are_two_messages_and_not_one_that_never_left_test() -> Nil {
  use <- owned_test.run(5000)
  let #(connection, _) = pids()
  let tick = 42
  let at = fn(at_ms, hashes) {
    sample(at_ms:, mailboxes: [waiting(pid: connection, hashes:)])
  }
  let ages =
    ages_of(samples: [at(0, [tick]), at(10, [tick, tick]), at(20, [tick])])
  assert ages.ages_ms == [0, 10, 10]
    as "the first tick is taken, so the head at 20 is the tick that arrived at 10, 10 ms old, and not the tick of 0, 20 ms old"
}

pub fn a_sample_over_the_read_cap_is_counted_unread_and_has_no_age_test() -> Nil {
  use <- owned_test.run(5000)
  let #(connection, _) = pids()
  let over = load_queue.read_cap + 1
  let ages =
    ages_of(samples: [
      sample(at_ms: 0, mailboxes: [
        Mailbox(pid: connection, queued: over, read: Unread),
      ]),
      sample(at_ms: 10, mailboxes: [waiting(pid: connection, hashes: [1, 2])]),
      sample(at_ms: 20, mailboxes: [
        Mailbox(pid: connection, queued: over + 1000, read: Unread),
      ]),
    ])
  assert ages.unread == 2 as "two samples were over the cap"
  assert ages.ages_ms == [0]
    as "only the read sample has an age, and its messages are first seen then"
  assert ages.longest_queue == over + 1000
    as "an unread queue still counts as a queue"
}

pub fn a_process_that_ends_between_samples_keeps_the_ages_of_its_last_sample_and_adds_none_test() -> Nil {
  use <- owned_test.run(5000)
  let #(one, other) = pids()
  let ages =
    ages_of(samples: [
      sample(at_ms: 0, mailboxes: [
        waiting(pid: one, hashes: [1]),
        waiting(pid: other, hashes: [9]),
      ]),
      sample(at_ms: 10, mailboxes: [waiting(pid: one, hashes: [1])]),
      sample(at_ms: 20, mailboxes: [waiting(pid: one, hashes: [1])]),
    ])
  assert ages.ages_ms == [0, 0, 10, 20]
    as "the process that ended after the first sample has its one age, 0, and none after"
}

pub fn the_age_percentile_is_the_nearest_rank_over_the_samples_that_hold_a_queue_test() -> Nil {
  use <- owned_test.run(5000)
  let #(connection, _) = pids()
  // One message that waits for the whole run, in 100 samples 10 ms apart: ages 0, 10 ... 990.
  let waiting_run =
    ages_of(
      samples: list.map(
        list.reverse(
          int.range(from: 0, to: 100, with: [], run: fn(all, index) {
            [index, ..all]
          }),
        ),
        fn(index) {
          sample(at_ms: index * 10, mailboxes: [
            waiting(pid: connection, hashes: [1]),
          ])
        },
      ),
    )
  assert load_queue.age_p99_ms(ages: waiting_run) == Ok(980)
    as "the nearest rank of 100 samples at 99% is the 99th, 980 ms"
  let some_idle =
    ages_of(samples: [
      sample(at_ms: 0, mailboxes: []),
      sample(at_ms: 10, mailboxes: [waiting(pid: connection, hashes: [1])]),
      sample(at_ms: 20, mailboxes: [waiting(pid: connection, hashes: [1])]),
      sample(at_ms: 30, mailboxes: []),
    ])
  assert some_idle.ages_ms == [0, 10]
    as "a sample with no queue has no age and is not one of the samples the rank is over"
  assert load_queue.age_p99_ms(ages: some_idle) == Ok(10)
  let none =
    ages_of(samples: [
      sample(at_ms: 0, mailboxes: []),
      sample(at_ms: 10, mailboxes: []),
    ])
  assert load_queue.age_p99_ms(ages: none) == Error(Nil)
    as "a run with no queued sample has no 99th percentile"
  assert list.any(
    load_queue.mailbox_lines(
      mailboxes: Mailboxes(kind: "connection", samples: [
        sample(at_ms: 0, mailboxes: []),
      ]),
    ),
    string.contains(_, "no sample held a queue"),
  )
    as "and the lines say so"
}

pub fn the_mailbox_lines_print_the_longest_queue_the_p99_and_longest_age_and_the_unread_count_test() -> Nil {
  use <- owned_test.run(5000)
  let #(one, other) = pids()
  let mailboxes =
    Mailboxes(kind: "connection", samples: [
      sample(at_ms: 0, mailboxes: [
        waiting(pid: one, hashes: [1]),
        Mailbox(pid: other, queued: 6000, read: Unread),
      ]),
      sample(at_ms: 10, mailboxes: [waiting(pid: one, hashes: [1, 2])]),
      sample(at_ms: 20, mailboxes: []),
    ])
  assert load_queue.mailbox_lines(mailboxes:)
    == [
      "the connections' message queue: longest 6000, mean 2000.7 over 3 samples",
      "the connections' message age: p99 10 ms, longest 10 ms over 2 samples with a queue; 1 samples over 5,000 queued, not read",
    ]
    as "the longest queue and the mean of each sample's longest, the age and the unread count, by kind"
  assert load_queue.mailbox_lines(
      mailboxes: Mailboxes(..mailboxes, kind: "unit"),
    )
    == [
      "the units' message queue: longest 6000, mean 2000.7 over 3 samples",
      "the units' message age: p99 10 ms, longest 10 ms over 2 samples with a queue; 1 samples over 5,000 queued, not read",
    ]
    as "the kind names the processes read"
}

/// Sends `message` to `pid` as a process does, with no subject.
@external(erlang, "erlang", "send")
fn raw_send(pid: Pid, message: a) -> a

pub fn the_connection_finder_raises_for_a_listener_that_is_not_running_and_does_not_read_it_as_no_connections_test() -> Nil {
  use <- owned_test.run(5000)
  // No listener runs under this name: a test that started one would be a whole-server test
  // (`code_rule/whole_server_rule`), so the finder's own reading of a live listener is the run's.
  // `ranch:procs` raises badarg (`ranch_server:get_listener_sup`) for a listener it does not know.
  let finder = load_queue.connections(process.new_name("no_listener"))
  assert finder.kind == "connection" as "the finder reads connections"
  assert result.is_error(exception.rescue(finder.find))
    as "a listener that is not running is an error, not a run with no connections"
}

pub fn a_sampler_whose_finder_fails_fails_the_stop_with_the_finders_cause_and_does_not_wait_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let finder =
    Finder(kind: "connection", find: fn() {
      panic as "the finder named no listener"
    })
  let sampler =
    load_queue.start_mailboxes(finder:, read_cap: load_queue.read_cap)
  let stopped =
    exception.rescue(fn() { load_queue.stop_mailboxes(finder:, sampler:) })
  let assert Error(exception.Errored(raised)) = stopped
    as "the failed sampler fails the stop"
  assert string.contains(
    ask_support.panic_message(raised),
    "the finder named no listener",
  )
    as "and the failure carries the finder's cause"
}

pub fn a_sampler_stops_with_its_own_samples_whatever_other_samplers_run_in_the_node_test() -> Nil {
  use <- owned_test.run(60_000)
  // Tests of one node start samplers at the same time: the stop of the first must not take the
  // second's place, nor wait for a sampler that another stop has already ended.
  let failing =
    Finder(kind: "failing", find: fn() { panic as "the first finder failed" })
  let other = Finder(kind: "other", find: fn() { [] })
  let failing_sampler = load_queue.start_mailboxes(finder: failing, read_cap: 0)
  let other_sampler = load_queue.start_mailboxes(finder: other, read_cap: 0)
  let sampled = load_queue.stop_mailboxes(finder: other, sampler: other_sampler)
  assert sampled.kind == "other" as "the second sampler stops with its samples"
  let stopped =
    exception.rescue(fn() {
      load_queue.stop_mailboxes(finder: failing, sampler: failing_sampler)
    })
  let assert Error(exception.Errored(raised)) = stopped
    as "the first sampler's stop fails with its finder's failure"
  assert string.contains(
    ask_support.panic_message(raised),
    "the first finder failed",
  )
    as "carrying its cause"
}

pub fn the_connection_finder_reads_the_game_listeners_connections_and_a_sample_names_the_kind_it_read_test() -> Nil {
  use <- owned_test.run(30_000)
  // The finder lists two processes: one holds two messages that nothing takes, the other none.
  let done = process.new_subject()
  let holder = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let quiet = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let _one = raw_send(holder, "first")
  let _two = raw_send(holder, "second")
  let finder = Finder(kind: "connection", find: fn() { [holder, quiet] })
  let sampler =
    load_queue.start_mailboxes(finder:, read_cap: load_queue.read_cap)
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  process.send(done, Nil)
  process.send(done, Nil)
  assert sampled.kind == "connection" as "the sample names the kind it read"
  let assert [MailboxSample(found:, mailboxes:, ..), ..] = sampled.samples
    as "the sampler takes a sample at once"
  assert found == 2 as "it found both processes, one with no queue"
  let assert [Mailbox(pid:, queued: 2, read: Hashes(hashes))] = mailboxes
    as "only the process with a queue is listed, with its two messages read"
  assert pid == holder as "and it is the one that holds them"
  assert list.unique(hashes) |> list.length == 2
    as "the two different messages have two different hashes"
}

pub fn the_unit_finder_reads_every_member_of_the_unit_registry_and_a_sample_names_the_kind_unit_test() -> Nil {
  use <- owned_test.run(30_000)
  // Two units are members of two groups of the registry, each by its address; a process that is
  // in no group is no unit. The finder lists the two, each once.
  let units = unit_registry.new()
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(unit_registry.supervised(units))
    |> supervisor.start
    as "the unit registry started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let done = process.new_subject()
  let first = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let second = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let outsider = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let scope = unit_registry.scope(units)
  group_registry.join(
    scope,
    step.Unit(address: map_support.address(number: 1)),
    first,
  )
  group_registry.join(
    scope,
    step.Unit(address: map_support.address(number: 2)),
    second,
  )
  let finder = load_queue.units(units)
  assert finder.kind == "unit" as "a sample of this finder names the kind unit"
  let found = finder.find()
  assert list.length(found) == 2
    && list.contains(found, first)
    && list.contains(found, second)
    && !list.contains(found, outsider)
    as "the finder lists the members of every group and not the process that is in none"
  process.send(done, Nil)
  process.send(done, Nil)
  process.send(done, Nil)
}

pub fn the_unit_queue_sampler_reads_each_units_queue_length_and_message_age_and_prints_the_p99_test() -> Nil {
  use <- owned_test.run(30_000)
  // Two units of the registry hold three messages and one that nothing takes: the sampler
  // reads each unit's queue length and its messages, a unit with none listed.
  let units = unit_registry.new()
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(unit_registry.supervised(units))
    |> supervisor.start
    as "the unit registry started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let done = process.new_subject()
  let busy = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let light = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let idle = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let scope = unit_registry.scope(units)
  list.each([#(1, busy), #(2, light), #(3, idle)], fn(unit) {
    group_registry.join(
      scope,
      step.Unit(address: map_support.address(number: unit.0)),
      unit.1,
    )
  })
  list.each(["a", "b", "c"], fn(message) {
    let _sent = raw_send(busy, message)
    Nil
  })
  let _sent = raw_send(light, "d")
  let finder = load_queue.units(units)
  let sampler =
    load_queue.start_mailboxes(finder:, read_cap: load_queue.read_cap)
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  list.each([busy, light, idle], fn(_) { process.send(done, Nil) })
  let assert [MailboxSample(found: 3, mailboxes:, ..), ..] = sampled.samples
    as "the sampler takes a sample at once and finds the three units"
  assert list.sort(
      list.map(mailboxes, fn(mailbox) { mailbox.queued }),
      int.compare,
    )
    == [1, 3]
    as "each unit with a queue is listed with its queue length, and the idle unit is not"
  // The ages, from planted samples of the kind the finder names: the head of a mailbox is as
  // old as the sample it was first seen in (`load_queue.ages`). Unit A holds [10, 11, 12] to the
  // second sample and loses the front by the third (head 11, first seen at 0); unit B's head is
  // replaced at the second sample and stays to the third.
  let #(a, b) = pids()
  let ages =
    load_queue.ages(
      mailboxes: Mailboxes(kind: finder.kind, samples: [
        sample(at_ms: 0, mailboxes: [
          waiting(pid: a, hashes: [10, 11, 12]),
          waiting(pid: b, hashes: [20]),
        ]),
        sample(at_ms: 500, mailboxes: [
          waiting(pid: a, hashes: [10, 11, 12]),
          waiting(pid: b, hashes: [21]),
        ]),
        sample(at_ms: 1000, mailboxes: [
          waiting(pid: a, hashes: [11, 12, 13]),
          waiting(pid: b, hashes: [21]),
        ]),
      ]),
    )
  assert list.sort(ages.ages_ms, int.compare) == [0, 0, 0, 500, 500, 1000]
    as "the age of each mailbox's head at each sample: A 0, 500, 1000 and B 0, 0, 500"
  assert load_queue.age_p99_ms(ages:) == Ok(1000)
    as "the p99 by the nearest rank over six ages is the largest"
  assert load_queue.mailbox_lines(
      mailboxes: Mailboxes(kind: finder.kind, samples: [
        sample(at_ms: 0, mailboxes: [waiting(pid: a, hashes: [10, 11, 12])]),
        sample(at_ms: 1000, mailboxes: [waiting(pid: a, hashes: [10, 11, 12])]),
      ]),
    )
    == [
      "the units' message queue: longest 3, mean 3.0 over 2 samples",
      "the units' message age: p99 1000 ms, longest 1000 ms over 2 samples with a queue; 0 samples over 5,000 queued, not read",
    ]
    as "the run prints the units' queue and the p99 of the age of their heads"
}

pub fn a_read_cap_of_zero_lists_a_queue_by_its_length_and_reads_none_of_its_messages_test() -> Nil {
  use <- owned_test.run(30_000)
  let done = process.new_subject()
  let holder = process.spawn_unlinked(fn() { process.receive_forever(done) })
  let _one = raw_send(holder, "first")
  let finder = Finder(kind: "connection", find: fn() { [holder] })
  let sampler = load_queue.start_mailboxes(finder:, read_cap: 0)
  let sampled = load_queue.stop_mailboxes(finder:, sampler:)
  process.send(done, Nil)
  let assert [
    MailboxSample(mailboxes: [Mailbox(queued: 1, read: Unread, ..)], ..),
    ..
  ] = sampled.samples
    as "the one message is counted and not copied out"
  Nil
}

pub fn the_fewest_processes_found_in_a_sample_is_the_minimum_over_the_samples_and_none_for_no_sample_test() -> Nil {
  use <- owned_test.run(5000)
  let found = fn(counts) {
    ages_of(
      samples: list.index_map(counts, fn(count, index) {
        MailboxSample(at_ms: index * 10, found: count, mailboxes: [])
      }),
    ).fewest_found
  }
  assert found([104, 104, 103, 104]) == 103
    as "the sample that found one fewer sets it"
  assert found([0, 104]) == 0 as "a sample that found none sets it to none"
  assert found([]) == 0 as "no sample found nothing"
}

// ---- the arguments ----

pub fn the_wait_runs_arguments_are_players_nowait_and_the_two_baselines_and_anything_else_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let accepted = [
    #(
      "none: 100 players, locked, no baselines",
      [],
      Run(100, True, True, None, None),
    ),
    #("a number of players", ["50"], Run(50, True, True, None, None)),
    #("nowait", ["100", "nowait"], Run(100, False, True, None, None)),
    #(
      "the delay's baseline, in ms with a decimal point, kept in microseconds",
      ["100", "34.7"],
      Run(100, True, True, Some(34_700), None),
    ),
    #(
      "both baselines, the mailbox age's in ms",
      ["100", "34.7", "12.0"],
      Run(100, True, True, Some(34_700), Some(12)),
    ),
    #(
      "nowait before the baselines",
      ["200", "nowait", "34.7", "12.0"],
      Run(200, False, True, Some(34_700), Some(12)),
    ),
    #("noage: length only", ["100", "noage"], Run(100, True, False, None, None)),
    #(
      "nowait and noage before the baselines",
      ["100", "nowait", "noage", "34.7"],
      Run(100, False, False, Some(34_700), None),
    ),
  ]
  list.each(accepted, fn(row) {
    let #(reason, arguments, expected) = row
    assert load_wait.run_of(arguments) == Ok(expected) as reason
  })
  let refused = [
    #("a word for the players", ["many"]),
    #("no players, only nowait", ["nowait"]),
    #("0 players", ["0"]),
    #("a negative number of players", ["-5"]),
    #("a word that is none of them", ["100", "locked"]),
    #("a baseline with no decimal point", ["100", "35"]),
    #("nowait twice", ["100", "nowait", "nowait"]),
    #("noage twice", ["100", "noage", "noage"]),
    #("noage before nowait", ["100", "noage", "nowait"]),
    #("a third baseline", ["100", "1.5", "2.5", "3.5"]),
    #("casting, which this run has no scene for", ["100", "casting"]),
  ]
  list.each(refused, fn(row) {
    let #(reason, arguments) = row
    assert result.is_error(load_wait.run_of(arguments)) as reason
  })
}
