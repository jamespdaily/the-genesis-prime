//// The ability book a character holds on entering the world at a level
//// (`genesis_prime/character/world_entry`, `genesis_prime/shared/spell/ability_book`). Expected values
//// come from these places.
//// - `opcode.0x111.ability_level_up`: an ability is added by a 0x0111 of location 4 whose
////   bag index is the slot a press names; reason 49 raises no event, as the entry's does.
//// - `opcode.0x1a0`: an entry holds four action sets, tier 1 in each; the book holds the
////   bag, then the alternate each bag ability names.
//// - `opcode.0x19d`: the action set holds the three level-1 abilities in bar slots 0 to 2,
////   whatever the level: a later ability is placed by the player (the book window's own
////   request).
//// - `0x1403ba550`: the add of an ability item makes its book entry with the tier 1 Spell4 of
////   the base; Spell4 8568 is the tier 1 row of Spell4Base 7575, the Recall Ability item the
////   Recall frame's button finds from bag index 0 (`0x1405c9900`).
//// - `SpellLevel.spell4Id.no_prerequisite`: the rows after level 1 and their bases are the
////   ones `ability_book_test` lists; Class `spell4IdInnateAbilityActive00` gives the innate.

import character/world_entry_support
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_shortcut.{ActionShortcut}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/item/loadout
import gleam/list
import shared/spell/ability_book_support as support
import support/fixture_tables
import tools/owned_test

/// A class's level-1 abilities and innate, and the bases after the Recall Ability item at a level.
type Case {
  Case(
    class_id: Int,
    level: Int,
    level_one: List(Int),
    innate: Int,
    later: List(Int),
  )
}

fn cases() -> List(Case) {
  [
    Case(1, 3, [18_309, 37_968, 38_017], 30_828, []),
    Case(4, 4, [38_201, 16_322, 26_543], 46_615, [26_038]),
    Case(7, 6, [27_638, 20_684, 20_325], 31_213, [
      20_718,
      30_666,
      23_441,
      23_479,
      23_012,
    ]),
  ]
}

pub fn entry_at_a_level_sends_a_0x0111_per_bag_slot_in_bag_order_and_one_0x01a0_of_the_book_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(cases(), fn(case_) {
    let #(frames, _) =
      world_entry_support.entering(class_id: case_.class_id, level: case_.level)
    let bag =
      list.flatten([
        case_.level_one,
        [case_.innate, recall_item, house_item, escape_item],
        case_.later,
      ])
    assert support.added_in(frames:)
      == list.index_map(bag, fn(base, bag_index) {
        support.Added(
          bag_index:,
          base:,
          reason: 49,
          item_guid: loadout.item_guid(
            character_number: 42,
            location: 4,
            bag_index:,
          ),
        )
      })
      as "opcode.0x111.ability_level_up: one 0x0111 of location 4 per bag slot, in bag order, reason 49, the guid of the slot"
    assert support.tiers_in(frames:)
      == support.tiers_of(bases: list.append(
        bag,
        world_entry_support.alternate_bases(
          class_id: case_.class_id,
          level: case_.level,
        ),
      ))
      as "opcode.0x1a0: tier 1 in each of the four sets for the bag and then the alternates its abilities name"
    let assert Ok(set) =
      action_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019D) }.body,
      )
      as "0x19d decodes"
    assert set.shortcuts
      == list.index_map(case_.level_one, fn(base, slot) {
        ActionShortcut(
          shortcut_type: 4,
          location: 4,
          bag_index: slot,
          object_id: base,
        )
      })
      as "opcode.0x19d: the bar still holds the three level-1 abilities in slots 0 to 2"
  })
}

pub fn the_bag_a_rejoin_sends_is_the_one_the_session_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Medic entered at level 3 and rose to 4 in the session: `experience.gained` keeps the
  // character at the new level, which the rejoin takes (Holocrypt's join re-sends the loadout).
  let rejoin_frames =
    world_entry_support.rejoining(class_id: 4, entered_at: 3, risen_to: 4)
  let #(entry_frames, _) = world_entry_support.entering(class_id: 4, level: 4)
  assert support.added_in(frames: rejoin_frames)
    == support.added_in(frames: entry_frames)
    as "the rejoin's location-4 items are the entry of a Medic at level 4, Fissure's base 26038 at slot 7"
}

/// Spell4Base 7575, the Recall Ability item.
const recall_item = 7575

/// The House item (Spell4Base 22919), every bag's next item after it.
const house_item = 22_919

/// The Escape House item (Spell4Base 25520), every bag's next item after the House item.
const escape_item = 25_520

pub fn the_recall_item_enters_the_ability_bag_with_its_book_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // The book entry the add makes casts the tier 1 Spell4 of the base: Spell4 8568.
  let assert Ok(recall_spell) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(8568))
    as "the fixture holds Spell4 8568"
  assert spell4.spell4_base_id_base_spell(recall_spell)
    == Spell4BaseId(recall_item)
    && recall_spell.tier_index == 1
    as "Spell4 8568 is the tier 1 row of Spell4Base 7575"
  list.each(cases(), fn(case_) {
    let #(frames, _) =
      world_entry_support.entering(class_id: case_.class_id, level: case_.level)
    // The slot is the server's pick (guess): the one after the innate, so each rise's
    // abilities follow at the indexes `ability_book.granted` gives them.
    let recall_slot = list.length(case_.level_one) + 1
    assert list.filter(support.added_in(frames:), fn(added) {
        added.base == recall_item
      })
      == [
        support.Added(
          bag_index: recall_slot,
          base: recall_item,
          reason: 49,
          item_guid: loadout.item_guid(
            character_number: 42,
            location: 4,
            bag_index: recall_slot,
          ),
        ),
      ]
      as "one 0x0111 of location 4 adds the Recall Ability item, at the slot after the innate"
    assert list.filter(support.tiers_in(frames:), fn(tier) {
        tier.spell4_base_id == recall_item
      })
      == support.tiers_of(bases: [recall_item])
      as "opcode.0x1a0: the book holds the item at tier 1 in each of the four sets"
  })
}
