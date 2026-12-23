//// The way back on a plot and off it on the whole server, the flow a real client walks: the
//// House button to its plot, the housing bar's Escape button back to the plot's arrival place,
//// the exit pad to where it came from, and the pad again after a relog on the plot. Expected
//// values come from these places.
//// - HousingPropertyInfo 35's place, WorldLocation2 17419: World 1229.
//// - Spell4Base 22919 is the recall bar's House item (Spell4 38408, castTime 10000) and
////   Spell4Base 25520 the housing bar's Escape item (GameFormula 801's Spell4 41323, castTime
////   0); the client walks the bag for the first item of each (`0x14077f8d0`, `0x14077faa0`).
//// - Spell4 41323 is "Teleport to safe area in front of house": the button leaves no world.
//// - Creature2 6153, the exit pad, at WorldLocation2 20537: activate spell 1817, castTime 2000.
//// - `opcode.0x16c`, `ActionBarShortcutSet.1553`: 0x016C puts the housing bar on bar 7.
//// - `opcode.0x83c`: the placement within a world stops the cast the client is making.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/quest_bot
import genesis_prime/data/message/action_bar_shortcuts.{
  type ActionBarShortcuts, ActionBarShortcuts,
}
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/relayed_movement.{Position}
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/recall_spells
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  await_settled, is_near, object_unit_of, players_placed, read_settled,
}
import support/login_support
import tools/owned_test

/// Where the player stands as it presses the House button, in World 51.
const came_from = #(4047.499, -820.8616, -1696.964)

/// Spell4 38408's castTime.
const house_cast_ms = 10_000

/// Creature2 6153, the plot's exit pad, and where it stands.
const exit_pad = 6153

const at_the_pad = #(1567.4266357421875, -707.1685180664062, 1323.069091796875)

/// Spell4 1817's castTime.
const pad_cast_ms = 2000

/// Longer than the global cooldown a press starts, so that the next is not refused for it.
const between_presses_ms = 2000

fn pressed(game game: Game, bag_index bag_index: Int) -> Nil {
  game_client.hold_ability(game:, bag_index:, target: 0, held: 1)
  game_client.hold_ability(game:, bag_index:, target: 0, held: 0)
}

/// The 0x016C messages among the frames, in order.
fn bars(frames frames: List(Frame)) -> List(ActionBarShortcuts) {
  bot_frames.decoded(
    frames,
    action_bar_shortcuts.message_id,
    action_bar_shortcuts.decode,
  )
}

/// The House button's press and the frames to the entry on the plot.
fn gone_home(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  bag_index bag_index: Int,
) -> #(List(Frame), BitArray) {
  pressed(game:, bag_index:)
  let #(started_cast, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: house_cast_ms)
  let #(moved, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry on the plot",
      found: fn(frames) {
        game_wire_support.count_of(frames:, message_id: 0x04E1) > 0
      },
    )
  #(list.append(started_cast, moved), have)
}

/// The player walked to the pad, any cooldown of a press before it over.
fn walked_to_the_pad(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  clock clock: Int,
) -> BitArray {
  let #(x, y, z) = at_the_pad
  game_client.move_to(game:, clock:, x:, y:, z:)
  let #(_, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: between_presses_ms)
  let #(_, have) = read_settled(time:, game:, have:)
  have
}

/// The Escape button's press by a player at the pad: it is placed at the plot's arrival place
/// within the world, with the bar left alone.
fn put_back(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  bag_index bag_index: Int,
) -> BitArray {
  pressed(game:, bag_index:)
  let #(frames, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the placement on the plot",
      found: fn(frames) {
        game_wire_support.count_of(frames:, message_id: 0x083C) > 0
      },
    )
  assert game_wire_support.count_of(frames:, message_id: 0x00AD) == 0
    as "the player changes no world"
  assert bars(frames:) == [] as "so the bar stays up and is not sent again"
  let assert [moved] =
    bot_frames.decoded(frames, unit_movement.message_id, unit_movement.decode)
    as "the player is placed once"
  let assert [Position(position), ..] = moved.commands
  assert is_near(
    left: game_client.standing(position),
    right: game_wire_support.skyplot_entry,
  )
    as "at the plot's arrival place"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  let #(before, after) = list.split_while(ids, fn(id) { id != 0x083C })
  assert list.contains(before, 0x07FE) && !list.contains(after, 0x07FE)
    as "opcode.0x83c stops the client's cast, so the button's own has ended before it"
  let assert [granted] =
    bot_frames.decoded(
      frames,
      client_control_granted.message_id,
      client_control_granted.decode,
    )
    as "and is given the control back"
  game_client.echo_control(game:, echo_value: granted.echo_value)
  have
}

