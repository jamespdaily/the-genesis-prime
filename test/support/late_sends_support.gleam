//// The maps' sends to one connection held back, for the tests that read what a viewer is
//// written while the map is late: the late map that makes a race between a viewer's picture and the moves told to it happen on demand. A
//// delay is a real time, since no clock reaches a send between two processes of the tree, so
//// the tests that use it assert what holds whatever the timing, and none of them waits a
//// fixed time for a result.
////
//// ```
//// map ── send(to, outgoing) ──▶ forwarder ── to the viewer: held `delay_ms`, in the map's order ──▶ viewer
////                                        └─ to any other: carried out when taken ──────────────────▶ that connection
//// ```
////
//// The other late map, `slowing`, is slow inside the map's own process: the map, a participant of
//// the driven clock, sleeps before its send, so a barrier over the participants waits for it.

import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/service/service.{type Reach}
import genesis_prime/platform/step/step
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import tools/open_wait

/// The reach of a world's maps with every send carried out by one forwarder process
/// (`server.World.maps_reach`): a send to the viewer, the unit of the larger number
/// named by the first notice of sight the map sends (the numbers rise with the order the
/// units joined in, so it is the one that entered second),
/// is carried out `delay_ms` after the map made it and behind the viewer's sends the map made
/// before it; every other send is carried out when the forwarder takes it. The forwarder ends
/// with `owner`, the process of the test.
pub fn delaying(
  owner owner: process.Pid,
  delay_ms delay_ms: Int,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  holding(owner:, release: fn(inbox) {
    let _timer = process.send_after(inbox, delay_ms, HoldEnded)
    Nil
  })
}

/// `delaying` with the hold ended by the test, not by a time: every send to the viewer is held
/// until `open(gate)`, then carried out in order. For a test that asserts what the read holds
/// while the news is held, which no real time can bound.
pub fn delaying_until(
  owner owner: process.Pid,
  gate gate: Gate,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  holding(owner:, release: fn(inbox) {
    let _watcher =
      process.spawn_unlinked(fn() {
        wait_at(gate:)
        process.send(inbox, HoldEnded)
      })
    Nil
  })
}

fn holding(
  owner owner: process.Pid,
  release release: fn(process.Subject(Forwarding)) -> Nil,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  let forwarder = start_forwarder(owner:, release:)
  fn(reach: Reach(map_message.Outgoing)) {
    service.Reach(..reach, send: fn(to, outgoing) {
      process.send(forwarder, Sent(Send(to:, outgoing:, carry_out: reach.send)))
      Ok(Nil)
    })
  }
}

/// A hold the test ends: open until `shut`, then `wait_at` returns only once the test has called
/// `open`. The world's players enter with the gate open; the test shuts it before the news it
/// wants held.
pub opaque type Gate {
  Gate(inbox: process.Subject(GateMessage))
}

type GateMessage {
  Wait(reply: process.Subject(Nil))
  Shut(reply: process.Subject(Nil))
  Open
}

/// A gate, open.
pub fn new_gate() -> Gate {
  let ready = process.new_subject()
  process.spawn_unlinked(fn() {
    let inbox = process.new_subject()
    process.send(ready, inbox)
    keep_gate(inbox:, shut: False, waiting: [])
  })
  Gate(inbox: open_wait.received(from: ready, what: "the gate's process"))
}

fn keep_gate(
  inbox inbox: process.Subject(GateMessage),
  shut shut: Bool,
  waiting waiting: List(process.Subject(Nil)),
) -> Nil {
  case process.receive_forever(inbox) {
    Wait(reply:) ->
      case shut {
        True -> keep_gate(inbox:, shut:, waiting: [reply, ..waiting])
        False -> {
          process.send(reply, Nil)
          keep_gate(inbox:, shut:, waiting:)
        }
      }
    Shut(reply:) -> {
      process.send(reply, Nil)
      keep_gate(inbox:, shut: True, waiting:)
    }
    Open -> {
      list.each(waiting, process.send(_, Nil))
      keep_gate(inbox:, shut: False, waiting: [])
    }
  }
}

/// From now on `wait_at` waits, until `open`.
pub fn shut(gate gate: Gate) -> Nil {
  process.call_forever(gate.inbox, Shut)
}

/// Ends every hold at the gate, and holds none after.
pub fn open(gate gate: Gate) -> Nil {
  process.send(gate.inbox, Open)
}

/// Returns at once when the gate is open, and once the test calls `open` when it is shut.
pub fn wait_at(gate gate: Gate) -> Nil {
  process.call_forever(gate.inbox, Wait)
}

