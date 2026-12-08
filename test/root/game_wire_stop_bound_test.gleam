//// The bound of a stop on the real tree, with the table lock held past it: two characters'
//// end saves wait for the lock, the server stops, and each connection keeps waiting for the
//// worker for the stop's budget, `connection_shutdown_ms` less `send_deadline_ms` (5,000 less
//// 2,000), counted from the exit it took. Then it logs the save as lost with persistence
//// unknown, ends the worker and ends, before the supervisor's kill at 5,000 ms. The three times
//// are read on the node's monotonic clock from the moment the exit is sent, `t0`:
//// - the log line of a connection comes at `t0` + 3,000 ms (the budget) or a little more:
////   the least is 2,990 ms (the exit is taken after it is sent, never before), the most
////   4,500 ms (the connection takes the exit in a few milliseconds; the rest is the test's
////   own slack);
//// - the connection is down before `t0` + 5,000 ms, and not killed;
//// - the tree has ended after both connections have.
//// The test runs on the node's clock by design: no driven clock reaches the supervisor's exit,
//// its kill at the shutdown time or the store's lock, and the bound is the real 3,000 ms those
//// two settings leave.
//// The store's save is the character table's `update`; the lock on the table is the test's
//// (`table_lock_support`). The save's answer never comes, so each wait ends at its bound, not at
//// an answer. The test's settings put the ask deadline beyond the test
//// (`login_support.settings`), so the bound is the stop's, not the ask's.

import bots/game_client
import genesis_prime/root/server
import gleam/erlang/process
import gleam/list
import gleam/string
import root/ask_support
import support/driven_time
import support/login_support
import support/stop_save_support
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

/// How early a connection's log line may come after the exit is sent: the exit is taken after
/// it is sent, so the line comes the budget after that, less the clock's reading error.
const least_ms = 2990

/// How late the line may come: the budget, the exit's few milliseconds, and the test's slack.
const most_ms = 4500

/// What a connection did, as the test saw it, and when on the node's clock.
type Event {
  Said(connection: Int, level: String, text: String, at_ms: Int)
  Ended(connection: Int, reason: process.ExitReason, at_ms: Int)
}

/// A connection the test watches: its number, the lines it logs and the monitor of it.
type Watched {
  Watched(
    connection: Int,
    lines: process.Subject(#(String, String)),
    monitor: process.Monitor,
  )
}

pub fn a_stop_with_the_lock_held_past_the_bound_logs_the_loss_and_ends_in_time_test() -> Nil {
  use <- owned_test.run(30_000)
  assert shutdown_ms - send_deadline_ms == budget_ms
    as "the settings' stop budget is the one the test counts"
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        send_deadline_ms:,
        connection_shutdown_ms: shutdown_ms,
      )
    })
  let first =
    stop_save_support.in_the_world(started:, number: 1, name: "Zed Qu")
  let second =
    stop_save_support.in_the_world(started:, number: 2, name: "Yan Vo")
  let connections = ask_support.connections_of(started.settings.game.listener)
  assert list.length(connections) == 2
    as "the game listener holds the two connections"
  let watched =
    list.index_map(connections, fn(connection, number) {
      let lines = process.new_subject()
      let capture = log_capture.start(from: connection, into: lines)
      #(
        Watched(
          connection: number,
          lines:,
          monitor: process.monitor(connection),
        ),
        capture,
      )
    })
  let locks = stop_save_support.lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.close(game: first.game)
  game_client.close(game: second.game)
  stop_save_support.await_waiting(
    pool: locks,
    statements: 2,
    what: "the two end saves wait for the character table's lock",
  )
  let t0 = ask_support.monotonic_ms()
  let tree = ask_support.begin_stop_tree(started.tree)
  let events = watch(list.map(watched, fn(one) { one.0 }))
  let tree_reason =
    ask_support.ended(watched: tree, what: "the tree to end at its stop")
  list.each(watched, fn(one) { log_capture.stop(one.1) })
  table_lock_support.release_lock(lock)
  list.each([0, 1], fn(connection) {
    let said =
      list.filter(events, fn(event) {
        case event {
          Said(connection: of, level: "warning", text:, ..) ->
            of == connection && string.contains(text, "unknown")
          _ -> False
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
    let assert [Ended(reason:, at_ms:, ..)] =
      list.filter(events, fn(event) {
        case event {
          Ended(connection: of, ..) -> of == connection
          Said(..) -> False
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

/// Everything the watched connections log, and how each ends, in the order it reached the
/// test, each with the node's clock when the test took it, until all have ended.
fn watch(watched: List(Watched)) -> List(Event) {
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
          reason: case down {
            process.ProcessDown(reason:, ..) -> reason
            process.PortDown(reason:, ..) -> reason
          },
          at_ms: ask_support.monotonic_ms(),
        )
      })
    })
  watch_until_ended(selector:, ending: list.length(watched), events: [])
}

fn watch_until_ended(
  selector selector: process.Selector(Event),
  ending ending: Int,
  events events: List(Event),
) -> List(Event) {
  case ending {
    0 -> list.reverse(events)
    _ -> {
      let event =
        open_wait.selected(
          selector:,
          what: "a log line of a connection or the end of one",
        )
      case event {
        Said(..) ->
          watch_until_ended(selector:, ending:, events: [event, ..events])
        Ended(..) ->
          watch_until_ended(selector:, ending: ending - 1, events: [
            event,
            ..events
          ])
      }
    }
  }
}
