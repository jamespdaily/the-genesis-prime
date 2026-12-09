//// A path unlock on the whole server: a real connection, listener and store play a character of
//// path 2 (Scientist) whose account holds 100 Service Tokens, and the client is sent the
//// frames of the unlock. Expected values come from these places.
//// - `opcode.0x6bd` and `opcode.0x6be`: the request for path 3 is answered by a 0x06BE of result
////   0 with the unlocked paths 0b1100 (paths 2 and 3); a request for a path with fewer tokens
////   than the cost is answered by a 0x06BE of result 0xA3 with the paths the character holds.
//// - `opcode.0x967`: the new total is a 0x0967 of type 9, 100 less the cost 60 (GameFormula
////   2365, `path_window_test`), with both bonus words 0. Marked guess: it comes before the
////   0x06BE.
//// - Only those frames follow each request: the settled read ends at the connection's pong, so
////   a frame written after them would be in the list.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches. The
//// relog is `game_connection_path_unlock_store_test`.

import bots/game_client
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/platform/store/sql
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import support/path_unlock_support.{result_frame, service_token, total_frame}
import tools/owned_test

/// The account that holds the character, as the database has it.
fn account_of(pool pool: pog.Connection, character character: Int) -> Int {
  let assert Ok(pog.Returned(rows: [account], ..)) =
    pog.query("select account_id from character where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the character's account was read"
  account
}

fn request(path path: Int) -> BitArray {
  bit_stream.must(PathUnlockRequest(path:), path_unlock_request.encode)
}

pub fn a_path_unlock_on_the_real_socket_sends_the_total_then_the_new_unlocked_paths_and_nothing_else_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 9,
    )
  let assert Ok(_) =
    sql.add_account_currency(
      pool,
      account_of(pool:, character:),
      [service_token],
      [100],
    )
    as "the account holds 100 Service Tokens"
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
    })
  // The unlock of path 3 pays 60 of the 100.
  game_client.send_world(
    game:,
    message_id: path_unlock_request.message_id,
    body: request(path: 3),
  )
  let #(unlocked, have) = read_settled(time:, game:, have:)
  assert unlocked
    == [total_frame(total: 40), result_frame(result: 0, mask: 0b1100)]
    as "opcode.0x967 then opcode.0x6be: the total 40, then result 0 with paths 2 and 3, and nothing else"
  // The 40 left are fewer than the cost: one refusal, with the mask the unlock saved.
  game_client.send_world(
    game:,
    message_id: path_unlock_request.message_id,
    body: request(path: 0),
  )
  let #(refused, _) = read_settled(time:, game:, have:)
  assert refused == [result_frame(result: 0xA3, mask: 0b1100)]
    as "opcode.0x6bd: fewer tokens than the cost is one 0x06BE of 0xA3 with the paths held"
  game_client.close(game:)
  login_support.stop(started)
}
