//// A second shell of a replayed player, as the tests of the wire replay stand it
//// in until a unit has a shell of its own: a process that takes the script of
//// another shell of the player (`wire_replay.Replay.players`), is told by the
//// directory the link's rule asks (`replay_rule`'s ask command) that work
//// is to be done, and does it by calling the script's clock, hooks and timers
//// as a shell would, in steps its test writes.
////
//// ```
//// the link's rule asks ──▶ directory ──Asked(reply)──▶ the stand-in's process
////                                                        └─ work(Work, state)
//// a timer's firing ────────────────────Fired(Elapsed)──▶   └─ fired(Elapsed, state)
//// ```
////
//// As a unit does, the stand-in ends when the link does, which the replay waits
//// for at the closing line: it monitors the link's shell from the link's first
//// input.
////
//// The stand-in's process owns its mailbox, so a step that must wait for the
//// test (to hold work in flight at a chosen place) waits for `release` through
//// `Work.wait`.

import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/script.{
  type Elapsed, type Players, type Script, Script,
}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step.{type Now}
import gleam/bool
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/already_there
import tools/open_wait

/// One piece of work the link's ask handed the stand-in: which it is (counting
/// from 0), the time of the link's input that caused it, the stand-in's script
/// and the link's, the stand-in's timer subject, the ask's reply (which gives
/// the link its answer), and a wait for the test's `release`. The stand-in's
/// script is handed out by the replay the first time a step calls `script`, so
/// a step may send its message before its shell is known to the replay.
pub type Work {
  Work(
    number: Int,
    stamp: Now,
    script: fn() -> Script,
    link: Script,
    elapsed: Subject(Elapsed),
    reply: fn(Nil) -> Nil,
    wait: fn() -> Nil,
  )
}

type Message {
  AttachPlayers(Players)
  AttachLink(Script)
  LinkRuns(shell: Pid)
  Asked(reply: fn(Nil) -> Nil)
}

type Heard {
  Told(Message)
  Fired(Elapsed)
  LinkEnded
}

/// A running stand-in: where it is told, how the test releases it, and its
/// process.
pub opaque type StandIn {
  StandIn(inbox: Subject(Message), gate: Subject(Nil), pid: Pid)
}

/// What the stand-in knows between its steps, besides the state its test keeps.
type Host(state) {
  Host(players: Option(Players), link: Option(Script), asked: Int, state: state)
}

