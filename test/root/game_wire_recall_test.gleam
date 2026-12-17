//// A recall from the Stuck window on the whole server: a player who has bound at a Transmat
//// Terminal presses the bind recall, waits out the cast and is put back beside the terminal; a
//// player who holds a residence presses the House recall, waits out the cast and arrives in
//// their own instance of the Skyplot. Expected values come from these places.
//// - `opcode.0x831`: the client sends the action (1 for the bind) and its own cast id, and
////   waits for the server's 0x07FD under that id.
//// - Spell4 49881 (GameFormula 971's dataint0): castTime 10000 ms. Nothing moves before the
////   cast has run, and its end is the Teleport's go.
//// - The place is the terminal's spawn row (World 51, the planted world data's spawn 25841)
////   moved three units in front of where it faces and 1.5 up, a marked server guess: the
////   client's tables give no place for a Teleport effect whose data is 0.
//// - The move is the map's leave and join of any move to a place (`character_rule`
////   `map_change_taken`), so the client is sent the entry burst again, and the 0x0262 of its
////   own unit places it.
//// - The Recall frame's button (`0x1405c9900`): it casts the first Spell4Base 7575 item of the
////   ability bag, found from index 0, as a 0x04DB of that bag index under the default
////   hold-to-continue setting, as a 0x009A with a cast id of its own otherwise. Spell4 8568
////   (GameFormula 777, tier 1 of Spell4Base 7575) has castTime 10000 ms, and the cast ends
////   in the same Teleport as the Stuck window's.
//// - Spell4 49882 (GameFormula 972's dataint0), the House recall: castTime 10000 ms, as the bind's.
////   The Stuck window offers it to a residence owner only (`UI/Stuck/Stuck.lua:71`), and its end
////   takes the owner to HousingPropertyInfo 35's place, WorldLocation2 17419 (World 1229,
////   WorldZone 1136, at 1573.51, -707.93, 1322.66), in the map of the owner's residence: the move
////   is the same leave and join, whose entry in the Skyplot sends the housing messages (0x010E,
////   0x04DF, 0x04E1: `housing.entry_order`) the loading screen waits for. Their order is the
////   world entry's own test; here each is sent once, in the move.
//// - The recall bar's House button (GCBar entry 19, GameFormula 778's dataint0, Spell4 38408 of
////   Spell4Base 22919): castTime 10000 ms. Like the Recall frame's button it presses the first
////   item of its Spell4Base the bag holds, found from index 0, as an ability press by bag index
////   (0x04DB here). A residence owner's entry sends that item after the Recall Ability item (a
////   marked guess for its place), in the burst that sends 0x010E; the cast ends in the same
////   House move as the Stuck window's.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/recall_action.{RecallBind, RecallHouse}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/list
import gleam/string
import gleam_community/maths
import pog
import root/game_wire_bind_support.{terminal, terminal_yaw}
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, read_settled}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// The client's id of its recall cast, after the bind's 1.
const recall_cast_id = 2

/// Spell4 49881's castTime, and Spell4 8568's: the recall's cast is 10 s on either.
const cast_ms = 10_000

/// The Recall Ability item's Spell4Base.
const recall_item_base = 7575

/// The House item of the recall bar's House button, Spell4Base 22919.
const house_item_base = 22_919

/// The client's id of its cast of the Recall frame's button under the hold-off setting.
const frame_cast_id = 2

/// The two forms the client's press of an ability takes.
type Wire {
  /// 0x04DB: the key goes down and comes up (the default hold-to-continue setting).
  KeyDownThenUp
  /// 0x009A: one press with a cast id of the client's own (hold-to-continue off).
  OnePress
}

/// The places the 0x262s among the frames create a player at.
fn players_placed(frames frames: List(Frame)) -> List(#(Float, Float, Float)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == 0x0262 {
      False -> Error(Nil)
      True ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.PlayerCreated(unit:)) ->
            Ok(game_client.placed_at(unit:))
          _ -> Error(Nil)
        }
    }
  })
}

