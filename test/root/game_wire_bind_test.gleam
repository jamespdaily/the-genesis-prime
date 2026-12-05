//// A bind at a Transmat Terminal on the whole server: a player stands three metres from the
//// terminal the planted world data holds (Creature2 26294, bind point 32, World 51, area 227),
//// right-clicks it, answers the client's Yes and relogs. Expected values come from these
//// places.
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
import genesis_prime/data/message/cast_bind_point.{CastBindPoint}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/static_object
import gleam/list
import platform/store/account_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  await_settled, new_player_at_level, read_settled, send_play, world_on,
}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// Creature2 26294's bind point, the one its spawn row (the world database's spawn 25841)
/// stands for.
const the_bind_point = 32

/// Spell4Base 7573, the base of the bind's Spell4 8566; the 0x805 holds it plus one.
const bind_spell4_base = 7573

/// The terminal's place (the world database's spawn 25841): World 51, area 227.
const terminal = #(3447.618, -943.3118, -398.8342)

/// The unit of the first type 19 object a 0x262 among the frames creates.
fn terminal_unit(frames frames: List(Frame)) -> Result(Int, Nil) {
  list.find_map(frames, fn(frame) {
    case frame.message_id == 0x0262 {
      False -> Error(Nil)
      True ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.ObjectCreated(
            unit_id:,
            unit_type: static_object.BindPoint,
            ..,
          )) -> Ok(unit_id)
          _ -> Error(Nil)
        }
    }
  })
}

pub fn a_bind_at_a_terminal_reaches_the_client_and_the_next_entry_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let started =
    world_on(
      folder: "test/fixture/world_data_bind",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 227,
    position: #(terminal.0 +. 3.0, terminal.1, terminal.2),
  )
  assert account_store_support.bind_point_and_sequence_of(
      pool:,
      character_id: character,
    ).0
    == 0
    as "a character that never bound holds no bind point"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert Ok(terminal_id) =
    terminal_unit(frames: list.append(entry, settled))
    as "opcode.0x262: the entry creates the terminal, a unit of type 19, for the player beside it"
  // The right-click: the client's 0x0098.
  let assert Ok(click) =
    cast_bind_point.encode(CastBindPoint(
      client_cast_id: 1,
      target_unit_id: terminal_id,
    ))
    as "the 0x0098 encodes"
  game_client.send_world(
    game:,
    message_id: cast_bind_point.message_id,
    body: click,
  )
  let #(started_cast, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the bind cast's 0x07FD",
      found: fn(frames) { list.contains(cast_support.ids(frames:), 0x07FD) },
    )
  assert !list.contains(cast_support.ids(frames: started_cast), 0x07F4)
    && !list.contains(
      cast_support.ids(frames: started_cast),
      bind_point.message_id,
    )
    as "opcode.0x7fd.csi: the cast starts and waits for the client's answer; nothing is bound yet"
  let assert [confirmed] =
    bot_frames.decoded(started_cast, 0x07FD, spell_cast_confirmed.decode)
    as "one 0x07FD"
  assert confirmed.client_cast_id == 1
    && confirmed.primary_target_unit_id == terminal_id
    as "it answers the client's cast and names the terminal"
  assert account_store_support.bind_point_and_sequence_of(
      pool:,
      character_id: character,
    ).0
    == 0
    as "the click alone binds nothing"
  // The client's Yes: the 0x805 of Spell4Base 7573 plus one.
  let assert Ok(answer) =
    client_side_interaction_result.encode(ClientSideInteractionResult(
      cast_id: confirmed.server_cast_id,
      result: interaction_result.Succeeded,
      spell4_base_id_plus_one: bind_spell4_base + 1,
    ))
    as "the 0x0805 encodes"
  game_client.send_world(
    game:,
    message_id: client_side_interaction_result.message_id,
    body: answer,
  )
  let #(bound, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the bind's 0x016D",
      found: fn(frames) {
        list.contains(cast_support.ids(frames:), bind_point.message_id)
      },
    )
  assert list.contains(cast_support.ids(frames: bound), 0x07F4)
    && list.contains(cast_support.ids(frames: bound), 0x07FE)
    as "opcode.0x805, opcode.0x7f4: the answer 1 sends the go and the finish"
  let assert [told] =
    bot_frames.decoded(bound, bind_point.message_id, bind_point.decode)
    as "opcode.0x16d: one 0x016D"
  assert told.bind_point_id == the_bind_point
    as "opcode.0x16d: it holds the terminal's bind point"
  assert account_store_support.bind_point_and_sequence_of(
      pool:,
      character_id: character,
    ).0
    == the_bind_point
    as "the store holds the bind point the client was told"
  // The relog: the saved bind point is in the 0x025E.
  let #(second_entry, _) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let assert [entered] =
    bot_frames.decoded(
      second_entry,
      player_character_state.message_id,
      player_character_state.decode,
    )
    as "the next entry sends one 0x025E"
  assert entered.bind_point == the_bind_point
    as "opcode.0x25e: the next entry holds the bind point the character set"
  game_client.close(game:)
  login_support.stop(started)
}
