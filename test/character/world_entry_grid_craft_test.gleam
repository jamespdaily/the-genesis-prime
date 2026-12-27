//// The play of a character that holds a grid craft. Expected values come from these places.
//// - `opcode.0x854.resume`: after a new login the client holds no craft, and no message but 0x854
////   gives it one; the tradeskill list 0x856 does not touch it.
//// - `opcode.0x85f.floats`: a discovered entry of 0x856 is the centre of a hidden variant's circle.
////   TradeskillSchematic2 201 is a hidden variant; (9.0, -8.0) is outside the zone a centre is drawn
////   in, so only the stored one gives it.

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/message/discovered_schematic.{DiscoveredSchematic}
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/world/grid_point
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{CurrentCraft}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import tools/owned_test

const opcode_tradeskill_list = 0x0856

fn crafts(frames frames: List(Frame)) -> List(#(Int, Int, Int, Int, Int)) {
  list.map(
    bot_frames.decoded(
      frames,
      tradeskill_current_craft.message_id,
      tradeskill_current_craft.decode,
    ),
    fn(message) {
      #(
        message.schematic_id,
        message.craft_count,
        message.additive_count,
        message.marker_x,
        message.marker_y,
      )
    },
  )
}

/// Whether 0x854 follows 0x856 in the frames.
fn after_the_list(frames frames: List(Frame)) -> Bool {
  list.map(frames, fn(frame) { frame.message_id })
  |> list.drop_while(fn(id) { id != opcode_tradeskill_list })
  |> list.contains(tradeskill_current_craft.message_id)
}

pub fn a_play_with_a_stored_craft_tells_0x854_after_0x856_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 10)
  let tables = character_tables.shared()
  let craft =
    CurrentCraft(
      craft_id: 77,
      tradeskill_schematic2_id: 272,
      craft_count: 1,
      additive_count: 2,
      marker: grid_point.new(x: 2.5, y: -1.0),
      socket_groups: 0,
    )
  let #(effects, played, unit) =
    world_entry_support.entry_holding_a_craft(
      tables:,
      character:,
      current_craft: Some(craft),
      schematics: [],
      hidden_centres: [],
    )
  let frames = world_entry_support.frames_of(effects:)
  let held = [
    #(272, 1, 2, float32.to_bits(2.5), float32.to_bits(-1.0)),
  ]
  assert crafts(frames:) == held as "one 0x854 of the craft stored"
  assert after_the_list(frames:) as "after the tradeskill list"
  assert played.grid_craft
    == grid_craft.State(current: Some(craft), finishing: None)
    as "the character holds it, with no finish cast"
  let #(rejoined, _, again) =
    world_entry_support.rejoined(character: played, entered: unit)
  assert rejoined.grid_craft == played.grid_craft
    as "a rejoin of the stay keeps the craft"
  assert crafts(frames: world_entry_support.frames_of(effects: again)) == []
    as "and is sent no 0x854, as it is sent no profession list: a stated gap"
  let #(none, _, _) =
    world_entry_support.entry_holding_a_craft(
      tables:,
      character:,
      current_craft: None,
      schematics: [],
      hidden_centres: [],
    )
  assert crafts(frames: world_entry_support.frames_of(effects: none)) == []
    as "a character with no craft is told none"
}

pub fn a_play_tells_the_stored_centre_of_a_hidden_recipe_and_a_rejoin_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let centre = grid_point.new(x: 9.0, y: -8.0)
  let #(effects, played, unit) =
    world_entry_support.entry_holding_a_craft(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 1,
        faction: 166,
        level: 10,
      ),
      current_craft: None,
      schematics: [201],
      hidden_centres: [
        store.HiddenCentre(tradeskill_schematic2_id: 201, centre:),
      ],
    )
  let assert [listing] =
    world_entry_support.professions_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "one 0x856"
  assert listing.discovered
    == [
      DiscoveredSchematic(
        tradeskill_schematic2_id: 201,
        centre_x: float32.to_bits(9.0),
        centre_y: float32.to_bits(-8.0),
      ),
    ]
    as "the client is told the circle where the store holds it"
  assert played.hidden_centres == dict.from_list([#(201, centre)])
    as "the character holds the stored centre"
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: played, entered: unit)
  assert rejoined.hidden_centres == played.hidden_centres
    as "a map change keeps it"
}
