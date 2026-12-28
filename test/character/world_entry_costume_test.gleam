//// What a play and a map change send and keep of the player's costumes, through the world entry
//// rule (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `opcode.0x25e.entry_order` and `opcode.0x25e`: 0x25E carries the worn costume's index, -1
////   for none, and raises the event add-ons wait for, so 0xD9 and 0x25A go before it and after
////   the unit's 0x19B.
//// - `0x1403b8dc0.map_change`: a map change keeps the client's costumes, looks, worn index and
////   the wait between two changes, so none of the three is sent again.
//// - 81359 is a Warrior's chest and 69754 a chest of level 50, whose display is 4595.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/costume/costume
import genesis_prime/character/world_entry
import genesis_prime/data/message/costume_list
import genesis_prime/data/message/costume_look_list
import genesis_prime/data/message/player_character_state
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldCostume, HeldWardrobe}
import gleam/list
import gleam/option.{Some}
import support/character_tables
import tools/owned_test

const chest_costume = 69_754

/// A wardrobe of one look and one costume that shows it as its chest piece, at index 0 and worn.
fn wearing_a_chest() -> store.HeldWardrobe {
  HeldWardrobe(
    looks: [chest_costume],
    costumes: [
      HeldCostume(
        index: 0,
        shown_slots: 0x7F,
        pieces: [
          chest_costume,
          0,
          0,
          0,
          0,
          0,
          0,
        ],
        dyes: [0, 0, 0, 0, 0, 0, 0],
      ),
    ],
    worn: Some(0),
  )
}

/// The play of a Warrior of level 1 who holds the novice items and wears the chest costume.
fn played() -> #(List(world_entry.Effect), character.State) {
  let character =
    world_entry_support.character(class: 1, faction: 167, level: 1)
  let assert store.CharacterLoaded(..) as bare =
    world_entry_support.character_loaded(character:)
  world_entry_support.entry_after_the_stored_load(
    tables: character_tables.shared(),
    answer: store.CharacterLoaded(
      ..bare,
      items: world_entry_support.novice_items(character:),
      wardrobe: wearing_a_chest(),
    ),
  )
}

fn ids(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

fn displays(state: character.State) -> List(Int) {
  list.map(state.gear.visuals, fn(visual) { visual.display_id })
}

pub fn a_play_sends_costumes_and_looks_before_the_worn_index_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, _) = played()
  let frames = world_entry_support.frames_of(effects:)
  let expected = [
    0x019B, costume_list.message_id, costume_look_list.message_id, 0x025E,
  ]
  assert list.filter(ids(frames), list.contains(expected, _)) == expected
    as "0x19B, then 0xD9, 0x25A and 0x25E, each once"
  let assert Ok(state_frame) =
    list.find(frames, fn(frame) {
      frame.message_id == player_character_state.message_id
    })
    as "0x25E is sent"
  let assert Ok(sent) = player_character_state.decode(state_frame.body)
    as "0x25E decodes"
  assert sent.costume_index == 0 as "0x25E names the worn costume"
}

pub fn a_worn_costume_stays_on_through_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, character) = played()
  assert list.contains(displays(character), 4595)
    as "the play's gear shows the costume's chest"
  // A change of the costume worn, 3 seconds before the move: the wait goes on after it.
  let changed =
    costume.Wardrobe(..character.wardrobe, changed_at_ms: Some(3000))
  let character = character.State(..character, wardrobe: changed)
  let #(_, _, entered) =
    world_entry_support.entry_played(
      tables: character_tables.shared(),
      character: character.loaded,
    )
  let #(moved, unit, effects) =
    world_entry_support.rejoined_at(
      character:,
      entered:,
      landing: world_entry_support.landing_place(),
    )
  assert list.contains(displays(moved), 4595)
    as "the character's gear shows the costume after the move"
  assert list.any(unit.copies.gear.visuals, fn(visual) {
    visual.display_id == 4595
  })
    as "and so does the unit the move starts"
  assert moved.wardrobe == changed
    as "the looks, the costumes, the worn index and the time of the change are handed on"
  let sent = ids(world_entry_support.frames_of(effects:))
  assert !list.any(
    [costume_list.message_id, costume_look_list.message_id, 0x025E],
    list.contains(sent, _),
  )
    as "a map change sends none of 0xD9, 0x25A and 0x25E"
}