/// The reach of a world's maps whose send holds, in the map's own process, before each notice
/// of sight (`SeenBy`) by running `hold`, and then carries it out. The map has answered the
/// joining connection by then (the join's reply is the first effect), so a unit that entered
/// takes its `Begin` before the notice: the order the real timing leaves open.
pub fn slowing_sight(
  hold hold: fn() -> Nil,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  fn(reach: Reach(map_message.Outgoing)) {
    service.Reach(..reach, send: fn(to, outgoing) {
      case outgoing {
        map_message.Noticed(notice: map_message.SeenBy(..)) -> hold()
        _ -> Nil
      }
      reach.send(to, outgoing)
    })
  }
}

/// The reach of a world's maps whose send holds, in the map's own process, before each notice
/// that tells a player another player left its sight (`UnseenBy`, `PlayerUnseen`) by running
/// `hold` (a sleep of real time, or `wait_at` a gate), and then carries it out. The map is
/// busy while it holds, as a map is that is slow to send, and it is a participant of the
/// clock: the settled read (`game_wire_support.read_settled`) waits for it and a read to a
/// pong does not.
pub fn slowing(
  hold hold: fn() -> Nil,
) -> fn(Reach(map_message.Outgoing)) -> Reach(map_message.Outgoing) {
  fn(reach: Reach(map_message.Outgoing)) {
    service.Reach(..reach, send: fn(to, outgoing) {
      case outgoing {
        map_message.Noticed(notice: map_message.UnseenBy(..))
        | map_message.Noticed(notice: map_message.PlayerUnseen(..)) -> hold()
        _ -> Nil
      }
      reach.send(to, outgoing)
    })
  }
}

/// A send of a map and the way to carry it out.
type Send {
  Send(
    to: step.Address,
    outgoing: map_message.Outgoing,
    carry_out: fn(step.Address, map_message.Outgoing) -> Result(Nil, Nil),
  )
}

/// What the forwarder of a map's sends takes: a send the map made, or the end of a hold, or
/// the end of the test that started it.
type Forwarding {
  Sent(send: Send)
  HoldEnded
  OwnerEnded
}

/// Starts the one process that carries out every send of the world's maps (`delaying`).
fn start_forwarder(
  owner owner: process.Pid,
  release release: fn(process.Subject(Forwarding)) -> Nil,
) -> process.Subject(Forwarding) {
  let ready = process.new_subject()
  process.spawn_unlinked(fn() {
    let inbox = process.new_subject()
    process.send(ready, inbox)
    let selector =
      process.new_selector()
      |> process.select(inbox)
      |> process.select_specific_monitor(process.monitor(owner), fn(_) {
        OwnerEnded
      })
    forward(selector:, inbox:, release:, viewer: None, held: [])
  })
  open_wait.received(from: ready, what: "the forwarder of the maps' sends")
}

fn forward(
  selector selector: process.Selector(Forwarding),
  inbox inbox: process.Subject(Forwarding),
  release release: fn(process.Subject(Forwarding)) -> Nil,
  viewer viewer: Option(UnitAddress),
  held held: List(Send),
) -> Nil {
  case process.selector_receive_forever(selector) {
    OwnerEnded -> Nil
    HoldEnded ->
      case held {
        [Send(to:, outgoing:, carry_out:), ..rest] -> {
          carried_out(sent: carry_out(to, outgoing))
          forward(selector:, inbox:, release:, viewer:, held: rest)
        }
        [] -> forward(selector:, inbox:, release:, viewer:, held:)
      }
    Sent(send: Send(to:, outgoing:, carry_out:) as send) -> {
      let viewer = case viewer, to, outgoing {
        None,
          step.Unit(told),
          map_message.Noticed(notice: map_message.SeenBy(by:, ..))
        ->
          Some(
            case
              unit_address.number(address: told)
              > unit_address.number(address: by)
            {
              True -> told
              False -> by
            },
          )
        _, _, _ -> viewer
      }
      case to, viewer {
        step.Unit(told), Some(delayed) if told == delayed -> {
          release(inbox)
          forward(
            selector:,
            inbox:,
            release:,
            viewer:,
            held: list.append(held, [send]),
          )
        }
        _, _ -> {
          carried_out(sent: carry_out(to, outgoing))
          forward(selector:, inbox:, release:, viewer:, held:)
        }
      }
    }
  }
}

/// A send to a process that has ended finds none there and is dropped, as the shell drops it.
fn carried_out(sent sent: Result(Nil, Nil)) -> Nil {
  case sent {
    Ok(Nil) | Error(Nil) -> Nil
  }
}