/// Whether two places are within a centimetre of each other on each axis.
fn is_near(a: #(Float, Float, Float), b: #(Float, Float, Float)) -> Bool {
  float.absolute_value(a.0 -. b.0) <. 0.01
  && float.absolute_value(a.1 -. b.1) <. 0.01
  && float.absolute_value(a.2 -. b.2) <. 0.01
}

/// What the player does once the press has started the cast: the player stays until the
/// cast's 10000 ms have run, and then leaves the map and joins in front of the terminal.
fn lands_at_the_terminal(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  started started: List(Frame),
) -> Nil {
  // The place the recall lands at: three units in front of the terminal's facing, 1.5 up.
  let landing = #(
    terminal.0 -. 3.0 *. maths.sin(terminal_yaw),
    terminal.1 +. 1.5,
    terminal.2 -. 3.0 *. maths.cos(terminal_yaw),
  )
  assert players_placed(frames: started) == []
    as "the press moves nobody: the teleport is the end of the cast"
  // One millisecond short of the cast's 10000 ms nothing has moved.
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: early) == []
    as "Spell4 49881's castTime is 10000: nothing moves before it has run"
  // At the end of the cast the player leaves the map and joins at the bind place.
  driven_time.advance(time:, ms: 1)
  let #(moved, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the bind place",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let assert [placed] = players_placed(frames: moved)
    as "the join writes the player's own 0x0262 once"
  assert is_near(placed, landing)
    as "the player is placed three units in front of the terminal, 1.5 up"
  assert !is_near(placed, #(terminal.0 +. 3.0, terminal.1, terminal.2))
    as "and so not where it stood when it pressed"
}

// Whole server: the recall needs the connection, the unit, the cast, the character and the map together under a listener (the 10 s cast, the leave and the join at the bind place), which no layer below holds
pub fn a_recall_from_the_stuck_window_lands_at_the_terminal_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let bound = game_wire_bind_support.bind_at_the_terminal(time:)
  let game = bound.game
  // The client's press of the bind recall.
  let assert Ok(press) =
    stuck_recall.encode(StuckRecall(
      action: RecallBind,
      client_cast_id: recall_cast_id,
    ))
    as "the 0x0831 encodes"
  game_client.send_world(
    game:,
    message_id: stuck_recall.message_id,
    body: press,
  )
  let #(started, have) =
    await_settled(
      time:,
      game:,
      have: bound.have,
      what: "the recall cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  let assert [confirmed] =
    bot_frames.decoded(started, 0x07FD, spell_cast_confirmed.decode)
    as "opcode.0x831: one 0x07FD answers the press"
  assert confirmed.client_cast_id == recall_cast_id
    as "opcode.0x831: it answers under the client's own cast id"
  lands_at_the_terminal(time:, game:, have:, started:)
  game_client.close(game:)
  login_support.stop(bound.started)
}

// Whole server: the recall needs the connection, the unit, the cast, the character and the map together under a listener (the 10 s cast, the leave and the join at the bind place), which no layer below holds
pub fn a_recall_from_the_recall_frame_lands_at_the_terminal_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([KeyDownThenUp, OnePress], fn(wire) {
    let time = driven_time.new()
    let bound = game_wire_bind_support.bind_at_the_terminal(time:)
    let game = bound.game
    // The client walks the bag from index 0 for the first item of Spell4Base 7575; the
    // frame's button is that item's bag index.
    let assert [#(bag_index, _), ..] =
      list.filter(
        game_client.loadout_in(frames: bound.entered).abilities,
        fn(slot) { slot.1 == recall_item_base },
      )
      as "the entry's bag holds the Recall Ability item, so the frame's button has an item to press"
    case wire {
      KeyDownThenUp -> {
        game_client.hold_ability(game:, bag_index:, target: 0, held: 1)
        game_client.hold_ability(game:, bag_index:, target: 0, held: 0)
      }
      OnePress ->
        game_client.press_ability(
          game:,
          client_cast_id: frame_cast_id,
          bag_index:,
          target: 0,
        )
    }
    let #(started, have) =
      await_settled(
        time:,
        game:,
        have: bound.have,
        what: "the recall cast's answer",
        found: fn(frames) { cast_support.cast_lines(frames:) != [] },
      )
    case wire {
      // A held key is answered by the server's own cast id and the cast's 0x07FF, with no
      // 0x07FD (`cast.hold_answer`), and the 0x07FF names the spell the press cast.
      KeyDownThenUp -> {
        assert list.any(cast_support.cast_lines(frames: started), fn(line) {
          string.starts_with(line, "started k1 8568 root 8568 parent 0")
        })
          as "opcode.0x4db: the press casts Spell4 8568, the Recall Ability item's tier 1 spell"
      }
      // A 0x009A is answered by one 0x07FD under the client's own cast id; the spell is not
      // in it, so this branch shows that the press casts a recall that lands the player at the
      // bind point after 10000 ms. Which spell it is shows in the held-key branch above, whose
      // 0x07FF names Spell4 8568, and in cast_recall_test.
      OnePress -> {
        let assert [confirmed] =
          bot_frames.decoded(started, 0x07FD, spell_cast_confirmed.decode)
          as "opcode.0x9a: one 0x07FD answers the press"
        assert confirmed.client_cast_id == frame_cast_id
          as "opcode.0x9a: it answers under the client's own cast id"
      }
    }
    lands_at_the_terminal(time:, game:, have:, started:)
    game_client.close(game:)
    login_support.stop(bound.started)
  })
}

