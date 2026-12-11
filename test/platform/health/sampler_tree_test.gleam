//// The sampler's counts of the supervisors it watches: real factory supervisors (the kind the
//// server's store, writers, creatures, units and maps are), a sampler the test drives tick by
//// tick, and the report the sampler wrote read back. The dashboard is a development tool, so the
//// client has no say: the evidence is OTP's `supervisor.erl` (:1213-1224 a factory supervisor's
//// count, :2262-2300 its private restart history), `gen.erl:252-257` (a call's alias) and the
//// measurements of the sampler-tree step, named in each test.

import genesis_prime
import genesis_prime/platform/health/health.{type Tick, Tick, Watched}
import genesis_prime/platform/health/tree.{type Key, type Tree, Counted}
import gleam/dict
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import root/ask_support
import support/driven_time
import support/event_wait
import support/factory_support.{type FactoryName}
import support/health_support
import support/login_support
import support/mailbox_support
import support/recording_support
import tools/dashboard/host
import tools/dashboard/host_reading
import tools/open_wait
import tools/owned_test

/// The tree of answered entries: each key with its active children and restarts.
fn answered(entries: List(#(Key, Int, Int))) -> Option(Tree) {
  Some(
    dict.from_list(
      list.map(entries, fn(entry) {
        #(entry.0, Some(Counted(active: entry.1, restarts: entry.2)))
      }),
    ),
  )
}

/// The tree of five entries, none with children, with these restarts in the report's order:
/// store, writers, creatures, units, maps.
fn restarts(
  store store: Int,
  writers writers: Int,
  creatures creatures: Int,
  units units: Int,
  maps maps: Int,
) -> Option(Tree) {
  answered([
    #(tree.Store, 0, store),
    #(tree.Writers, 0, writers),
    #(tree.Creatures, 0, creatures),
    #(tree.Units, 0, units),
    #(tree.Maps, 0, maps),
  ])
}

/// The five names of the server's factory supervisors, as the tests name them.
type Names {
  Names(
    store: FactoryName,
    writers: FactoryName,
    creatures: FactoryName,
    units: FactoryName,
    maps: FactoryName,
  )
}

fn new_names() -> Names {
  Names(
    store: factory_support.new_name("store"),
    writers: factory_support.new_name("writers"),
    creatures: factory_support.new_name("creatures"),
    units: factory_support.new_name("units"),
    maps: factory_support.new_name("maps"),
  )
}

/// The five watched, in the report's order, each by the name the server gives it.
fn watched_by(names: Names) -> List(health.Watched) {
  [
    health.watch(tree.Store, names.store),
    health.watch(tree.Writers, names.writers),
    health.watch(tree.Creatures, names.creatures),
    health.watch(tree.Units, names.units),
    health.watch(tree.Maps, names.maps),
  ]
}

/// A watch of `key` by `name` that, each time it finds the process that holds the name, tells the
/// test (which owns `asked`) and waits until the test answers on the subject it was given, so the
/// test decides what happens to the process between the sampler's find and its call.
fn watched_with_a_pause(
  key key: Key,
  name name: FactoryName,
  asked asked: Subject(#(Pid, Subject(Nil))),
) -> health.Watched {
  Watched(key:, find: fn() {
    case process.named(name) {
      Ok(pid) -> {
        let answer = process.new_subject()
        process.send(asked, #(pid, answer))
        process.receive_forever(answer)
        Ok(pid)
      }
      Error(Nil) -> Error(Nil)
    }
  })
}

/// Source: `supervisor.erl:1213-1224` (a factory supervisor reports its active children and a
/// `specs` of 1); the issue's measurement (`count_children` of 2,400 temporary children, 0 us
/// median and 32 us worst). The supervisors start after the sampler's first tick, which finds no
/// process under any name.
pub fn a_supervisor_that_starts_after_the_first_tick_shows_not_answering_and_then_its_children_with_no_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let names = new_names()
    let rig =
      health_support.rig(folder:)
      |> health_support.watching(watched_by(names), bound_ms: 60_000)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    assert health_support.tree_of(rig) == Some(health_support.all_null())
      as "five null entries at the first tick: no supervisor is started"

    let _parents =
      factory_support.start(
        supervisor.OneForOne,
        intensity: 3,
        period: 10,
        names: [
          names.store,
          names.writers,
          names.creatures,
          names.units,
          names.maps,
        ],
      )
    factory_support.fill(names.store, children: 1)
    factory_support.fill(names.writers, children: 2)
    factory_support.fill(names.creatures, children: 2400)
    factory_support.fill(names.units, children: 3)
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 20, total: 200),
      )
    assert health_support.tree_of(rig)
      == answered([
        #(tree.Store, 1, 0),
        #(tree.Writers, 2, 0),
        #(tree.Creatures, 2400, 0),
        #(tree.Units, 3, 0),
        #(tree.Maps, 0, 0),
      ])
      as "the next tick counts each supervisor, 2400 children of the creatures among them, with no restart"
    Nil
  })
}

