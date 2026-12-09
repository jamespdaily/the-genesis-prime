//// A path change on the whole server: a real connection, listener and store play a character of
//// path 2 (Scientist) in a zone with path episodes, whose account holds 100 Service Tokens and
//// which holds paths 2 and 3, and the client is sent the frames of each change. Expected values
//// come from these places.
//// - `opcode.0x6b2`, `opcode.0x6b3` and `opcode.0x6bc`: the first request, for path 3 with no
////   change before, is a free change: a 0x06B3 of result 0, then a 0x06BC of path 3 with the
////   mask 0b1100, the experience the character holds (none) and the days 0.0 (the change is at
////   the clock), then the path log. The same request a moment later is inside the cooldown of
////   1,800 s (GameFormula 2366, `path_window_test`) and is refused with a 0x06B3 of 0xA6 only;
////   with the pay flag it takes the fee 10 of the 100 tokens: the 0x06B3 of result 0, the
////   0x0967 of total 90 (marked guess: it comes before the 0x06BC, `path_unlock_support`'s
////   frame of the unlock), the 0x06BC of path 2 and the log.
//// - The path log is the 0x06B4 clear, the episodes of the path in the zone (0x06B5) and the
////   current episode (0x06BF); its bodies are `character_path_change_rule_test`'s, so this
////   test reads the order and the kinds of the frames.
//// - Only those frames follow each request: the settled read ends at the connection's pong, so
////   a frame written after them would be in the list.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches. The
//// relog is `game_connection_path_change_store_test`.

import bots/game_client
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{PathExperience}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import support/path_change_support.{path_frame, result_frame, zone_of_episodes}
import support/path_unlock_support.{service_token, total_frame}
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

fn request(path path: Int, pays pays: Int) -> BitArray {
  bit_stream.must(
    PathChangeRequest(path:, pays_to_skip_cooldown: pays),
    path_change_request.encode,
  )
}

/// The ids of the frames after the 0x06BC: the path log of the change.
fn after_the_path(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
  |> list.drop_while(fn(id) { id != 0x06BC })
  |> list.drop(1)
}

/// Whether the ids are the path log of a change: the clear, at least one episode, the current
/// episode.
fn is_the_path_log(ids ids: List(Int)) -> Bool {
  case ids {
    [0x06B4, ..rest] ->
      case list.reverse(rest) {
        [0x06BF, ..episodes] ->
          episodes != [] && list.all(episodes, fn(id) { id == 0x06B5 })
        _ -> False
      }
    _ -> False
  }
}

/// The frames up to and including the 0x06BC.
fn up_to_the_path(frames frames: List(Frame)) -> List(Frame) {
  let #(before, from) =
    list.split_while(frames, fn(frame) { frame.message_id != 0x06BC })
  list.append(before, list.take(from, 1))
}

pub fn a_path_change_on_the_real_socket_sends_the_frames_in_order_and_a_refusal_sends_one_0x06b3_test() -> Nil {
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
  let place = zone_of_episodes()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(place),
    world_zone_id: start_place.world_zone_id(place),
    position: #(
      start_place.x(place),
      start_place.y(place),
      start_place.z(place),
    ),
  )
  account_store_support.set_character_int(
    pool:,
    column: "unlocked_paths",
    character_id: character,
    value: 0b1100,
  )
  let assert Ok(_) =
    sql.add_account_currency(
      pool,
      account_of(pool:, character:),
      [service_token],
      [100],
    )
    as "the account holds 100 Service Tokens"
  let nothing =
    PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
    })
  // No change before: path 3 is free.
  game_client.send_world(
    game:,
    message_id: path_change_request.message_id,
    body: request(path: 3, pays: 0),
  )
  let #(changed, have) = read_settled(time:, game:, have:)
  assert up_to_the_path(frames: changed)
    == [
      result_frame(result: 0),
      path_frame(path: 3, experience: nothing, mask: 0b1100, days: 0.0),
    ]
    as "opcode.0x6b3 then opcode.0x6bc: result 0, then path 3 with the mask held and the days 0.0, and no 0x0967 for a free change"
  assert is_the_path_log(ids: after_the_path(frames: changed))
    as "the clear, the episodes of path 3 in the zone and the current episode follow, in that order"
  // A moment later the cooldown holds: path 2 without the pay flag is one refusal.
  game_client.send_world(
    game:,
    message_id: path_change_request.message_id,
    body: request(path: 2, pays: 0),
  )
  let #(refused, have) = read_settled(time:, game:, have:)
  assert refused == [result_frame(result: 0xA6)]
    as "GameFormula 2366: inside the cooldown, a request that does not pay is one 0x06B3 of 0xA6"
  // With the pay flag the fee 10 of the 100 tokens ends the cooldown.
  game_client.send_world(
    game:,
    message_id: path_change_request.message_id,
    body: request(path: 2, pays: 1),
  )
  let #(paid, _) = read_settled(time:, game:, have:)
  assert up_to_the_path(frames: paid)
    == [
      result_frame(result: 0),
      total_frame(total: 90),
      path_frame(path: 2, experience: nothing, mask: 0b1100, days: 0.0),
    ]
    as "opcode.0x6b3, opcode.0x967 and opcode.0x6bc: result 0, the total 100 less the fee 10, then path 2"
  assert is_the_path_log(ids: after_the_path(frames: paid))
    as "the path log of path 2 follows the 0x06BC"
  game_client.close(game:)
  login_support.stop(started)
}