/// HousingPropertyInfo 35, the client's one Skyplot property; a residence stands on it.
const the_property = 35

/// WorldLocation2 17419, HousingPropertyInfo 35's place in World 1229.
const skyplot_entry = #(1573.510009765625, -707.93359375, 1322.6600341796875)

/// How many of the frames are of the message.
fn count_of(frames frames: List(Frame), message_id message_id: Int) -> Int {
  list.count(frames, fn(frame) { frame.message_id == message_id })
}

// Whole server: the recall needs the connection, the unit, the cast, the character and the map together under a listener (the 10 s cast, the leave and the join at the bind place), which no layer below holds
pub fn a_house_recall_from_the_stuck_window_lands_in_the_owners_instance_of_the_skyplot_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_bind",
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
      level: 10,
    )
  // A residence the store holds: the login reads it, so the client takes the player as an owner
  // and offers the House button.
  let residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: the_property,
    )
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: list.append(entry, settled))
    |> list.all(fn(placed) { !is_near(placed, skyplot_entry) })
    as "the owner enters outside the Skyplot's entry place"
  // The client's press of the House recall.
  let assert Ok(press) =
    stuck_recall.encode(StuckRecall(
      action: RecallHouse,
      client_cast_id: recall_cast_id,
    ))
    as "the 0x0831 encodes"
  game_client.send_world(
    game:,
    message_id: stuck_recall.message_id,
    body: press,
  )
  let #(started_cast, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the House recall cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  let assert [confirmed] =
    bot_frames.decoded(started_cast, 0x07FD, spell_cast_confirmed.decode)
    as "opcode.0x831: one 0x07FD answers the press"
  assert confirmed.client_cast_id == recall_cast_id
    as "opcode.0x831: it answers under the client's own cast id"
  assert players_placed(frames: started_cast) == []
    as "the press moves nobody: the teleport is the end of the cast"
  // One millisecond short of the cast's 10000 ms nothing has moved and no housing message of the
  // Skyplot's entry is sent.
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: early) == []
    as "Spell4 49882's castTime is 10000: nothing moves before it has run"
  assert count_of(frames: early, message_id: 0x04DF) == 0
    && count_of(frames: early, message_id: 0x04E1) == 0
    as "and the residence is not sent before the owner is in the Skyplot"
  // At the end of the cast the owner leaves the map and joins in the map of their residence, at
  // the entry place, with the entry's housing messages after it.
  driven_time.advance(time:, ms: 1)
  let #(moved, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the Skyplot's entry place",
      found: fn(frames) { count_of(frames:, message_id: 0x04E1) > 0 },
    )
  let assert [placed] = players_placed(frames: moved)
    as "the join writes the player's own 0x0262 once"
  assert is_near(placed, skyplot_entry)
    as "the owner is placed at WorldLocation2 17419, HousingPropertyInfo 35's place"
  assert count_of(frames: moved, message_id: 0x010E) == 1
    && count_of(frames: moved, message_id: 0x04DF) == 1
    && count_of(frames: moved, message_id: 0x04E1) == 1
    as "the entry burst sends the housing basics, the residence and its plots once each"
  let assert [message] =
    world_entry_support.housing_residences_of(frames: moved)
    as "one 0x04DF"
  let assert [record] = message.residences as "with one record"
  assert record.residence_id == residence_id
    && record.property_info_id == the_property
    as "the record is the owner's residence, on HousingPropertyInfo 35"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the recall needs the connection, the unit, the cast, the character and the map together under a listener (the 10 s cast, the leave and the join at the bind place), which no layer below holds
