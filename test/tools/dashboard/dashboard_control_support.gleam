//// What the Controls tests share: a commander with a fake runner and timers the
//// test fires (no test runs a real stop, start or podman, and none waits on a
//// clock), a Controls page runtime with no browser, the click a browser sends
//// and the path of the button it clicks, and a `control.sh` planted for a test
//// that runs the whole dashboard.

import gleam/bit_array
import gleam/crypto
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/factory_supervisor
import gleam/result
import gleam/string
import lustre
import lustre/element.{type Element}
import lustre/server_component
import lustre/vdom/path.{type Path}
import lustre/vdom/vnode
import scripts/workflow/play_service/play_service_support
import simplifile
import support/event_wait
import support/login_clock.{type Clock}
import tools/dashboard/commander
import tools/dashboard/control
import tools/dashboard/controls
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/dashboard_timer_support as timers
import tools/dashboard/host
import tools/dashboard/script
import tools/dashboard/secret
import tools/open_wait

/// One run the fake runner was asked for: the action, the worker that waits for
/// the answer, and the answer (what `control.sh` would end with).
pub type Call {
  Call(
    action: control.Action,
    worker: Pid,
    answer: fn(Result(script.Finished, script.Failure)) -> Nil,
  )
}

/// A commander and the poller it shares a clock with: the calls its runner is
/// asked for, the timers it armed and cancelled, the reads the poller started,
/// and the clock both read.
pub type Rig {
  Rig(
    commander: Name(commander.Message),
    workers: Name(factory_supervisor.Message(commander.Job, Nil)),
    poller: Subject(host.Message),
    calls: Subject(Call),
    timers: Subject(timers.Event),
    reads: Subject(fn(Result(script.Finished, script.Failure)) -> Nil),
    clock: Clock,
  )
}

/// An interval and a deadline that no test reaches.
const day_ms = 86_400_000

/// Starts a commander whose runner hands each call to the test and waits for its
/// answer, and a poller whose reads the test answers by hand, and gives them to
/// `body`. Both read the rig's clock, which starts at 0.
pub fn with_rig(body body: fn(Rig) -> a) -> a {
  let workers = process.new_name("controls_test_workers")
  let commander_name = process.new_name("controls_test_commander")
  let poller_name = process.new_name("controls_test_poller")
  let events = process.new_subject()
  let reads = process.new_subject()
  let clock = login_clock.new()
  let now = fn() { login_clock.read(clock) }
  let rig =
    Rig(
      commander: commander_name,
      workers:,
      poller: process.named_subject(poller_name),
      calls: process.new_subject(),
      timers: events,
      reads:,
      clock:,
    )
  let factory = commander.worker_factory(workers)
  let assert Ok(_) = factory.start() as "the workers' factory started"
  start_commander(rig:, name: commander_name)
  let poller =
    host.supervised(
      settings: host.Settings(
        start_read: fn(deliver) { process.send(reads, deliver) },
        now_ms: now,
        interval_ms: day_ms,
        deadline_ms: day_ms,
        arm: timers.arm(process.new_subject()),
      ),
      name: poller_name,
    )
  let assert Ok(_) = poller.start() as "the poller started"
  body(rig)
}

/// Starts a commander under `name` that works as the rig's own: it reads the
/// rig's clock and arms its timers on the rig's, its runner hands each call to
/// the rig's `calls` and waits for the answer, and its workers are the rig's. A
/// test that needs a commander that is away at first starts it late, under a
/// name its tab was opened with.
pub fn start_commander(
  rig rig: Rig,
  name name: Name(commander.Message),
) -> Nil {
  let spec =
    commander.supervised(
      settings: commander.Settings(
        now_ms: fn() { login_clock.read(rig.clock) },
        arm: timers.arm(rig.timers),
        token: fn() { secret.make(crypto.strong_random_bytes) },
        runner: fn(action) {
          let answers = process.new_subject()
          process.send(
            rig.calls,
            Call(action:, worker: process.self(), answer: process.send(
              answers,
              _,
            )),
          )
          process.receive_forever(answers)
        },
        workers: rig.workers,
      ),
      name:,
    )
  let assert Ok(_) = spec.start() as "the commander started"
  Nil
}

/// The next armed timer of this many milliseconds, the timers before it passed
/// over.
pub fn armed_after(rig rig: Rig, after_ms after_ms: Int) -> fn() -> Nil {
  let event = open_wait.received(from: rig.timers, what: "a timer armed")
  case event {
    timers.Armed(after_ms: armed, fire:, ..) if armed == after_ms -> fire
    _ -> armed_after(rig:, after_ms:)
  }
}

/// A finished run of `control.sh` with this output and status.
pub fn finished(
  output output: String,
  status status: Int,
) -> Result(script.Finished, script.Failure) {
  Ok(script.Finished(output: bit_array.from_string(output), status:))
}

/// A page's runtime with no browser: the runtime, and what it sends its client.
pub type Tab {
  Tab(
    runtime: lustre.Runtime(controls.Message),
    client: Subject(server_component.ClientMessage(controls.Message)),
  )
}

/// Starts a Controls runtime on the rig's poller and commander, as a tab's
/// websocket does, and registers its client. The poller starts a read when the
/// first page joins; the test answers it with `answer_read`.
pub fn open_tab(rig rig: Rig) -> Tab {
  open_tab_on(poller: rig.poller, commander: rig.commander)
}

