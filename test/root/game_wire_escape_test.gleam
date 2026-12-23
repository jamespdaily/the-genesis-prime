//// Escape House on the whole server, the flow a real client walks: the House button to its
//// plot, the housing bar's Escape button back to where it came from, and the same after a
//// relog on the plot. Expected values come from these places.
//// - HousingPropertyInfo 35's place, WorldLocation2 17419: World 1229.
//// - Spell4Base 22919 is the recall bar's House item (Spell4 38408, castTime 10000) and
////   Spell4Base 25520 the housing bar's Escape item (GameFormula 801's Spell4 41323, castTime
////   0); the client walks the bag for the first item of each (`0x14077f8d0`, `0x14077faa0`).
//// - `opcode.0x16c`, `ActionBarShortcutSet.1553`: 0x016C puts the housing bar on bar 7.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client.{type Game}
import genesis_prime/data/message/action_bar_shortcuts.{ActionBarShortcuts}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/recall_spells
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  await_settled, is_near, players_placed, read_settled,
}
import support/login_support
import tools/owned_test

/// Where the player stands as it presses the House button, in World 51.
const came_from = #(4047.499, -820.8616, -1696.964)

/// Spell4 38408's castTime.
const house_cast_ms = 10_000

/// The bag index of the first item of the Spell4Base in the entry's frames.
fn bag_index_of(frames frames: List(Frame), base base: Int) -> Int {
  let assert [#(bag_index, _), ..] =
    list.filter(game_client.loadout_in(frames:).abilities, fn(slot) {
      slot.1 == base
    })
    as "the entry's bag holds the item the button presses"
  bag_index
}

fn pressed(game game: Game, bag_index bag_index: Int) -> Nil {
  game_client.hold_ability(game:, bag_index:, target: 0, held: 1)
  game_client.hold_ability(game:, bag_index:, target: 0, held: 0)
}

/// The bodies of the 0x016C frames, in order.
fn bars(frames frames: List(Frame)) -> List(BitArray) {
  list.filter_map(frames, fn(sent) {
    case sent.message_id == action_bar_shortcuts.message_id {
      True -> Ok(sent.body)
      False -> Error(Nil)
    }
  })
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

/// The Escape button's press and the frames to the entry where the player came from: it
/// arrives there, and is sent no housing bar.
fn escaped(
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
      what: "the entry where the player came from",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let assert [placed] = players_placed(frames:) as "the player is placed once"
  assert is_near(left: placed, right: came_from)
    as "the player arrives where it came from"
  assert bars(frames:) == [] as "and no housing bar is sent there"
  have
}

// Whole server: no test walks a client from the recall bar to its plot and back by the housing bar's button, across a relog; the return place crosses the unit, the character, the store and three maps
pub fn a_real_client_escapes_its_plot_to_where_it_came_from_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(the_bar) =
    action_bar_shortcuts.encode(ActionBarShortcuts(
      bar: 7,
      shortcut_set_id: 1553,
      value: 0,
    ))
    as "the housing bar encodes"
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
  let house = bag_index_of(frames: entered, base: recall_spells.house_item_base)
  let escape =
    bag_index_of(frames: entered, base: recall_spells.escape_item_base)

  let #(on_the_plot, have) = gone_home(time:, game:, have:, bag_index: house)
  assert bars(frames: on_the_plot) == [the_bar]
    as "the arrival on the plot puts the housing bar up"
  let have = escaped(time:, game:, have:, bag_index: escape)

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
  let _last_bytes = escaped(time:, game:, have:, bag_index: escape)
  game_client.close(game:)
  login_support.stop(started)
}
