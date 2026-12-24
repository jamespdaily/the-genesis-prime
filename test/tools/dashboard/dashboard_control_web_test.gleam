//// The Controls page on the whole dashboard, on a free loopback port with a
//// `control.sh` planted in the test's home: a command rides the page's
//// websocket behind the key, Host and Origin gates, no route takes a post, and
//// a crash of the commander ends its worker's run of the script without
//// signalling the script. No test runs a real stop, start or podman. The
//// dashboard's poller and commander read the test's clock, so the delay between
//// an ask and its confirm is moved by hand, not waited for.

import gleam/erlang/process
import gleam/list
import gleam/option.{Some}
import gleam/string
import lustre/element.{type Element}
import support/event_wait
import support/login_clock.{type Clock}
import tools/dashboard
import tools/dashboard/access
import tools/dashboard/control.{Action, PlayServer, Stop}
import tools/dashboard/controls
import tools/dashboard/dashboard_control_support as rigs
import tools/dashboard_support.{type Connection, Closed, Text}
import tools/owned_test
import unitest

const server_stop = Action(Stop, PlayServer)

/// The time the dashboard's clock starts at, in monotonic milliseconds.
const start_ms = 100_000

/// A dashboard that serves, its key, its home with the planted `control.sh`, and
/// the clock it reads.
type Dashboard {
  Dashboard(
    running: dashboard.Running,
    port: Int,
    key: String,
    home: String,
    clock: Clock,
  )
}

/// Starts a dashboard whose `control.sh` is the planted script and whose clock
/// is the test's, at `start_ms`, and gives it to `body`.
fn with_dashboard(body body: fn(Dashboard) -> a) -> a {
  use home <- dashboard_support.with_home
  let clock = login_clock.new()
  login_clock.set(clock, start_ms)
  let settings =
    dashboard.Settings(
      ..dashboard_support.settings(home),
      control_script: rigs.plant_control(home:),
      clock_ms: fn() { login_clock.read(clock) },
    )
  let assert Ok(running) = dashboard.start(settings)
    as "the dashboard did not start"
  body(Dashboard(
    running:,
    port: settings.port,
    key: dashboard_support.written_key(home:),
    home:,
    clock:,
  ))
}

/// The headers of a browser on the dashboard's own page.
fn browser_headers(d: Dashboard) -> List(#(String, String)) {
  [
    #("Origin", access.origin(d.port)),
    ..dashboard_support.browser(port: d.port)
  ]
}

/// A websocket to the Controls page, as a browser opens it.
fn open_page(d: Dashboard) -> Connection {
  let #(connection, reply) =
    dashboard_support.handshake(
      port: d.port,
      path: "/k/" <> d.key <> "/controls-ws",
      headers: browser_headers(d),
    )
  assert reply.status == 101 as "the page's websocket was upgraded"
  connection
}

/// Reads what the page's runtime sends until a frame holds `text`.
fn read_until(connection: Connection, text: String) -> Nil {
  case dashboard_support.read_frame(connection:) {
    Text(frame) ->
      case string.contains(frame, text) {
        True -> Nil
        False -> read_until(connection, text)
      }
    Closed -> panic as { "the websocket closed before a frame held " <> text }
  }
}

/// Reads until the server ends the connection.
fn read_until_closed(connection: Connection) -> Nil {
  case dashboard_support.read_frame(connection:) {
    Closed -> Nil
    Text(_) -> read_until_closed(connection)
  }
}

/// Sends the click a browser sends on the button of `label` in `view`.
fn click(
  connection: Connection,
  view: Element(controls.Message),
  label: String,
) -> Nil {
  dashboard_support.send_text(
    connection:,
    text: rigs.click_frame(path: rigs.button_path(view:, label:)),
  )
}

