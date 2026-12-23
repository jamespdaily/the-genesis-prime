//// The bound of a stop on the real tree, with the table lock held past it: two characters'
//// end saves wait for the lock, the server stops, and each connection keeps waiting for the
//// worker for the stop's budget, `connection_shutdown_ms` less `send_deadline_ms` (5,000 less
//// 2,000), counted from the exit it took. Then it logs the save as lost with persistence
//// unknown, ends the worker and ends, before the supervisor's kill at 5,000 ms. The four times
//// are read on the node's monotonic clock from the moment the exit is sent, `t0`:
//// - the log line of a connection comes at `t0` + 3,000 ms (the budget) or a little more:
////   the least is 2,990 ms (the exit is taken after it is sent, never before), the most
////   4,500 ms (the connection takes the exit in a few milliseconds; the rest is the test's
////   own slack);
//// - the connection's store worker is ended in the same window, with the stop's reason, while
////   the store's own supervisor is suspended, so no one but the connection can have ended it;
//// - the connection is down before `t0` + 5,000 ms, and not killed;
//// - the tree has ended after both connections have.
//// The test runs on the node's clock by design: no driven clock reaches the supervisor's exit,
//// its kill at the shutdown time or the store's lock, and the bound is the real 3,000 ms those
//// two settings leave.
//// The store's save is the character table's `update`; the lock on the table is the test's
//// (`table_lock_support`), released once both connections have ended. The save's answer never
//// comes, so each wait ends at its bound, not at an answer. The test's settings put the ask deadline beyond the test
//// (`login_support.settings`), so the bound is the stop's, not the ask's.

import bots/game_client
import genesis_prime/platform/step/runtime
import genesis_prime/root/server
import genesis_prime/shared/player/place_save
import gleam/bool
import gleam/erlang/process
import gleam/list
import gleam/string
import root/ask_support
import support/driven_time
import support/event_wait
import support/login_support
import support/mailbox_support
import support/stop_save_support
import support/supervisor_children
import support/table_lock_support
import tools/log_capture
import tools/open_wait
import tools/owned_test

/// The send deadline the connections are given, in milliseconds.
const send_deadline_ms = 2000

/// The time the supervisor gives a connection after its exit, in milliseconds.
const shutdown_ms = 5000

/// The stop's budget: the shutdown time less the send deadline.
const budget_ms = 3000

/// How early a connection's log line, and the end of its worker, may come after the exit is
/// sent: the exit is taken after it is sent, so they come the budget after that, less the
/// clock's reading error. A loaded machine only delays them, so this bound needs no margin
/// for load.
const least_ms = 2990

/// How late they may come: the budget, the exit's few milliseconds, and 1,500 ms for a loaded
/// machine, which may delay the connection's taking of the exit, the end of its wait and the
/// test's own receive. A machine that stalls the node for longer fails the test; the kill at
/// `shutdown_ms` is the outer limit.
const most_ms = 4500

/// What a connection or its store worker did, as the test saw it, and when on the node's clock.
type Event {
  Said(connection: Int, level: String, text: String, at_ms: Int)
  Ended(connection: Int, reason: process.ExitReason, at_ms: Int)
  WorkerEnded(connection: Int, reason: process.ExitReason, at_ms: Int)
}