/// The exit pad's use and the frames to the entry where the player came from: it arrives
/// there, and is sent no housing bar.
fn left_by_the_pad(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
) -> BitArray {
  let #(_, have) =
    quest_bot.activate(
      game:,
      have:,
      read: fn(game, have) { read_settled(time:, game:, have:) },
      client_cast_id:,
      unit_id:,
    )
  driven_time.advance(time:, ms: pad_cast_ms)
  let #(frames, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry where the player came from",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let assert [placed] = players_placed(frames:) as "the player is placed once"
  assert is_near(left: placed, right: came_from)
    as "the player arrives where it came from"
  assert bars(frames:) == [] as "and no housing bar is sent there"
  have
}

// Whole server: no test walks a client from the recall bar to its plot, about it by the housing bar's button and off it by the pad, across a relog; the return place crosses the unit, the character, the store and three maps
pub fn a_real_client_is_put_back_by_escape_house_and_leaves_its_plot_by_the_exit_pad_test() -> Nil {
  use <- owned_test.run(60_000)
  let the_bar = ActionBarShortcuts(bar: 7, shortcut_set_id: 1553, value: 0)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_home",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 14,
    )
  let _residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: 35,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 122,
    position: came_from,
  )
  game_wire_support.send_play(game:, character_id: character)
  let #(entered, have) =
    await_settled(
      time:,
      game:,
      have: <<>>,
      what: "the world entry",
      found: game_client.entry_ended,
    )
  let assert Ok(house) =
    game_client.bag_index_of_ability(
      frames: entered,
      spell4_base_id: recall_spells.house_item_base,
    )
    as "the entry's bag holds the item the House button presses"
  let assert Ok(escape) =
    game_client.bag_index_of_ability(
      frames: entered,
      spell4_base_id: recall_spells.escape_item_base,
    )
    as "the entry's bag holds the item the Escape button presses"

  let #(on_the_plot, have) = gone_home(time:, game:, have:, bag_index: house)
  assert bars(frames: on_the_plot) == [the_bar]
    as "the arrival on the plot puts the housing bar up"
  let have = walked_to_the_pad(time:, game:, have:, clock: 1000)
  let have = put_back(time:, game:, have:, bag_index: escape)
  let have = walked_to_the_pad(time:, game:, have:, clock: 2000)
  let have =
    left_by_the_pad(
      time:,
      game:,
      have:,
      client_cast_id: 1,
      unit_id: object_unit_of(frames: on_the_plot, creature_id: exit_pad),
    )

  // A relog where it now stands, then to the plot again and a relog there: the way back is
  // held by the store.
  let #(_, have) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let #(_, have) = read_settled(time:, game:, have:)
  let #(_, have) = gone_home(time:, game:, have:, bag_index: house)
  let #(again, have) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let #(rest, have) = read_settled(time:, game:, have:)
  let again = list.append(again, rest)
  let assert [placed] = players_placed(frames: again)
    as "the entry places the player once"
  assert is_near(left: placed, right: game_wire_support.skyplot_entry)
    as "the player logs back in on the plot"
  assert bars(frames: again) == [the_bar] as "with the housing bar"
  let have = walked_to_the_pad(time:, game:, have:, clock: 3000)
  let _last_bytes =
    left_by_the_pad(
      time:,
      game:,
      have:,
      client_cast_id: 2,
      unit_id: object_unit_of(frames: again, creature_id: exit_pad),
    )
  game_client.close(game:)
  login_support.stop(started)
}