pub fn a_house_press_on_the_recall_bar_lands_in_the_owners_instance_of_the_skyplot_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_bind",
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
      level: 10,
    )
  let residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: the_property,
    )
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let entered = list.append(entry, settled)
  assert players_placed(frames: entered)
    |> list.all(fn(placed) { !is_near(placed, skyplot_entry) })
    as "the owner enters outside the Skyplot's entry place"
  // The client walks the bag from index 0 for the first item of Spell4Base 22919; the bar's
  // button is that item's bag index. The owner's entry sent it right after the Recall Ability
  // item, in the burst that sent 0x010E.
  let abilities = game_client.loadout_in(frames: entered).abilities
  let assert [#(recall_index, _), ..] =
    list.filter(abilities, fn(slot) { slot.1 == recall_item_base })
    as "the entry's bag holds the Recall Ability item"
  let assert [#(bag_index, _), ..] =
    list.filter(abilities, fn(slot) { slot.1 == house_item_base })
    as "an owner's entry bag holds the House item, so the bar's House button has an item to press"
  assert bag_index == recall_index + 1
    as "the House item is the bag's next item after the Recall Ability item"
  assert count_of(frames: entered, message_id: 0x010E) == 1
    as "the burst that sent the item sent the housing basics"
  // The client's press of the bar's button, as a 0x04DB of the bag index under its default
  // hold-to-continue setting.
  game_client.hold_ability(game:, bag_index:, target: 0, held: 1)
  game_client.hold_ability(game:, bag_index:, target: 0, held: 0)
  let #(started_cast, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the House recall cast's answer",
      found: fn(frames) { cast_support.cast_lines(frames:) != [] },
    )
  assert list.any(cast_support.cast_lines(frames: started_cast), fn(line) {
    string.starts_with(line, "started k1 38408 root 38408 parent 0")
  })
    as "opcode.0x4db: the press casts Spell4 38408, the House item's spell"
  assert players_placed(frames: started_cast) == []
    as "the press moves nobody: the teleport is the end of the cast"
  // One millisecond short of the cast's 10000 ms nothing has moved and no housing message of the
  // Skyplot's entry is sent.
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: early) == []
    as "Spell4 38408's castTime is 10000: nothing moves before it has run"
  assert count_of(frames: early, message_id: 0x04DF) == 0
    && count_of(frames: early, message_id: 0x04E1) == 0
    as "and the residence is not sent before the owner is in the Skyplot"
  // At the end of the cast the owner leaves the map and joins in the map of their residence, at
  // the entry place, with the entry's housing messages after it.
  driven_time.advance(time:, ms: 1)
  let #(moved, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the Skyplot's entry place",
      found: fn(frames) { count_of(frames:, message_id: 0x04E1) > 0 },
    )
  let assert [placed] = players_placed(frames: moved)
    as "the join writes the player's own 0x0262 once"
  assert is_near(placed, skyplot_entry)
    as "the owner is placed at WorldLocation2 17419, HousingPropertyInfo 35's place"
  assert count_of(frames: moved, message_id: 0x010E) == 1
    && count_of(frames: moved, message_id: 0x04DF) == 1
    && count_of(frames: moved, message_id: 0x04E1) == 1
    as "the entry burst sends the housing basics, the residence and its plots once each"
  let assert [message] =
    world_entry_support.housing_residences_of(frames: moved)
    as "one 0x04DF"
  let assert [record] = message.residences as "with one record"
  assert record.residence_id == residence_id
    && record.property_info_id == the_property
    as "the record is the owner's residence, on HousingPropertyInfo 35"
  game_client.close(game:)
  login_support.stop(started)
}
