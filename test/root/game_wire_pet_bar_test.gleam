//// The pet bar on the whole server: an Engineer presses its bot's button, orders the bot and
//// dismisses it over a real connection. The bar is put on by 0x016C (`opcode.0x16c`), a stance
//// is picked by 0x068E and answered by 0x068F (`opcode.0x68e`), and the bot's own button
//// sends 0x068A (`opcode.0x68a`). Every wait is for bytes the server writes, on the driven
//// clock.

import bots/game_client
import genesis_prime/data/message/action_bar_shortcuts.{ActionBarShortcuts}
import genesis_prime/data/message/pet_removed
import genesis_prime/data/message/pet_stance_changed.{PetStanceChanged}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/list
import gleam/result
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  new_player_at_level, read_settled, send_play, started_on,
}
import support/login_support
import tools/owned_test

/// The Spell4Base of the Artillerybot, the Engineer's bot button.
const artillerybot = 27_002

/// The bars the frames put on the client's action bars.
fn bars(frames: List(Frame)) -> List(action_bar_shortcuts.ActionBarShortcuts) {
  list.filter_map(frames, fn(sent) {
    case sent {
      Frame(0x16c, body) -> {
        let assert Ok(bar) = action_bar_shortcuts.decode(body)
          as "a 0x16c of the client's layout"
        Ok(bar)
      }
      _ -> Error(Nil)
    }
  })
}

// Whole server: the press, the stance pick and the dismiss cross the connection, the unit's rules and the map, and the answers are written on one socket in the order the client reads
pub fn a_player_orders_a_bot_and_dismisses_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = started_on(tables: character_tables.shared(), time:)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 2,
      level: 50,
    )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [#(bag_index, _), ..] =
    list.filter(
      game_client.loadout_in(frames: list.append(entry, settled)).abilities,
      fn(slot) { slot.1 == artillerybot },
    )
    as "the Engineer's bag holds the Artillerybot"
  game_client.press_ability(game:, client_cast_id: 1, bag_index:, target: 0)
  let #(pressed, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 3000)
  let #(later, have) = read_settled(time:, game:, have:)
  let assert [ActionBarShortcuts(1, 299, bot), ActionBarShortcuts(2, 499, own)] =
    bars(list.append(pressed, later))
    as "the command bar and the bot's bar"
  assert own == bot
  // Passive (4) for every pet.
  game_client.send_world(game:, message_id: 0x68e, body: <<0, 0, 0, 0, 4>>)
  let #(answered, have) = read_settled(time:, game:, have:)
  assert list.filter_map(answered, fn(sent) {
      case sent {
        Frame(0x68f, body) ->
          pet_stance_changed.decode(body) |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
    == [PetStanceChanged(unit_id: bot, stance: 4)]
  game_client.send_world(game:, message_id: 0x68a, body: <<
    2:32-little,
    0:32-little,
  >>)
  let #(ended, _) = read_settled(time:, game:, have:)
  assert list.contains(bars(ended), ActionBarShortcuts(2, 0, 0))
  assert list.contains(bars(ended), ActionBarShortcuts(1, 0, 0))
  assert list.filter_map(ended, fn(sent) {
      case sent {
        Frame(0x77f, body) ->
          pet_removed.decode(body) |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
    == [pet_removed.PetRemoved(unit_id: bot)]
  game_client.close(game:)
  login_support.stop(started)
}
