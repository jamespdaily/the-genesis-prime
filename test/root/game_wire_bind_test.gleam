//// A bind at a Transmat Terminal on the whole server: a player stands three metres from the
//// terminal the planted world data holds (Creature2 26294, bind point 32, World 51, area 227),
//// right-clicks it, answers the client's Yes and relogs (the walk to the bind is
//// `game_wire_bind_support`). Expected values come from these places.
//// - `opcode.0x98`: the right-click of a bind creature is the 0x0098, the client's id and the
////   terminal's unit.
//// - `interaction.kind_4.offer`: the client asks Yes or No (ClientSideInteraction 175, Spell4
////   8566 of Spell4Base 7573) and answers with the 0x805 of Spell4Base 7573 plus one.
//// - `opcode.0x16d`: the server tells the client the bind with one 0x016D of the bind point's
////   id, written once the store has saved it.
//// - The relog reads the saved id and sends it in the 0x025E (`opcode.0x25e`, field
////   `bind_point`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/bind_point
import genesis_prime/data/message/player_character_state
import gleam/list
import platform/store/account_store_support
import root/game_wire_bind_support.{the_bind_point}
import support/driven_time
import support/login_support
import tools/owned_test
import unit/cast/cast_support

// Whole server: the bind at a Transmat Terminal is a cast and store flow: the 0x0098, the client's Yes in the 0x805, the one store request that saves the bind point and the 0x016D, and the 0x025E of the next entry need the connection, the unit, the character and the store together under a listener
pub fn a_bind_at_a_terminal_reaches_the_client_and_the_next_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let bound = game_wire_bind_support.bind_at_the_terminal(time:)
  assert !list.contains(cast_support.ids(frames: bound.started_cast), 0x07F4)
    && !list.contains(
      cast_support.ids(frames: bound.started_cast),
      bind_point.message_id,
    )
    as "opcode.0x7fd.csi: the cast starts and waits for the client's answer; nothing is bound yet"
  assert bound.confirmed.client_cast_id == 1
    && bound.confirmed.primary_target_unit_id == bound.terminal_id
    as "it answers the client's cast and names the terminal"
  assert list.contains(cast_support.ids(frames: bound.bound), 0x07F4)
    && list.contains(cast_support.ids(frames: bound.bound), 0x07FE)
    as "opcode.0x805, opcode.0x7f4: the answer 1 sends the go and the finish"
  let assert [told] =
    bot_frames.decoded(bound.bound, bind_point.message_id, bind_point.decode)
    as "opcode.0x16d: one 0x016D"
  assert told.bind_point_id == the_bind_point
    as "opcode.0x16d: it holds the terminal's bind point"
  assert account_store_support.bind_point_and_sequence_of(
      pool: bound.pool,
      character_id: bound.character,
    ).0
    == the_bind_point
    as "the store holds the bind point the client was told"
  // The relog: the saved bind point is in the 0x025E.
  let #(second_entry, _) =
    game_client.camp_and_play(
      game: bound.game,
      have: bound.have,
      character_id: bound.character,
    )
  let assert [entered] =
    bot_frames.decoded(
      second_entry,
      player_character_state.message_id,
      player_character_state.decode,
    )
    as "the next entry sends one 0x025E"
  assert entered.bind_point == the_bind_point
    as "opcode.0x25e: the next entry holds the bind point the character set"
  game_client.close(game: bound.game)
  login_support.stop(bound.started)
}