/// A connection the test watches: its number, the lines it logs, the monitor of it and the
/// monitor of the store worker it waits for.
type Watched {
  Watched(
    connection: Int,
    lines: process.Subject(#(String, String)),
    monitor: process.Monitor,
    worker: process.Monitor,
  )
}

// Whole server: a stop that passes a periodic save's bound is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below holds the lines of the wait and of the end of one stop together
pub fn a_stop_with_the_lock_held_past_the_bound_logs_the_loss_and_ends_in_time_test() -> Nil {
  use <- owned_test.run(30_000)
  assert shutdown_ms - send_deadline_ms == budget_ms
    as "the settings' stop budget is the one the test counts"
  let time = driven_time.new()
  let started = started_with_the_stop_budget(time:)
  let first =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
  let second =
    stop_save_support.in_the_world(started:, number: 2, name: "Yan Vo")
  let connections = ask_support.connections_of(started.settings.game.listener)
  assert list.length(connections) == 2
    as "the game listener holds the two connections"
  let listened = listen(connections)
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.close(game: first.game)
  game_client.close(game: second.game)
  stop_save_support.await_waiting(
    pool: locks,
    statements: 2,
    what: "the two end saves wait for the character table's lock",
  )
  // The store's supervisor is suspended from here to the end of the connections, so no one
  // but a connection can end its worker: an end of the worker in the window is the
  // connection's own, at the bound. Its children are read first, for a suspended supervisor
  // answers no one.
  let store = store_of(started)
  let watched =
    watching(listened, among: supervisor_children.in_start_order(store))
  let t0 = ask_support.monotonic_ms()
  let #(tree, events) =
    ask_support.while_suspended(process: store, body: fn() {
      let tree = ask_support.begin_stop_tree(started.tree)
      #(
        tree,
        watch(watched, releasing: fn() { table_lock_support.release_lock(lock) }),
      )
    })
  let tree_reason =
    ask_support.ended(watched: tree, what: "the tree to end at its stop")
  stop_listening(listened)
  list.each([0, 1], fn(connection) {
    let said =
      list.filter(events, fn(event) {
        case event {
          Said(connection: of, level: "warning", text:, ..) ->
            of == connection && string.contains(text, "unknown")
          Said(..) | Ended(..) | WorkerEnded(..) -> False
        }
      })
    let assert [Said(at_ms:, text:, ..), ..] = said
      as "the connection logged a warning that says persistence is unknown"
    assert string.contains(text, "place")
      as "the warning names the save that is lost, the place"
    assert at_ms >= t0 + least_ms
      as "the wait did not end at the exit: it lasted the stop's budget"
    assert at_ms <= t0 + most_ms
      as "the wait ended at the bound, the budget after the exit"
  })
  list.each([0, 1], fn(connection) {
    let assert [WorkerEnded(reason:, at_ms:, ..)] =
      list.filter(events, fn(event) {
        case event {
          WorkerEnded(connection: of, ..) -> of == connection
          Said(..) | Ended(..) -> False
        }
      })
      as "the connection's store worker ended once"
    assert reason == ask_support.shutdown()
      as "the worker was ended as a stop ends one, with the reason shutdown"
    assert at_ms >= t0 + least_ms
      as "the worker was not ended at the exit: it was left running for the stop's budget"
    assert at_ms <= t0 + most_ms
      as "the worker was ended at the bound, the budget after the exit, with its supervisor suspended"
  })
  list.each([0, 1], fn(connection) {
    let assert [Ended(reason:, at_ms:, ..)] =
      list.filter(events, fn(event) {
        case event {
          Ended(connection: of, ..) -> of == connection
          Said(..) | WorkerEnded(..) -> False
        }
      })
      as "the connection ended once"
    assert reason != process.Killed
      as "the connection ended by itself, not by the supervisor's kill"
    assert at_ms < t0 + shutdown_ms
      as "the connection ended before the supervisor's kill"
  })
  assert tree_reason == ask_support.shutdown()
    as "the tree ended with the stop's reason, after both connections"
}

// Whole server: a stop that passes a periodic save's bound is a stop flow across the supervisor's exit, the connection's wait, the character and the store; no layer below holds the lines of the wait and of the end of one stop together
/// A periodic save still waiting when the stop's bound passes is lost with its persistence
/// unknown, and the end the stop then makes has no time left to save anything. Its line says
/// that, and no more: the store may still have committed the periodic save after the
/// connection stopped waiting, so a line that says the place was not saved would contradict
/// the first.
pub fn a_stop_that_passes_a_periodic_saves_bound_never_says_the_place_was_not_saved_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let started = started_with_the_stop_budget(time:)
  let _player =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
    |> stop_save_support.moved(time:)
    |> stop_save_support.guild_listed(time:)
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let listened = listen([connection])
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  // The clock's barrier waits for the connection to take a system message, which it takes only
  // after the save's answer, so the advance runs in a process of its own.
  let _advancing =
    process.spawn(fn() {
      driven_time.advance(time:, ms: place_save.save_period_ms)
    })
  stop_save_support.await_waiting(
    pool: locks,
    statements: 1,
    what: "the periodic save waits for the character table's lock",
  )
  let watched =
    watching(
      listened,
      among: supervisor_children.in_start_order(store_of(started)),
    )
  let tree = ask_support.begin_stop_tree(started.tree)
  let events =
    watch(watched, releasing: fn() { table_lock_support.release_lock(lock) })
  let _reason =
    ask_support.ended(watched: tree, what: "the tree to end at its stop")
  stop_listening(listened)
  let warnings =
    list.filter_map(events, fn(event) {
      case event {
        Said(level: "warning", text:, ..) -> Ok(text)
        Said(..) | Ended(..) | WorkerEnded(..) -> Error(Nil)
      }
    })
  assert list.any(warnings, string.contains(_, "unknown"))
    as "the periodic save's bound passed with its persistence unknown"
  assert list.any(warnings, string.contains(_, "no time was left"))
    as "the end that had no time to save says so"
  assert list.all(warnings, fn(text) { !string.contains(text, "was not saved") })
    as "no line says the place was not saved, though the periodic save may have committed"
}

