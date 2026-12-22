//// The switch of the active action set on the whole server: a bot opens set 1 with Item2
//// 41263 (see `action_set_unlock_wire_test`), sends the client's 0x0174 for it, and logs in
//// again. Expected values come from these places.
//// - `opcode.0x174`: the set asked for, three bits, the message the client's set arrows send.
//// - `opcode.0x175`: the set and an `AbilityBook.CodeEnumSpecError`, 0 is Ok.
//// - `opcode.0x25e`: the entry's character state names the active action set.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import character/ability/limited_action_set_support as action_sets
import genesis_prime/data/message/action_set_switch_request.{
  ActionSetSwitchRequest,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/player_character_state
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/action_set_wire_support.{Holder}
import support/game_wire_support
import support/login_support
import tools/owned_test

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
  let holder = action_set_wire_support.entered_holder()
  let Holder(time:, started:, game:, burst:, ..) = holder
  assert active_sets(frames: burst) == [0] as "a new character is on set 0"
  let #(_, have) = action_set_wire_support.use_first_copy(holder:)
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
      found: fn(frames) { action_sets.switch_answers(frames:) != [] },
    )
  assert action_sets.switch_answers(answered) == [#(1, 0)] as "set 1, Ok"
  let reentry = action_set_wire_support.relog(holder:)
  assert active_sets(frames: reentry) == [1]
  login_support.stop(started)
}
