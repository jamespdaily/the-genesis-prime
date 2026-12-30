//// What a play of a character that collected mounts sends of them, at a login and at a map
//// change. Expected values come from these places.
//// - `opcode.0x111.ability_bag`: an ability is an item of location 4, whose bag index a press
////   names; `opcode.0x1a0`: the tier of an ability in each of the four action sets.
//// - `opcode.0x129` tells a mount the player gains, so a play sends none.
//// - Spell4 18990 and 66663 are mounts of Spell4Base 8740 and 44433.

import character/world_entry_support
import genesis_prime/character/world_entry
import genesis_prime/data/message/ability_tier.{type AbilityTier}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{CollectedSpell}
import gleam/list
import gleam/option.{None}
import gleam/string
import shared/spell/ability_book_support
import support/character_tables
import tools/owned_test

const first_index = 256

/// The bag index and Spell4Base of each mount the frames add.
fn mounts(frames frames: List(Frame)) -> List(#(Int, Int)) {
  ability_book_support.added_in(frames:)
  |> list.filter(fn(added) { added.bag_index >= first_index })
  |> list.map(fn(added) { #(added.bag_index, added.base) })
}

/// The 0x1a0 entries of the two mounts' bases, over every 0x1a0 of the frames.
fn mount_tiers(frames frames: List(Frame)) -> List(AbilityTier) {
  ability_book_support.tiers_in(frames:)
  |> list.filter(fn(tier) {
    tier.spell4_base_id == 8740 || tier.spell4_base_id == 44_433
  })
}

fn gives_back(frames frames: List(Frame), at at: String) -> Nil {
  assert mounts(frames:) == [#(256, 8740), #(258, 44_433)] as at
  assert mount_tiers(frames:)
    == ability_book_support.tiers_of(bases: [8740, 44_433])
    as at
  assert !list.any(frames, fn(frame) { frame.message_id == 0x0129 }) as at
}

pub fn an_entry_gives_back_each_mount_at_its_own_index_test() -> Nil {
  use <- owned_test.run(60_000)
  let played =
    world_entry_support.entry_collecting(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      collected: [
        CollectedSpell(spell4_id: 18_990, position: 0, ends_at_unix_ms: None),
        CollectedSpell(spell4_id: 66_663, position: 2, ends_at_unix_ms: None),
      ],
    )
  gives_back(
    frames: world_entry_support.frames_of(effects: played.effects),
    at: "at the login",
  )
  gives_back(
    frames: world_entry_support.rejoining_from(
      character: played.character,
      entered: played.unit,
    ),
    at: "at a map change",
  )
}

pub fn a_stored_mount_with_no_spell_row_ends_the_play_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // Only a gift whose spell has a row is stored, so such a row is the server's own fault.
  let assert world_entry.Fault(text:) =
    world_entry_support.loaded_collecting(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      collected: [
        CollectedSpell(spell4_id: 9_999_999, position: 0, ends_at_unix_ms: None),
      ],
    )
  assert string.contains(text, "9999999")
}