/// A server whose stop gives a connection the budget of the constants above.
fn started_with_the_stop_budget(
  time time: driven_time.Time,
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      send_deadline_ms:,
      connection_shutdown_ms: shutdown_ms,
    )
  })
}

/// The store's supervisor.
fn store_of(started: login_support.Started) -> process.Pid {
  let assert Ok(store) = process.named(started.settings.store)
    as "the store's supervisor is running"
  store
}

/// A connection the test listens to: its number, its process, the lines it logs and the
/// capture that sends them.
type Listened {
  Listened(
    number: Int,
    pid: process.Pid,
    lines: process.Subject(#(String, String)),
    capture: log_capture.Capture,
  )
}

/// Starts listening to the lines of each connection, numbered from 0 in the order given.
fn listen(connections: List(process.Pid)) -> List(Listened) {
  list.index_map(connections, fn(pid, number) {
    let lines = process.new_subject()
    Listened(
      number:,
      pid:,
      lines:,
      capture: log_capture.start(from: pid, into: lines),
    )
  })
}

fn stop_listening(listened: List(Listened)) -> Nil {
  list.each(listened, fn(one) { log_capture.stop(one.capture) })
}

/// Watches each connection listened to: its lines, its end and the end of the store worker
/// it waits for, found among the store's running `workers`.
fn watching(
  listened: List(Listened),
  among workers: List(process.Pid),
) -> List(Watched) {
  list.map(listened, fn(one) {
    Watched(
      connection: one.number,
      lines: one.lines,
      monitor: process.monitor(one.pid),
      worker: process.monitor(store_worker_of(
        connection: one.pid,
        among: workers,
      )),
    )
  })
}

/// Everything the watched connections log, and how each connection and its store worker end,
/// in the order it reached the test, each with the node's clock when the test took it. It
/// takes events until every connection has ended, releases the table's lock, and takes events
/// until every worker has ended: a worker the connection did not end at the bound ends only
/// with the release, with another reason and later, so the test's assertions on the worker
/// fail instead of the test waiting on a worker held by the lock.
fn watch(
  watched: List(Watched),
  releasing release: fn() -> Nil,
) -> List(Event) {
  let selector =
    list.fold(watched, process.new_selector(), fn(selector, one) {
      selector
      |> process.select_map(one.lines, fn(line) {
        Said(
          connection: one.connection,
          level: line.0,
          text: line.1,
          at_ms: ask_support.monotonic_ms(),
        )
      })
      |> process.select_specific_monitor(one.monitor, fn(down) {
        Ended(
          connection: one.connection,
          reason: runtime.down_reason(down),
          at_ms: ask_support.monotonic_ms(),
        )
      })
      |> process.select_specific_monitor(one.worker, fn(down) {
        WorkerEnded(
          connection: one.connection,
          reason: runtime.down_reason(down),
          at_ms: ask_support.monotonic_ms(),
        )
      })
    })
  let connections_ended = fn(events) {
    list.count(events, fn(event) {
      case event {
        Ended(..) -> True
        Said(..) | WorkerEnded(..) -> False
      }
    })
    == list.length(watched)
  }
  let workers_ended = fn(events) {
    list.count(events, fn(event) {
      case event {
        WorkerEnded(..) -> True
        Said(..) | Ended(..) -> False
      }
    })
    == list.length(watched)
  }
  let events = take_until(selector:, events: [], done: connections_ended)
  release()
  take_until(selector:, events:, done: workers_ended)
  |> list.reverse
}

/// The store worker the connection waits for: the one of the store's running workers that the
/// connection monitors, once it does. The test's saves are the only running workers, so each
/// connection waits for one.
fn store_worker_of(
  connection connection: process.Pid,
  among workers: List(process.Pid),
) -> process.Pid {
  event_wait.until(
    "the connection to wait for one of the store's workers",
    fn() {
      list.any(workers, fn(worker) {
        list.contains(mailbox_support.monitored(connection), worker)
      })
    },
  )
  // The connection keeps its monitor of the worker until the worker ends, which the held
  // lock prevents, so what the wait showed holds here. The connection is not settled: it is
  // in its wait, which takes no system message.
  let assert Ok(worker) =
    list.find(workers, fn(worker) {
      list.contains(mailbox_support.monitored_by(worker), connection)
    })
    as "the connection waits for one store worker"
  worker
}

/// Takes events, newest first, until `done` holds of the ones taken, which it is asked
/// before each wait.
fn take_until(
  selector selector: process.Selector(Event),
  events events: List(Event),
  done done: fn(List(Event)) -> Bool,
) -> List(Event) {
  use <- bool.guard(when: done(events), return: events)
  take_until(
    selector:,
    events: [
      open_wait.selected(
        selector:,
        what: "a log line of a connection, or the end of a connection or of its store worker",
      ),
      ..events
    ],
    done:,
  )
}