/// Starts a Controls runtime on this poller and this commander, a name that no
/// process holds when the test needs a commander that is away.
pub fn open_tab_on(
  poller poller: Subject(host.Message),
  commander commander: Name(commander.Message),
) -> Tab {
  let assert Ok(runtime) =
    lustre.start_server_component(
      controls.app(),
      controls.Start(poller:, commander:),
    )
    as "the Controls page's runtime started"
  let client = process.new_subject()
  lustre.send(to: runtime, message: server_component.register_subject(client))
  Tab(runtime:, client:)
}

/// Answers the poller's next read as the state script would with everything
/// healthy, at the rig's clock's time.
pub fn answer_read(rig rig: Rig) -> Nil {
  let deliver = open_wait.received(from: rig.reads, what: "the poller's read")
  deliver(
    Ok(script.Finished(output: support.text(support.healthy_lines()), status: 0)),
  )
}

/// The click a browser sends for the element at `path`, as the frame of the
/// websocket.
pub fn click_frame(path path: String) -> String {
  json.object([
    #("kind", json.int(1)),
    #("path", json.string(path)),
    #("name", json.string("click")),
    #("event", json.object([])),
  ])
  |> json.to_string
}

/// Sends the tab's runtime a click at `path`, decoded as the websocket decodes
/// a frame.
pub fn click(tab tab: Tab, path path: String) -> Nil {
  let assert Ok(message) =
    json.parse(click_frame(path:), server_component.runtime_message_decoder())
    as "the click is a runtime message"
  lustre.send(to: tab.runtime, message:)
}

/// The time the views below are made at, and their reading's.
const view_time = 100_000

/// The page's view with a healthy reading and this standing: what the tests
/// click through, with the path of each button in it.
pub fn view_of(
  standing standing: control.Standing,
) -> Element(controls.Message) {
  controls.view(
    controls.Model(
      reading: Some(support.fresh(view_time)),
      standing:,
      refusal: None,
      commander: process.new_name("controls_view_paths"),
      rejoin: fn() { Nil },
    ),
  )
}

/// The page as it is when nothing is held.
pub fn free_view() -> Element(controls.Message) {
  view_of(control.Standing(control.Free, None))
}

/// The page as it is when the tab holds an offer of `action`.
pub fn offered_view(
  action action: control.Action,
) -> Element(controls.Message) {
  let assert Ok(plan) =
    control.check(Some(support.fresh(view_time)), view_time, action)
    as "the action is offered on a healthy reading"
  view_of(control.Standing(control.YourOffer("token-1", plan), None))
}

/// The path of the button labelled `label` in the page's view, as the runtime
/// names it (`lustre/vdom/path`): the root element is the first child of the
/// document, and a child is its parent's path and its place among the parent's
/// children, text nodes counted. Fails the test when no button has the label.
pub fn button_path(view view: Element(message), label label: String) -> String {
  let assert Ok(found) = find_button(view, label, path.add(path.root, 0, ""))
    as { "the view has no button labelled " <> label }
  path.to_string(found)
}

fn find_button(
  node: Element(message),
  label: String,
  here: Path,
) -> Result(Path, Nil) {
  case node {
    vnode.Element(tag: "button", children:, ..) ->
      case
        list.any(children, fn(child) {
          case child {
            vnode.Text(content:, ..) -> content == label
            _ -> False
          }
        })
      {
        True -> Ok(here)
        False -> Error(Nil)
      }
    vnode.Element(children:, ..) ->
      list.index_fold(children, Error(Nil), fn(found, child, index) {
        use <- result.lazy_or(found)
        find_button(child, label, path.add(here, index, ""))
      })
    _ -> Error(Nil)
  }
}

// ----- the whole dashboard

/// A `control.sh` that records each call (its operating-system pid and its
/// arguments) in `control-calls` under `home`, waits until the test makes the
/// file `control-release` (or `home` is gone, as a failed test leaves it),
/// prints a line and exits 0. It stands in for the real script, which stops and
/// starts the play server.
const planted_control =
  "#!/bin/bash
echo \"$$ $*\" >> \"$GENESIS_HOME/control-calls\"
while [ ! -e \"$GENESIS_HOME/control-release\" ] && [ -d \"$GENESIS_HOME\" ]; do sleep 0.05; done
echo \"planted control.sh ran $*\"
exit 0
"

/// Plants the `control.sh` above in `home` and gives its path.
pub fn plant_control(home home: String) -> String {
  let path = home <> "/control.sh"
  play_service_support.write_executable(path, planted_control)
  path
}

/// The planted script's calls so far, each as its operating-system pid and its
/// arguments.
pub fn control_calls(home home: String) -> List(#(Int, String)) {
  case simplifile.read(home <> "/control-calls") {
    Ok(text) ->
      string.split(text, "\n")
      |> list.filter(fn(line) { line != "" })
      |> list.map(fn(line) {
        let assert Ok(#(pid, arguments)) = string.split_once(line, " ")
          as "a call line is a pid and its arguments"
        let assert Ok(pid) = int.parse(pid)
        #(pid, arguments)
      })
    Error(simplifile.Enoent) -> []
    Error(error) ->
      panic as {
        "control-calls could not be read: " <> simplifile.describe_error(error)
      }
  }
}

/// Waits until the planted script has been called and gives its first call.
pub fn first_call(home home: String) -> #(Int, String) {
  event_wait.until("the planted control.sh to be called", fn() {
    control_calls(home:) != []
  })
  let assert [first, ..] = control_calls(home:)
  first
}

/// Lets the planted script end: it waits for this file.
pub fn release(home home: String) -> Nil {
  let assert Ok(Nil) = simplifile.write(home <> "/control-release", "")
  Nil
}
