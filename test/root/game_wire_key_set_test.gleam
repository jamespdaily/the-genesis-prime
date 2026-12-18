//// A player's key bindings from a bot on the real tree, over real sockets: the cipher, the 0x038C
//// wrapper at kind 11, the connection, the character and the store. Expected values come from
//// these places.
//// - `opcode.0x56f`, `opcode.0x570`: the client saves its bindings with a 0x56F, asks for a set
////   with a 0x570 (0 for the account's, its character's id for the character's) and is answered
////   with a 0x56F of the same id; it expects no answer to a save, and an answer to every request,
////   with a count of 0 when nothing is saved.
//// - InputAction 49 and 50 are rows of the client's table (LimitedActionSet1 and 2).
//// - The server's choice (`genesis_prime/character/keys/keys`): another character's set id is
////   refused and answered by nothing.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import bots/key_set_bot
import genesis_prime/data/message/input_key_set
import genesis_prime/data/message/key_binding.{type KeyBinding, KeyBinding}
import genesis_prime/platform/store/store.{AccountId}
import pog
import support/driven_time
import support/game_wire_support.{in_select, new_player_at_level, send_play}
import support/login_support
import support/path_unlock_support.{account_of}
import tools/owned_test

/// A binding of the action with nine values the client reads, all different, the largest a 32-bit
/// field holds among them, and the three it never reads as 0.
fn binding(action_id action_id: Int, first first: Int) -> KeyBinding {
  KeyBinding(
    action_id:,
    device_1: first,
    device_2: first + 1,
    device_3: first + 2,
    code_1: first + 3,
    code_2: first + 4,
    code_3: 4_294_967_295,
    modifier_1: first + 6,
    modifier_2: first + 7,
    modifier_3: first + 8,
    unread_10: 0,
    unread_11: 0,
    unread_12: 0,
  )
}

// Whole server: key bindings saved then asked for: no layer below holds the sockets, the 0x038C wrapper, and the connection that takes the three messages to the character, whose asks to the store give the sets a relogin finds
pub fn key_set_whole_server_save_then_request_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 1,
    )
  send_play(game:, character_id:)
  let #(_burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  // Nothing saved: each request is answered with an empty set under the id asked.
  let #(answer, have) = key_set_bot.request(game:, have:, key_set_id: 0)
  assert answer.key_sets == [input_key_set(bindings: [], key_set_id: 0)]
    as "opcode.0x56f: the account's set, none saved, is answered empty under id 0"
  let #(answer, have) =
    key_set_bot.request(game:, have:, key_set_id: character_id)
  assert answer.key_sets
    == [input_key_set(bindings: [], key_set_id: character_id)]
    as "opcode.0x56f: the character's set, none saved, is answered empty under its id"
  // A set of another character is refused and answered by nothing.
  let #(answer, have) =
    key_set_bot.request(game:, have:, key_set_id: character_id + 1)
  assert answer.frames == []
    as "a request of another character's set is answered by nothing"
  // A save is answered by nothing; the sets then asked for are as saved, the account's in the
  // order of its action ids.
  let account_set = [
    binding(action_id: 50, first: 500),
    binding(action_id: 49, first: 490),
  ]
  let character_set = [binding(action_id: 49, first: 10)]
  let #(answer, have) =
    key_set_bot.save(game:, have:, key_set_id: 0, bindings: account_set)
  assert answer.frames == [] as "opcode.0x56f: a save is answered by nothing"
  let #(answer, have) =
    key_set_bot.save(
      game:,
      have:,
      key_set_id: character_id,
      bindings: character_set,
    )
  assert answer.frames == []
    as "a save of the character's set is answered by nothing"
  let #(answer, have) = key_set_bot.select(game:, have:, kind: 4)
  assert answer.frames == [] as "opcode.0x571: a choice is answered by nothing"
  let #(answer, have) = key_set_bot.request(game:, have:, key_set_id: 0)
  assert answer.key_sets
    == [
      input_key_set(
        bindings: [
          binding(action_id: 49, first: 490),
          binding(action_id: 50, first: 500),
        ],
        key_set_id: 0,
      ),
    ]
    as "the account's set is answered as saved, by action id"
  let #(answer, _have) =
    key_set_bot.request(game:, have:, key_set_id: character_id)
  assert answer.key_sets
    == [input_key_set(bindings: character_set, key_set_id: character_id)]
    as "the character's set is answered as saved"
  // The client leaves and comes back: the sets are what it saved.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character: character_id)),
    )
  send_play(game: next, character_id:)
  let #(_burst, have) = game_client.read_entry_kept(game: next, have: <<>>)
  let #(answer, have) = key_set_bot.request(game: next, have:, key_set_id: 0)
  assert answer.key_sets
    == [
      input_key_set(
        bindings: [
          binding(action_id: 49, first: 490),
          binding(action_id: 50, first: 500),
        ],
        key_set_id: 0,
      ),
    ]
    as "after a relogin the account's set is what was saved"
  let #(answer, _have) =
    key_set_bot.request(game: next, have:, key_set_id: character_id)
  assert answer.key_sets
    == [input_key_set(bindings: character_set, key_set_id: character_id)]
    as "after a relogin the character's set is what was saved"
  game_client.close(game: next)
  login_support.stop(started)
}

fn input_key_set(
  bindings bindings: List(KeyBinding),
  key_set_id key_set_id: Int,
) -> input_key_set.InputKeySet {
  input_key_set.InputKeySet(bindings:, key_set_id:)
}
