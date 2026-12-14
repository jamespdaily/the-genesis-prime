//// The game connection's answer to the client's request for the reward rotation (message 0x07CC read
//// inside 0x038C). Expected values come from these places.
//// - `opcode.0x7cc`: the client sends one 32-bit content type, 0 to 6, and sends all seven at each
////   opening of the reward window; the committed recording `2026-12-03-select-gear-session` holds
////   them in bursts of seven in one read (14 requests, at sequences 132 and 194).
//// - `opcode.0x7ca`: the answer is the rotation of that content type; the server lists the
////   contents of type 2, which the quest reward window reads, so type 2 is the one request with
////   an answer and the other six get no frame.
//// - A type the client never sends (7) is a value its own reader refuses, so it ends the connection.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/reward_rotation
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{Character}
import gleam/bit_array
import gleam/list
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support
import support/quest_walker_support
import tools/owned_test

/// The connection in the world as a character of level 50, at which the rotation essence is open.
fn in_world_at_level_50() -> game_connection.State {
  quest_walker_support.in_world_as(
    tables: character_tables.shared(),
    quests: [],
    character: Character(..game_connection_support.world_character(), level: 50),
  )
}

pub fn the_game_connection_answers_a_wrapped_rotation_request_for_type_2_with_one_frame_and_logs_nothing_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = in_world_at_level_50()
  let burst =
    [0, 1, 2, 3, 4, 5, 6]
    |> list.map(fn(content_type) {
      game_connection_support.rotation_request(content_type:)
    })
    |> bit_array.concat
  let #(_, taken) = game_connection_support.read(state:, bytes: burst)
  let frames = game_connection_support.written(taken)
  assert list.map(frames, fn(frame) { frame.message_id })
    == [reward_rotation.message_id]
    as "seven requests, types 0 to 6, in one read: one 0x07CA, the type 2 answer"
  let assert [frame] = frames
  let assert Ok(told) = reward_rotation.decode(frame.body)
    as "the 0x07CA decodes"
  assert list.map(told.entries, fn(entry) { entry.content_id })
    == [41, 42, 43, 44]
    as "one entry for each content of type 2"
  assert list.all(told.entries, fn(entry) { entry.kind == 2 })
    as "each entry is a RewardRotationEssence row"
  assert support.unhandled_ids(taken) == []
    as "no request of the burst is logged as an unhandled game message"
  let #(state, refused) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.rotation_request(content_type: 7),
    )
  assert support.writes(refused) == []
    as "a type 7 is a value the client's reader refuses: nothing is written"
  assert list.length(support.logs_of(step: refused, level: step.LogError)) == 1
    as "one error line says what the client did"
  let #(_, ended) =
    game_connection_support.answer(
      state:,
      taken: refused,
      outcome: game_connection_support.place_saved(),
    )
  assert support.effects_of(ended) == [step.Stop]
    as "the place is saved as for any refused message, then the connection ends"
  Nil
}