/// Starts a stand-in of the player whose connection has the accept ordinal
/// `ordinal`. Its `n`th ask's work carries the `n`th of `stamps`, which the
/// test knows from the recording. `work` runs for each ask, and `fired` for
/// each firing of a timer the stand-in started; both are given the state and
/// return the next.
pub fn start(
  ordinal ordinal: Int,
  stamps stamps: List(Now),
  initial initial: state,
  work work: fn(Work, state) -> state,
  fired fired: fn(Script, Elapsed, state) -> state,
) -> StandIn {
  let ready = process.new_subject()
  let pid =
    process.spawn(fn() {
      let inbox = process.new_subject()
      let elapsed = process.new_subject()
      let gate = process.new_subject()
      process.send(ready, #(inbox, gate))
      loop(
        inbox:,
        elapsed:,
        gate:,
        handed: process.new_subject(),
        ordinal:,
        stamps:,
        work:,
        fired:,
        host: Host(players: None, link: None, asked: 0, state: initial),
      )
    })
  let #(inbox, gate) =
    open_wait.received(from: ready, what: "the stand-in's mailbox")
  StandIn(inbox:, gate:, pid:)
}

fn loop(
  inbox inbox: Subject(Message),
  elapsed elapsed: Subject(Elapsed),
  gate gate: Subject(Nil),
  handed handed: Subject(Script),
  ordinal ordinal: Int,
  stamps stamps: List(Now),
  work work: fn(Work, state) -> state,
  fired fired: fn(Script, Elapsed, state) -> state,
  host host: Host(state),
) -> Nil {
  let heard =
    process.new_selector()
    |> process.select_map(inbox, Told)
    |> process.select_map(elapsed, Fired)
    |> process.select_monitors(fn(_down) { LinkEnded })
    |> process.selector_receive_forever
  use <- bool.guard(when: heard == LinkEnded, return: Nil)
  let host = case heard {
    LinkEnded -> host
    Told(LinkRuns(shell:)) -> {
      let _monitor = process.monitor(shell)
      host
    }
    Told(AttachPlayers(players)) -> Host(..host, players: Some(players))
    Told(AttachLink(link)) -> Host(..host, link: Some(link))
    Told(Asked(reply:)) -> {
      let assert Some(link) = host.link
        as "the replay's scripts hand the link's script to the stand-in"
      let assert Ok(stamp) = list.first(list.drop(stamps, host.asked))
        as "the test gave the stand-in a stamp for each ask"
      let state =
        work(
          Work(
            number: host.asked,
            stamp:,
            script: fn() { scripted(host:, handed:, ordinal:) },
            link:,
            elapsed:,
            reply:,
            wait: fn() {
              open_wait.received(from: gate, what: "the test's release")
            },
          ),
          host.state,
        )
      Host(..host, asked: host.asked + 1, state:)
    }
    Fired(firing) -> {
      let script =
        already_there.message(
          handed,
          because: "a timer fires only after the stand-in's work took its script, in this process",
        )
      process.send(handed, script)
      Host(..host, state: fired(script, firing, host.state))
    }
  }
  loop(
    inbox:,
    elapsed:,
    gate:,
    handed:,
    ordinal:,
    stamps:,
    work:,
    fired:,
    host:,
  )
}

/// The stand-in's script: the one it has, or the one the replay hands out for
/// the player on this call. The script is kept in `handed`, a subject of the
/// stand-in's own process, which a step reads without waiting.
fn scripted(
  host host: Host(state),
  handed handed: Subject(Script),
  ordinal ordinal: Int,
) -> Script {
  let script = case
    already_there.look(
      handed,
      because: "only this process sends to handed, in program order",
    )
  {
    Ok(script) -> script
    Error(Nil) -> {
      let assert Some(players) = host.players
        as "the test attached the replay before the link's rule asked"
      let assert Ok(script) = players(ordinal)
        as "the player's connection has been handed its script"
      script
    }
  }
  process.send(handed, script)
  script
}

/// Gives the stand-in the replay's players and the link's script, which the
/// test has from the replay's own `scripts` (`link_script`).
pub fn attach(stand_in stand_in: StandIn, players players: Players) -> Nil {
  process.send(stand_in.inbox, AttachPlayers(players))
}

/// A `scripts` of the replay whose connection's script is also given to the
/// stand-in, as the link's, and whose shell the stand-in ends with.
pub fn link_script(
  stand_in stand_in: StandIn,
  scripts scripts: script.Scripts,
) -> script.Scripts {
  fn() {
    use issued <- result.map(scripts())
    let link = issued.script
    process.send(stand_in.inbox, AttachLink(link))
    script.Issued(
      ..issued,
      script: Script(..link, clock: fn(input) {
        case input {
          wire_recording.Accepted ->
            process.send(stand_in.inbox, LinkRuns(shell: process.self()))
          _ -> Nil
        }
        link.clock(input)
      }),
    )
  }
}

/// The directory of the link's rule: an ask is handed to the stand-in, which
/// answers it when its work says so (`send`).
pub fn directory(
  stand_in stand_in: StandIn,
) -> fn(Nil, Deadline, fn(Nil) -> Nil) -> Result(service.Sent, Nil) {
  fn(_request, _deadline, reply) {
    process.send(stand_in.inbox, Asked(reply:))
    Ok(service.ToService(stand_in.pid))
  }
}

/// What a link's step does when it sends its peer shell a message: the link
/// counts it as in flight, then the ask is answered, so the link takes its
/// answer after the message is counted. It does not hand the stand-in its
/// script.
pub fn send(work: Work) -> Nil {
  work.link.dispatched()
  work.reply(Nil)
}

/// Lets the stand-in go on from the place its work waits (`Work.wait`).
pub fn release(stand_in: StandIn) -> Nil {
  process.send(stand_in.gate, Nil)
}
