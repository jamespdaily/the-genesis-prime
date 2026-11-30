//// The registry's groups of a unit's address (genesis_prime/connection/registry `join_unit`,
//// `leave_unit`, `find_unit`, `deliver_unit`), proven with plain processes. Expected values
//// come from the module's doc comment: the group of a `Unit` has the one connection that
//// hosts it, which the map that issued the address joins and empties, and a send to an
//// address with no member finds none. A message that must not arrive is shown by a later
//// message to the same process arriving without it: a sender's messages arrive in order.

import game_connection_support
import genesis_prime/connection/exchange.{AskGame} as _
import genesis_prime/connection/registry.{type Registry}
import genesis_prime/server
import genesis_prime/shared/chat_tell
import genesis_prime/step
import genesis_prime/unit/exchange.{
  ForUnit, SentByChat, SentByMove, TellChat, TellMove,
}
import genesis_prime/world_map/map_id.{MapId}
import genesis_prime/world_map/unit_address
import gleam/erlang/process.{type Pid, type Subject}
import map_support
import open_wait
import owned_test
import registry_support

/// A process that tells `got` each message the registry delivers to it.
fn host(scope scope: Registry(message)) -> #(Pid, Subject(message)) {
  let ready = process.new_subject()
  let got = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      let selector =
        registry.select_delivered(scope, process.new_selector(), fn(message) {
          message
        })
      process.send(ready, Nil)
      forward(selector:, got:)
    })
  open_wait.received(from: ready, what: "the host to start")
  #(pid, got)
}

fn forward(
  selector selector: process.Selector(message),
  got got: Subject(message),
) -> Nil {
  process.send(got, process.selector_receive_forever(selector))
  forward(selector:, got:)
}

pub fn a_message_to_an_address_that_ended_is_dropped_by_the_unit_registry_test() -> Nil {
  use <- owned_test.run(5000)
  let scope = registry_support.started()
  let #(pid, got) = host(scope:)
  let ended = step.Unit(map_support.address(number: 1))
  let live = step.Unit(map_support.address(number: 2))
  registry.join_unit(scope, ended, pid)
  registry.join_unit(scope, live, pid)
  assert registry.deliver_unit(scope, ended, 1) == Ok(Nil)
    as "positive control: a send to a unit in the group is delivered"
  registry.leave_unit(scope, ended)
  assert registry.deliver_unit(scope, ended, 2) == Error(Nil)
    as "a send to the address once its group is emptied finds no process"
  assert registry.deliver_unit(scope, live, 3) == Ok(Nil)
    as "a second send, to a live address, from the same sender"
  assert open_wait.received(from: got, what: "the first message") == 1
  assert open_wait.received(from: got, what: "the next message") == 3
    as "the host took the message of the live address next: the one to the ended address never came"
}

pub fn a_unit_registered_by_the_map_is_found_by_its_address_only_and_not_after_its_leave_test() -> Nil {
  use <- owned_test.run(5000)
  let scope = registry_support.started()
  let #(pid, _got) = host(scope:)
  let address = map_support.address(number: 1)
  let other = map_support.address_for(incarnation: 2, number: 1, rank: 1)
  assert unit_address.number(address:) == unit_address.number(address: other)
    as "guard: the two addresses have one number and differ by their run"
  registry.join_unit(scope, step.Unit(address), pid)
  assert registry.find_unit(scope, step.Unit(address)) == Ok(pid)
    as "found by its address"
  assert registry.find_unit(scope, step.Unit(other)) == Error(Nil)
    as "not by another run's address of the same number"
  registry.leave_unit(scope, step.Unit(address))
  assert registry.find_unit(scope, step.Unit(address)) == Error(Nil)
    as "and not after its leave"
}

pub fn a_move_for_an_address_that_ended_reaches_nobody_test() -> Nil {
  use <- owned_test.run(5000)
  let scope = registry_support.started()
  let #(viewer, viewer_got) = host(scope:)
  let #(other, other_got) = host(scope:)
  let ended = map_support.address(number: 1)
  let joined_again = map_support.address(number: 2)
  let elsewhere = map_support.address(number: 3)
  registry.join_unit(scope, step.Unit(ended), viewer)
  registry.join_unit(scope, step.Unit(elsewhere), other)
  // The viewer's connection leaves its unit and joins again: the map empties the first
  // address's group before it fills the second's.
  registry.leave_unit(scope, step.Unit(ended))
  registry.join_unit(scope, step.Unit(joined_again), viewer)
  // The mover's connection tells each of the three addresses a move through the server's own
  // delivery, in one order; each move is stamped by its time.
  let move_at = fn(ms) {
    AskGame(
      TellMove(
        move: game_connection_support.moved_for(
          viewer: 2,
          server_time_ms: ms,
          commands: [],
        ),
      ),
    )
  }
  assert server.tell_a_connection(scope, step.Unit(ended), move_at(1))
    == Error(Nil)
    as "a move for the address the viewer left finds no process, though its host is alive"
  assert server.tell_a_connection(scope, step.Unit(joined_again), move_at(2))
    == Ok(Nil)
    as "positive control: a move for the viewer's present address is delivered"
  assert server.tell_a_connection(scope, step.Unit(elsewhere), move_at(3))
    == Ok(Nil)
    as "positive control: a move for the other host's address is delivered"
  let assert ForUnit(address:, sent: SentByMove(move:)) =
    open_wait.received(from: viewer_got, what: "the viewer's first message")
  assert address == joined_again && move.server_time_ms == 2
    as "the viewer's host took the move of its present address first: the one for the ended address never came"
  let assert ForUnit(address:, sent: SentByMove(move:)) =
    open_wait.received(from: other_got, what: "the other host's first message")
  assert address == elsewhere && move.server_time_ms == 3
    as "the other host took its own move"
}

pub fn a_line_to_a_zone_channel_reaches_every_member_test() -> Nil {
  use <- owned_test.run(5000)
  let scope = registry_support.started()
  let #(first, first_got) = host(scope:)
  let #(second, second_got) = host(scope:)
  let channel =
    step.ZoneChannel(
      map: MapId(world_id: 1, instance: 0),
      incarnation: 1,
      top_zone_id: 7,
    )
  registry.join_unit(scope, channel, first)
  registry.join_unit(scope, channel, second)
  let line = AskGame(TellChat(tell: chat_tell.NotHeard(whisper: 1)))
  assert server.tell_a_connection(scope, channel, line) == Ok(Nil)
    as "the server's delivery of a chat tell to a channel with members"
  // A message to each process after the line: a sender's messages arrive in order, so
  // a member the line did not reach shows the sentinel first.
  let sentinel = SentByChat(tell: chat_tell.NotHeard(whisper: 2))
  registry.deliver_to(pid: first, message: sentinel)
  registry.deliver_to(pid: second, message: sentinel)
  let heard = SentByChat(tell: chat_tell.NotHeard(whisper: 1))
  assert [
      open_wait.received(
        from: first_got,
        what: "the first member's first message",
      ),
      open_wait.received(
        from: first_got,
        what: "the first member's next message",
      ),
    ]
    == [heard, sentinel]
    as "the first member took the line before the sentinel"
  assert [
      open_wait.received(
        from: second_got,
        what: "the second member's first message",
      ),
      open_wait.received(
        from: second_got,
        what: "the second member's next message",
      ),
    ]
    == [heard, sentinel]
    as "the second member took the line too: a send to a group reaches each member, not one"
}
