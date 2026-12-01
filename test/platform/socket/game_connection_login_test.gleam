//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover the hello and
//// what only the host decides at the login; every other decision of the login
//// is a row at the layer that makes it (`link_rows_l3_test`, `link_rule_test`).
////
//// Expected values come from these places.
//// - The hello: message 3 inside 0x3DC under the base key, which is the first
////   thing written, since any game server message before it ends the client's
////   login (0x1400370d0); its build, checksum and realm id (opcode.0x3).
//// - A closed socket ends the connection with nothing to tell and any other
////   socket failure with a warning (`client_connection.hear`).

import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogWarning, OtherSocketFailure}
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

pub fn on_connect_the_hello_is_the_first_thing_written_in_0x3dc_under_the_base_key_with_the_realm_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) =
    game_connection_support.accepted(game_connection_support.settings())
  assert support.asked(taken) == None
  assert !support.stops(taken)
  let assert [Frame(message_id: 0x0003, body:)] =
    game_connection_support.heard(taken, game_connection_support.base())
    as "opcode.0x3 and 0x1400370d0: the hello, opened under the base key, is the only thing written, so nothing travels before it"
  let assert Ok(hello) = server_hello.decode(body) as "opcode.0x3: the hello"
  assert hello
    == ServerHello(
      build: 16_042,
      realm_id: 5,
      unread_3: 0,
      unread_4: 0,
      unread_5: 0,
      unread_6: 0,
      unread_7: 0,
      message_table_checksum: 0x097998A0,
      unread_9: 0,
      unread_10: 0,
      unread_11: 0,
    )
    as "CheckAuthServerVersion 0x140037b70: build 16042 and checksum 0x097998A0; the realm's id from the settings; every field the client never reads is 0 (opcode.0x3)"
}

// Kept: the host maps a closed socket to the end that needs no notice and
// any other failure to a warning (`connected` in genesis_prime/connection/connection); the shared
// inputs are `login_rows_4_test`'s.
pub fn the_client_closing_a_socket_failure_and_a_late_answer_are_handled_as_in_the_login_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) =
    game_connection_support.feed(
      game_connection_support.connected(),
      step.OwnEvent(step.PeerClosed),
    )
  assert support.effects_of(taken) == [step.Stop]
    as "the client closed: nothing to tell it, nothing to log"
  list.each([step.ReadFailed, step.WriteFailed], fn(failed) {
    let #(_, taken) =
      game_connection_support.feed(
        game_connection_support.connected(),
        step.OwnEvent(failed(OtherSocketFailure(reason: "broken"))),
      )
    assert support.stops(taken)
    assert support.writes(taken) == []
      as "the socket failed: nothing more can be written"
    let assert [line] = support.logs_of(step: taken, level: LogWarning)
    assert line.about.peer == Some(support.peer)
  })
}