/// Source: OTP's restart strategies (`supervisor.erl`: `rest_for_one` restarts the child that
/// ended and the ones started after it; `one_for_one` only the one; more restarts than the
/// intensity in the period end the supervisor); the issue's "killed child ... within two
/// samples": each restart is seen by the first tick after the replacements run. The world's three
/// are in the order of `server.gleam:824-850` under a `rest_for_one` parent of 3 in 10 s, the
/// store and writers under a `one_for_one` parent of the same limits. A kill, the wait for the
/// replacements and a tick take milliseconds, but the parents here have a period of an hour, so
/// a slow run cannot let a restart age out of it and keep the parent alive past its fourth.
pub fn a_killed_named_supervisor_shows_a_restart_within_two_samples_and_so_does_each_sibling_a_rest_for_one_parent_restarts_with_it_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let names = new_names()
    let _world =
      factory_support.start(
        supervisor.RestForOne,
        intensity: 3,
        period: 3600,
        names: [names.creatures, names.units, names.maps],
      )
    let _plain =
      factory_support.start(
        supervisor.OneForOne,
        intensity: 3,
        period: 3600,
        names: [names.store, names.writers],
      )
    let rig =
      health_support.rig(folder:)
      |> health_support.watching(watched_by(names), bound_ms: 60_000)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    assert health_support.tree_of(rig)
      == restarts(store: 0, writers: 0, creatures: 0, units: 0, maps: 0)
      as "control: all five answer and none was restarted"

    // Kill the creatures: they, the units and the maps are replaced together.
    let units = factory_support.pid_of(names.units)
    let maps = factory_support.pid_of(names.maps)
    let killed = factory_support.kill(names.creatures)
    let _replacement = factory_support.restarted(names.creatures, killed:)
    let _replacement = factory_support.restarted(names.units, killed: units)
    let _replacement = factory_support.restarted(names.maps, killed: maps)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 20, total: 200),
      )
    assert health_support.tree_of(rig)
      == restarts(store: 0, writers: 0, creatures: 1, units: 1, maps: 1)
      as "killing the creatures shows a restart for the creatures, the units and the maps"

    // Kill the units: they and the maps after them are replaced, the creatures before them not.
    let maps = factory_support.pid_of(names.maps)
    let killed = factory_support.kill(names.units)
    let _replacement = factory_support.restarted(names.units, killed:)
    let _replacement = factory_support.restarted(names.maps, killed: maps)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 30, total: 300),
      )
    assert health_support.tree_of(rig)
      == restarts(store: 0, writers: 0, creatures: 1, units: 2, maps: 2)
      as "killing the units adds one for the units and the maps, none for the creatures"

    // Kill the store under the other parent: only it is replaced, and twice with a tick between
    // shows 2.
    let killed = factory_support.kill(names.store)
    let _replacement = factory_support.restarted(names.store, killed:)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 40, total: 400),
      )
    assert health_support.tree_of(rig)
      == restarts(store: 1, writers: 0, creatures: 1, units: 2, maps: 2)
      as "killing the store shows 1 for the store alone"
    let killed = factory_support.kill(names.store)
    let _replacement = factory_support.restarted(names.store, killed:)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 50, total: 500),
      )
    assert health_support.tree_of(rig)
      == restarts(store: 2, writers: 0, creatures: 1, units: 2, maps: 2)
      as "killed twice with a tick between shows 2"

    // The third kill of each parent is its last allowed; the maps and the store now have 3.
    let killed = factory_support.kill(names.maps)
    let _replacement = factory_support.restarted(names.maps, killed:)
    let killed_store = factory_support.kill(names.store)
    let _replacement =
      factory_support.restarted(names.store, killed: killed_store)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 60, total: 600),
      )
    assert health_support.tree_of(rig)
      == restarts(store: 3, writers: 0, creatures: 1, units: 2, maps: 3)
      as "the third kill of each parent is still within its limit"

    // The fourth kill of each parent in the period ends it, with its children: nothing holds a
    // name, so every entry is null and the sampler goes on.
    let _killed = factory_support.kill(names.maps)
    factory_support.gone([names.creatures, names.units, names.maps])
    let _killed = factory_support.kill(names.store)
    factory_support.gone([names.store, names.writers])
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 70, total: 700),
      )
    assert health_support.tree_of(rig) == Some(health_support.all_null())
      as "the fourth kill in 10 s ends each parent, and every entry is null"
    let _record = health_support.whole_record(rig, seq: 7, generation: 1)
    Nil
  })
}

