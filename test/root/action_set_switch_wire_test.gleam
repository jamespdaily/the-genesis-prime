//// The switch of the active action set on the whole server: a bot opens set 1 with Item2
//// 41263 (see `action_set_unlock_wire_test`), sends the client's 0x0174 for it, and logs in
//// again. Expected values come from these places.
//// - `opcode.0x174`: the set asked for, three bits, the message the client's set arrows send.
//// - `opcode.0x175`: the set and an `AbilityBook.CodeEnumSpecError`, 0 is Ok.
//// - `opcode.0x25e`: the entry's character state names the active action set.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/action_set_switch_request.{
  ActionSetSwitchRequest,
}
import genesis_prime/data/message/action_set_switch_result
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/item_use
import genesis_prime/data/message/player_character_state
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/path_unlock_support
import tools/owned_test

const unlock_item = 41_263

/// The set and error of each 0x0175.
fn switches(frames frames: List(Frame)) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    action_set_switch_result.message_id,
    action_set_switch_result.decode,
  )
  |> list.map(fn(result) { #(result.action_set_index, result.error) })
}

/// The active set each 0x025E names.
fn active_sets(frames frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    player_character_state.message_id,
    player_character_state.decode,
  )
  |> list.map(fn(state) { state.active_action_set })
}

// Whole server: the switch of the active set: the client's 0x0174 through the connection, the unit's copy of the new bar, the answer's bytes, the place save of a logout and the entry's 0x025E after a relog need a real connection and a real database
pub fn the_client_switches_sets_gets_0x175_and_finds_the_set_active_after_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 3,
    )
  item_charge_support.store_two_copies(pool:, character:, item2_id: unlock_item)
  game_wire_support.send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert active_sets(frames: burst) == [0] as "a new character is on set 0"
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: item_charge_support.bag_use_body(client_cast_id: 1, bag_index: 0),
  )
  let #(_, have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the opened set's 0x019D",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x019D })
      },
    )
  game_client.send_world(
    game:,
    message_id: action_set_switch_request.message_id,
    body: bit_stream.must(
      ActionSetSwitchRequest(action_set_index: 1),
      action_set_switch_request.encode,
    ),
  )
  let #(answered, _) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the switch's 0x0175",
      found: fn(frames) { switches(frames:) != [] },
    )
  assert switches(frames: answered) == [#(1, 0)] as "set 1, Ok"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.in_select(
      started:,
      port:,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  game_wire_support.send_play(game: again, character_id: character)
  let #(reentry, _) = game_client.read_entry_kept(game: again, have: <<>>)
  assert active_sets(frames: reentry) == [1]
  login_support.stop(started)
}
