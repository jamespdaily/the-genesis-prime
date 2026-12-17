//// The scripted client's poll (`game_client.poll`): what it gives of the bytes
//// it already holds before it waits for the server. Expected values come from
//// the wire: a game message arrives inside 0x03DC with every byte after its
//// length enciphered (opcode.0x3dc, `genesis_prime/platform/socket/encrypted_frame`),
//// and a read that held more than one message keeps the bytes beyond them
//// (`game_client.read_kept`), which a later read must use.

import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime/data/message/unit_destroyed
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/frame.{Frame}
import gleam/bit_array
import support/driven_time
import support/login_support
import tools/owned_test

// Whole server: the poll reads a connected socket that the STS listener holds open and writes nothing to; a plain socket pair could hold it (a lower-layer candidate, reported on the issue)
pub fn a_poll_gives_the_whole_messages_it_already_holds_without_waiting_for_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  // A socket the server writes nothing to: the STS listener answers only what
  // a client sends it.
  let socket = login_client.connect(login_support.ports(started).sts_port)
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  let game = game_client.new(socket:, cipher:, limit: socket_read.Open)
  let assert Ok(body) =
    unit_destroyed.encode(unit_destroyed.UnitDestroyed(
      unit_id: 9,
      chest_world_object_delay: 0,
    ))
  let assert Ok(whole) =
    encrypted_frame.wrap(GameWrapper, Frame(0x0355, body), cipher)
  let assert Ok(next) =
    encrypted_frame.wrap(GameWrapper, Frame(0x0355, body), cipher)
  let assert Ok(partial) = bit_array.slice(next, 0, 5)
  assert game_client.poll(
      game:,
      have: bit_array.append(whole, partial),
      wait_ms: 0,
    )
    == Ok(#([Frame(0x0355, body)], partial))
    as "the message held whole is given, and the start of the next kept"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the poll reads a connected socket that the STS listener holds open and writes nothing to; a plain socket pair could hold it (a lower-layer candidate, reported on the issue)
pub fn a_poll_with_a_bound_still_returns_empty_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  // The bots keep sitting by their own bound on `poll` (`sitting_bot`): a socket
  // that stays silent gives no messages and the bytes held, not a wait without end.
  let socket = login_client.connect(login_support.ports(started).sts_port)
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  let game = game_client.new(socket:, cipher:, limit: socket_read.Open)
  assert game_client.poll(game:, have: <<>>, wait_ms: 0) == Ok(#([], <<>>))
    as "no message and no bytes, once the bound has passed"
  game_client.close(game:)
  login_support.stop(started)
}