/// Source: `gen.erl` (a call with a timeout exits with `timeout`; the sampler turns it into
/// "not answering"); the issue's stated rules: a name found whose call gives no answer still
/// updates the last pid and the tally, so the entry is null at that tick and the next answered
/// tick shows the change. The bound passes in through the settings (300 ms, a bound the test needs
/// for the calls that time out), so the test names no clock; the suspended supervisor is the call
/// that gets no answer, and a watch of the test's own (`watched_with_a_pause`) decides what
/// happens to the process between the sampler's find and its call.
pub fn a_supervisor_that_is_suspended_ended_or_unnamed_shows_not_answering_within_the_bound_and_the_sampler_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let creatures = factory_support.new_name("creatures")
    let nobody = factory_support.new_name("nobody")
    let asked = process.new_subject()
    let rig =
      health_support.rig(folder:)
      |> health_support.watching(
        [
          watched_with_a_pause(key: tree.Creatures, name: creatures, asked:),
          health.watch(tree.Maps, nobody),
        ],
        bound_ms: 300,
      )
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    assert health_support.tree_of(rig)
      == Some(dict.from_list([#(tree.Creatures, None), #(tree.Maps, None)]))
      as "the first tick finds no process under either name"

    let _parent =
      factory_support.start(
        supervisor.OneForOne,
        intensity: 3,
        period: 10,
        names: [creatures],
      )
    let sampler = tick_leaving(rig, sampler, asked)
    assert health_support.tree_of(rig)
      == Some(
        dict.from_list([
          #(tree.Creatures, Some(Counted(active: 0, restarts: 0))),
          #(tree.Maps, None),
        ]),
      )
      as "control: the creatures answer, and the name nobody holds is null"

    // Suspended: the call gets no answer within the bound, the report is written, and the next
    // tick after the resume counts again with the same process and no restart.
    let first = factory_support.pid_of(creatures)
    let sampler =
      ask_support.while_suspended(process: first, body: fn() {
        tick_leaving(rig, sampler, asked)
      })
    assert health_support.tree_of(rig)
      == Some(dict.from_list([#(tree.Creatures, None), #(tree.Maps, None)]))
      as "a suspended supervisor is null within the bound"
    let _record = health_support.whole_record(rig, seq: 3, generation: 1)
    let sampler = tick_leaving(rig, sampler, asked)
    assert health_support.tree_of(rig)
      == Some(
        dict.from_list([
          #(tree.Creatures, Some(Counted(active: 0, restarts: 0))),
          #(tree.Maps, None),
        ]),
      )
      as "after the resume the same process counts again, with no restart"

    // A supervisor whose call gets no answer and whose process then changes: null at that tick,
    // and the next answered tick shows the change.
    let assert True = ask_support.suspend_process(first)
    let sampler = tick_leaving(rig, sampler, asked)
    process.kill(first)
    let second = factory_support.restarted(creatures, killed: first)
    let sampler =
      ask_support.while_suspended(process: second, body: fn() {
        tick_leaving(rig, sampler, asked)
      })
    assert health_support.tree_of(rig)
      == Some(dict.from_list([#(tree.Creatures, None), #(tree.Maps, None)]))
      as "a supervisor found with a new process and no answer is null at that tick"
    let sampler = tick_leaving(rig, sampler, asked)
    assert health_support.tree_of(rig)
      == Some(
        dict.from_list([
          #(tree.Creatures, Some(Counted(active: 0, restarts: 1))),
          #(tree.Maps, None),
        ]),
      )
      as "the next answered tick shows the change the null tick saw"

    // Ended between the find and the call: the sampler found the process, the test ends it before
    // the call, and the tally already at 1 is kept.
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    process.send(sampler, Tick)
    let #(found, answer) =
      open_wait.received(asked, "the sampler's find of the creatures")
    assert found == second as "the sampler found the process the test knows"
    process.kill(found)
    event_wait.until("the found process has ended", fn() {
      !process.is_alive(found)
    })
    process.send(answer, Nil)
    let sampler = health_support.await_tick(rig)
    assert health_support.tree_of(rig)
      == Some(dict.from_list([#(tree.Creatures, None), #(tree.Maps, None)]))
      as "a supervisor that ended between the find and the call is null"
    let third = factory_support.restarted(creatures, killed: second)
    let _sampler = tick_leaving(rig, sampler, asked)
    assert factory_support.pid_of(creatures) == third
    assert health_support.tree_of(rig)
      == Some(
        dict.from_list([
          #(tree.Creatures, Some(Counted(active: 0, restarts: 2))),
          #(tree.Maps, None),
        ]),
      )
      as "the tally of the null tick was kept, and the replacement adds one"
    let _record = health_support.whole_record(rig, seq: 9, generation: 1)
    Nil
  })

  // The sampler's interval with the calls that time out: five calls at the bound add to the
  // period, and two such intervals in a row stay under the dashboard's stale rule, which forgives
  // one missed write.
  let settings =
    genesis_prime.with_health(
      settings: login_support.servers_settings_on(time: driven_time.new()),
      read: fn(_name) { Ok("/sittings/one") },
    )
  let assert Some(health.Settings(period_ms:, count_bound_ms:, supervisors:, ..)) =
    settings.health
    as "a folder gives the health report's settings"
  let names = list.length(supervisors)
  assert names == 5 as "five supervisors are watched"
  assert count_bound_ms * names < period_ms
    as "the bound times the names stays under the period"
  assert { period_ms + count_bound_ms * names } * 2 + host.interval_ms
    < host_reading.health_stale_after_ms
    as "two intervals of the period plus five bounds, and the poller's read, stay under the dashboard's stale rule"
}

/// Feeds the tick's reading, sends the tick and, when the sampler asks (a process holds the
/// creatures' name), lets its find go on without touching the process; waits until the tick has
/// ended. A tick takes one reading, so each needs its own.
fn tick_leaving(
  rig: health_support.Rig,
  sampler: Subject(Tick),
  asked: Subject(#(Pid, Subject(Nil))),
) -> Subject(Tick) {
  health_support.feed(rig, health_support.reading(active: 10, total: 100))
  process.send(sampler, Tick)
  let #(_found, answer) =
    open_wait.received(asked, "the sampler's find of the creatures")
  process.send(answer, Nil)
  health_support.await_tick(rig)
}

/// Source: `gen.erl:252-257` (OTP 29's call monitors through an alias that the caller drops when
/// the call times out, so the late reply is dropped when it comes); the issue's mechanism (the
/// sampler's call is bounded and a call that gave up leaves nothing in the sampler's mailbox, which
/// would otherwise grow by one message for each tick of a supervisor that answers late). The
/// supervisor is suspended by the test and resumed, the caller is the test's own process, whose
/// mailbox is counted before the call and after the supervisor's mailbox is settled, so no clock
/// is read.
pub fn a_count_that_times_out_leaves_no_late_reply_in_the_callers_mailbox_test() -> Nil {
  use <- owned_test.run(60_000)
  let creatures = factory_support.new_name("creatures")
  let _parent =
    factory_support.start(
      supervisor.OneForOne,
      intensity: 3,
      period: 10,
      names: [creatures],
    )
  factory_support.fill(creatures, children: 2)
  let supervisor_pid = factory_support.pid_of(creatures)
  assert health.children(supervisor_pid, bound_ms: 60_000) == Ok(2)
    as "control: a supervisor that answers gives its active children"

  // The test's own process is the caller, so its mailbox is the one a late reply would reach.
  let before = mailbox_support.queued(process.self())
  ask_support.while_suspended(process: supervisor_pid, body: fn() {
    assert health.children(supervisor_pid, bound_ms: 300) == Error(Nil)
      as "a suspended supervisor gives no answer within the bound"
  })
  let _settled = mailbox_support.settled(supervisor_pid)
  assert mailbox_support.queued(process.self()) == before
    as "the caller's mailbox is as it was once the supervisor has answered"
}
