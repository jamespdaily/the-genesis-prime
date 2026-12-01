//// The entries and environments the tutorial bot's tests play over: the frames an entry of the
//// Exile's first quest holds for a given bag, and the bot's environment on the committed fixture's
//// rows. The player's vector is the client's (`vector.opcode.0x262.roxo_alive`).

import bots/fight_plan
import bots/game_client.{type Game}
import bots/login_client
import bots/socket_read
import bots/tutorial_bot
import genesis_prime/data/message/chat_channel_joined.{ChatChannelJoined}
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/list
import gleam/option.{type Option}
import gleam/set.{type Set}
import support/frame_peer
import support/loadout_support
import support/message_support
import support/spell_tables

/// The unit of the character of the client's vector `vector.opcode.0x262.roxo_alive`
/// (`character_message_vector_test`), which the bot places itself by.
const player_vector =
  "0100000054000000000000004000e02105f0068007f006000230054007f006d006000730074007f006e006500630020000000000000000000000000000000001800800000000000010c44cfb639168913c70dfdffd908003000084210000842100000000008053e0140000000000000000000000004000000000000000000040000000000000000000000000"

/// The Medic's bag: Discharge, Gamma Rays and Paralytic Surge, Spell4Base 38201, 16322 and
/// 26543 (Spell4 42352's spell4BaseId) at bag index 0 to 2.
pub const medic_bag = [#(0, 38_201), #(1, 16_322), #(2, 26_543)]

/// The frames of an entry that granted `quest_id` and gave the ability bag `bag`, as
/// bag slot and Spell4Base: the player's unit, the control grant, the zone channel and
/// the grant's 0x35C.
pub fn entry_with(
  quest_id quest_id: Int,
  bag bag: List(#(Int, Int)),
) -> List(Frame) {
  let #(state_id, state_body) =
    message_support.quest_state_frame(quest: quest_id, state: 1)
  list.flatten([
    [
      Frame(message_id: 0x0262, body: message_support.hex(player_vector)),
      message_support.encoded_frame(
        0x0636,
        client_control_granted.encode(ClientControlGranted(
          echo_value: 5,
          reset_movement: 0,
          unit_id: 1,
        )),
      ),
      message_support.encoded_frame(
        0x01BC,
        chat_channel_joined.encode(ChatChannelJoined(
          channel_type: 9,
          channel_id: 1,
          name: "",
          unread_4: 0,
          custom_channel_slot: 0,
          unread_6: 0,
        )),
      ),
    ],
    list.map(bag, fn(held) {
      loadout_support.added(item: loadout_support.item(
        location: 4,
        index: held.0,
        id: held.1,
      ))
    }),
    [Frame(message_id: state_id, body: state_body)],
  ])
}

/// A connection to a peer that writes nothing, whose reads end by `limit`.
pub fn peer_game(limit limit: socket_read.Limit) -> Game {
  let #(listener, port) = frame_peer.listen()
  frame_peer.write_once_accepted(listener, <<>>)
  game_client.new(
    socket: login_client.connect(port),
    cipher: game_client.session_cipher(session_key: <<1:128>>),
    limit:,
  )
}

/// The bot's environment over the fixture's rows, which moves no clock and reads nothing.
pub fn env(spawns spawns: Option(Set(Int))) -> tutorial_bot.Env {
  tutorial_bot.Env(
    advance: fn(_) { Nil },
    rows: fight_plan.Rows(
      plans: spell_tables.fixture_plans(),
      areas: spell_tables.fixture_areas(),
      aggro_range_metres: 10.0,
    ),
    settled: fn(_) { Nil },
    reading: fn(_, have) { #([], have) },
    spawns:,
  )
}
