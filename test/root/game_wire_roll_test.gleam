//// The client's slash command random, on the real tree and the scripted client (`game_client`):
//// the request 0x071B is answered with 0x071C to the roller. Expected values come from these
//// places.
//// - `opcode.0x71b`, `opcode.0x71c`: the layouts the generated codecs hold; the client sends the
////   identity and the result as zeros, and the result names the realm and character of the
////   roller, the range asked and the number drawn.
//// - `0x14063f320`: the client sends a request only for a minimum at most the maximum, so a
////   request of a minimum above the maximum is one it would not send, and nothing is answered.
//// - The server's choices: the number is drawn in the range with both ends included, and the
////   answer names the connection's own player.

import bots/game_client
import genesis_prime/data/message/random_roll_result.{type RandomRollResult}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support
import support/login_support
import support/message_support
import tools/owned_test

/// The body of a request as the client sends it: the identity and the result zero.
fn request_body(min min: Int, max max: Int) -> BitArray {
  message_support.packed([#(14, 0), #(64, 0), #(32, min), #(32, max), #(32, 0)])
}

// Whole server: a slash roll is decoded by the connection, drawn by the character from the connection's stream and written back, which needs the listener, the connection and the character together
pub fn roll_whole_server_slash_roll_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let realm = started.settings.game.settings.realm_id
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Roll Qu",
      class_id: 4,
      level: 9,
    )
  game_wire_support.send_play(game:, character_id: character)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  // Three requests in order: 1 to 100, one the client would not send (the minimum above the
  // maximum), and 5 to 5, whose only number is 5.
  game_client.send_worlds(game:, messages: [
    #(0x071B, request_body(min: 1, max: 100)),
    #(0x071B, request_body(min: 101, max: 100)),
    #(0x071B, request_body(min: 5, max: 5)),
  ])
  let #(frames, _have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the 0x071C answers of the two requests the client may send",
      found: fn(frames) { list.length(results_in(frames:)) >= 2 },
    )
  let assert [first, second] = results_in(frames:)
    as "exactly two results: the refused request is not answered"
  assert first.realm == realm && first.character_id == character
    as "opcode.0x71c: the answer names the roller's own realm and character"
  assert first.min == 1 && first.max == 100
    as "the answer echoes the range asked"
  assert first.result >= 1 && first.result <= 100
    as "the number is drawn inside the range"
  assert second
    == random_roll_result.RandomRollResult(
      realm:,
      character_id: character,
      min: 5,
      max: 5,
      result: 5,
    )
    as "a range of one number gives that number, and the answers keep the order asked"
  game_client.close(game:)
  login_support.stop(started)
}

/// The 0x071C results among the frames read, decoded.
fn results_in(frames frames: List(Frame)) -> List(RandomRollResult) {
  connection_support.decoded(frames, 0x071C, random_roll_result.decode)
}