pub fn the_command_rides_the_page_websocket_and_no_route_takes_a_post_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use d <- with_dashboard
  let page = open_page(d)

  // An ask and a confirm are two frames of the page's websocket; the script
  // runs once with the action's word.
  read_until(page, "Stop server")
  click(page, rigs.free_view(), "Stop server")
  read_until(page, "Confirm")
  login_clock.set(d.clock, start_ms + 1000)
  click(page, rigs.offered_view(server_stop), "Confirm")
  read_until(page, "Running: stop the server")
  let #(os_pid, words) = rigs.first_call(home: d.home)
  assert words == "server-stop"

  // No route takes a post: behind the key each path is a sealed 404, and
  // without the key the one refusal. None of them runs the script.
  let behind = "/k/" <> d.key
  list.each(
    [behind <> "/controls", behind <> "/controls-ws", behind <> "/"],
    fn(path) {
      let reply =
        dashboard_support.post(port: d.port, path:, headers: browser_headers(d))
      assert reply.status == 404 as { "a post to " <> path }
      assert dashboard_support.header(reply:, name: "cache-control")
        == Some("no-store")
    },
  )
  let reply =
    dashboard_support.post(
      port: d.port,
      path: "/controls",
      headers: browser_headers(d),
    )
  assert reply.status == 403

  // The websocket keeps its gates: a wrong Origin, a wrong Host and no key are
  // each refused, and no refused handshake starts a runtime.
  let gates = [
    #(behind <> "/controls-ws", [
      #("Origin", "http://other.example"),
      ..dashboard_support.browser(port: d.port)
    ]),
    #(behind <> "/controls-ws", [
      #("Origin", access.origin(d.port)),
      #("Host", "other.example"),
    ]),
    #("/controls-ws", browser_headers(d)),
  ]
  list.each(gates, fn(gate) {
    let #(connection, reply) =
      dashboard_support.handshake(port: d.port, path: gate.0, headers: gate.1)
    dashboard_support.close(connection)
    assert reply.status == 403 as { "a handshake at " <> gate.0 }
  })
  assert dashboard.runtime_count(d.running) == 1
  assert rigs.control_calls(home: d.home) == [#(os_pid, "server-stop")]

  // The script ends of its own accord, and the page shows the result.
  rigs.release(home: d.home)
  read_until(page, "stop the server: done")
  event_wait.until("the planted script to end", fn() {
    !dashboard_support.os_process_alive(os_pid:)
  })
  dashboard_support.close(page)
}

pub fn a_commander_that_crashes_restarts_idle_with_its_worker_ended_and_the_tab_runtimes_subscribed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use d <- with_dashboard
  let before = open_page(d)
  read_until(before, "Stop server")
  click(before, rigs.free_view(), "Stop server")
  read_until(before, "Confirm")
  login_clock.set(d.clock, start_ms + 1000)
  click(before, rigs.offered_view(server_stop), "Confirm")
  let #(os_pid, _) = rigs.first_call(home: d.home)
  let assert Ok(worker) = dashboard_support.owner_of_os_pid(os_pid:)
    as "a process of the dashboard ran the script"
  let assert Ok(commander) = process.named(d.running.commander)

  // The commander crashes. Its group restarts: the tab's runtime and the
  // worker end with it, and the script that ran goes on, unsignalled.
  process.kill(commander)
  read_until_closed(before)
  event_wait.until("the command's worker to end with the commander", fn() {
    !process.is_alive(worker)
  })
  assert dashboard_support.os_process_alive(os_pid:)
    as "the script was ended when its worker ended"

  // A tab that opens finds the new commander idle and subscribed to it: its
  // ask is offered and its cancel takes the offer back. The state script of
  // this dashboard always reports the update lock free, so the ask is offered
  // here; the real `control.sh` takes the update lock (`take_lock`) and holds it
  // while it runs, and the real state script then reports it held (`update_lock=run`
  // and its pid), so a real tab at this point is refused with "An update runs
  // now". That refusal comes from the tab's reading, not from the commander,
  // which the restart changes nothing in, and the offer table's row "an update
  // runs (its lock is held by a live run)" in `dashboard_control_test` covers it
  // for each action. A planted lock here would test the planted script, not the
  // dashboard.
  let after = open_page(d)
  read_until(after, "Stop server")
  click(after, rigs.free_view(), "Stop server")
  read_until(after, "Confirm")
  click(after, rigs.offered_view(server_stop), "Cancel")
  read_until(after, "Stop server")

  rigs.release(home: d.home)
  event_wait.until("the planted script to end", fn() {
    !dashboard_support.os_process_alive(os_pid:)
  })
  dashboard_support.close(before)
  dashboard_support.close(after)
}
