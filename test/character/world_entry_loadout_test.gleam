//// What world entry sends a character of each class besides the unit: the
//// weapon, the abilities, their tiers and the action set, and what the unit's
//// 0x262 carries of the gear (`genesis_prime/character/world_entry`). Expected values
//// come from these places.
//// - The messages and their order: 0x111 with location 0 for each armor piece
////   and the shield at the bag index of its slot (`ItemSlot.equippedSlotFlags`:
////   chest 0, legs 1, shoulder 3, feet 4, hands 5, shield 15), then 0x111 with
////   location 0 and index 16 for the weapon (`0x1403afb10`: the cast check
////   looks up key location 0, index 16; `lua.ActionBarFrame.InitializeBars`:
////   the bar shows once an item is equipped in slot 16), then 0x111 with
////   location 4 for each ability, the
////   item id the ability's Spell4Base id and the bag index the ability's place
////   in its class's list (`opcode.0x111.ability_bag`); 0x1a0 with tier 1 in
////   action sets 0 to 3 (`opcode.0x1a0`: an entry has four sets); 0x19d for set
////   0 with a type 4 shortcut for bar slot 0, 1 and 2 (`opcode.0x19d`); all
////   after 0x19b, which sets the player, and before 0x61, which ends the entry
////   (`opcode.0x19b`, `opcode.0x61`).
//// - The unit's gear: properties 7 (Base Health), 35 and 36 (Assault Rating and
////   Support Rating), 41 (ShieldCapacityMax), 42 (Armor), 175, 176 and 178
////   (ShieldMitigationMax, ShieldRegenPct and ShieldRebootTime), each with its
////   base and its value, and stats 0 (health) and 20 (shield), which the
////   0x262 sets at create (`0x1404584b0`, `0x140458140`). The values are the
////   Novice set's (`Item2.novice_set`, `player.level1_gear_properties`):
////   Base Health 736, Assault Rating 203.0625, Support Rating 55.6875, Armor
////   250, 200 or 150 by class, shield 450, mitigation 0.625, regeneration 0.15
////   and reboot 5125.
//// - A property's float is compared exactly: the 32-bit float nearest the
////   source's decimal (`float32.rounded`), which is what the client holds
////   (the sums of 7.2 and 5.4 in 64 bits round to the same 32 bits).
//// - The shield on entry is full (stat 20 equal to property 41): a server
////   choice, the client holding no shield rule (`regen.client`).

import character/ability/limited_action_set_support
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character
import genesis_prime/character/item/random_stat
import genesis_prime/character/world_entry
import genesis_prime/data/message/ability_tier.{AbilityTier}
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_shortcut.{ActionShortcut}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_basics.{HousingBasics}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/id.{ClassId, Item2Id, Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type Character, HeldItem, HeldResidence,
}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_stat_kind
import genesis_prime/shared/item/loadout
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/unit/unit_fields
import genesis_prime/unit/state as unit_state
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import shared/item/item_charge_support
import support/character_tables
import support/client_tables
import tools/owned_test
import unit/cast/cast_support
import unitest

/// A class's id, its armor, its three Spell4Base ids (the SpellLevel rows of
/// level 1, in id order), its innate's Spell4Base id (Class
/// `spell4IdInnateAbilityActive00`) and the weapon of each faction.
type Class {
  Class(
    id: Int,
    armor: Float,
    abilities: List(Int),
    innate: Int,
    weapon_167: Int,
    weapon_166: Int,
  )
}

fn classes() -> List(Class) {
  [
    Class(1, 250.0, [18_309, 37_968, 38_017], 30_828, 81_346, 81_352),
    Class(2, 250.0, [26_468, 25_473, 25_635], 31_779, 81_347, 81_353),
    Class(3, 150.0, [19_102, 19_019, 19_022], 38_012, 81_351, 81_357),
    Class(4, 200.0, [38_201, 16_322, 26_543], 46_615, 81_348, 81_354),
    Class(5, 200.0, [23_148, 23_161, 23_173], 30_075, 81_349, 81_355),
    Class(7, 150.0, [27_638, 20_684, 20_325], 31_213, 81_350, 81_356),
  ]
}

/// What a character's entry sends and keeps: the entry's frames, in order, and
/// the player the connection keeps.
fn entering(
  character character: Character,
) -> #(List(Frame), unit_state.State) {
  let #(effects, entered) =
    world_entry_support.entry(tables: character_tables.shared(), character:)
  #(world_entry_support.frames_of(effects:), entered)
}

fn player_of(frames frames: List(Frame)) -> UnitCreatePlayer {
  let assert Ok(player) =
    unit_create_player.decode(
      { world_entry_support.only_frame(frames:, message_id: 0x0262) }.body,
    )
    as "0x262 decodes"
  player
}

pub fn the_novice_weapon_is_sent_as_an_item_at_location_0_index_16_before_the_abilities_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(frames, _) =
    entering(character: world_entry_support.character(
      class: 2,
      faction: 166,
      level: 1,
    ))
  let items = world_entry_support.items_added(frames:)
  assert list.map(items, fn(added) { added.held_item.item.location })
    == [0, 0, 0, 0, 0, 0, 0, 4, 4, 4, 4, 4]
    as "the equipped items come before the abilities: seven at location 0, then the three abilities, the innate and the Recall Ability item at location 4"
  let assert [weapon] =
    list.filter(items, fn(added) {
      added.held_item.item.location == 0 && added.held_item.item.bag_index == 16
    })
    as "one item is equipped in slot 16"
  let abilities =
    list.filter(items, fn(added) {
      added.held_item.item.location == 4 && added.held_item.item.bag_index < 3
    })
  assert weapon.held_item.item.location == 0
    && weapon.held_item.item.bag_index == 16
    as "0x1403afb10: the cast check looks up location 0, index 16; lua.ActionBarFrame.InitializeBars: slot 16 holds the weapon"
  assert weapon.held_item.item.item_id == 81_353
    as "CharacterCreation row 479, the Engineer of faction 166: itemId04 is the weapon 81353"
  assert list.all(abilities, fn(added) { added.held_item.item.location == 4 })
    as "opcode.0x111.ability_bag: an ability's item is at location 4"
  assert list.length(abilities) == 3 as "SpellLevel: three abilities at level 1"
}

pub fn an_item_for_each_ability_at_location_4_holds_the_spell4_base_id_of_each_level_1_spell_of_the_class_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    let abilities =
      world_entry_support.items_added(frames:)
      |> list.filter(fn(added) {
        added.held_item.item.location == 4 && added.held_item.item.bag_index < 3
      })
    assert list.map(abilities, fn(added) { added.held_item.item.item_id })
      == class.abilities
      as {
        "SpellLevel.spell4Id: class "
        <> int.to_string(class.id)
        <> " has three level-1 spells, whose Spell4Base ids are these"
      }
    assert list.map(abilities, fn(added) { added.held_item.item.bag_index })
      == [0, 1, 2]
      as "opcode.0x111.ability_bag: the bag index is the slot a press names, from 0"
    assert list.all(abilities, fn(added) { added.held_item.reason == 49 })
      as "opcode.0x111.ability_bag: reason 49 adds the item without raising the ability book's change"
  })
}

pub fn the_weapon_is_the_classes_and_factions_item_04_for_every_class_and_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    list.each([167, 166], fn(faction) {
      let #(frames, _) =
        entering(character: world_entry_support.character(
          class: class.id,
          faction:,
          level: 1,
        ))
      let assert [weapon] =
        world_entry_support.items_added(frames:)
        |> list.filter(fn(added) {
          added.held_item.item.location == 0
          && added.held_item.item.bag_index == 16
        })
        as "the entry sends the weapon in slot 16"
      assert weapon.held_item.item.item_id
        == case faction {
          167 -> class.weapon_167
          _ -> class.weapon_166
        }
        as "Item2.novice_set: the weapon of the class's PreTutorial row of that faction"
    })
  })
}

pub fn one_0x1a0_sets_the_held_tier_of_each_ability_in_each_action_set_and_tier_1_for_the_rest_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    let assert Ok(tiers) =
      ability_tiers.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x01A0) }.body,
      )
      as "0x1a0 decodes"
    let expected =
      list.flat_map(
        list.append(
          list.append(class.abilities, [
            class.innate,
            recall_spells.recall_item_base,
          ]),
          world_entry_support.alternate_bases(class_id: class.id, level: 1),
        ),
        fn(base) {
          list.map([0, 1, 2, 3], fn(action_set_index) {
            AbilityTier(spell4_base_id: base, tier: 1, action_set_index:)
          })
        },
      )
    assert tiers.tiers == expected
      as "opcode.0x1a0: an entry holds four action sets, and tier 1 is each ability's, the innate's and the Recall Ability item's first, then the first of each alternate spell's base the ability book holds"
  })
  // A Spellslinger of level 15 (6 points) that saved Quick Draw at tier 2 in set 0 and Charged
  // Shot at tier 3 in set 2 holds them at those tiers, and every other entry at tier 1: the same
  // entries in the same order as an entry with no saved tier.
  let tiers_of_entry = fn(saved) {
    let world_entry_support.Played(effects:, ..) =
      world_entry_support.played_in(
        world_entry_support.joined_with_action_sets(
          class_id: 7,
          level: 15,
          action_sets: limited_action_set_support.with_rows(
            slots: [],
            tiers: saved,
            amps: [],
          ),
          unset: [],
        ),
      )
    let assert Ok(tiers) =
      ability_tiers.decode(
        {
          world_entry_support.only_frame(
            frames: world_entry_support.frames_of(effects:),
            message_id: 0x01A0,
          )
        }.body,
      )
      as "0x1a0 decodes"
    tiers.tiers
  }
  let with_none = tiers_of_entry([])
  let with_two = tiers_of_entry([#(0, 27_638, 2), #(2, 20_684, 3)])
  assert list.all(with_none, fn(entry) { entry.tier == 1 })
    as "an entry with no saved tier holds every ability at tier 1, as before"
  assert with_two
    == list.map(with_none, fn(entry) {
      case entry.spell4_base_id, entry.action_set_index {
        27_638, 0 | 52_215, 0 -> AbilityTier(..entry, tier: 2)
        20_684, 2 | 20_685, 2 -> AbilityTier(..entry, tier: 3)
        _, _ -> entry
      }
    })
    as "opcode.0x1a0: Quick Draw and its alternate 52215 at tier 2 in set 0, Charged Shot and its alternate 20685 at tier 3 in set 2 and tier 1 elsewhere, the entries in the order of the entry with none: an alternate shows the tier of the ability that names it"
}

pub fn one_0x19d_sets_action_set_0_with_the_three_abilities_in_bar_slots_0_to_2_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    let assert Ok(set) =
      action_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019D) }.body,
      )
      as "0x19d decodes"
    assert set.action_set_index == 0 && set.result == 1
      as "opcode.0x19d: set 0, which is active until a message changes it, and result 1, ok"
    assert set.unlocked == 1
      as "opcode.0x19d.set_value: bit 0 marks the set unlocked, and the active set is unlocked"
    assert set.shortcuts
      == list.index_map(class.abilities, fn(base, slot) {
        ActionShortcut(
          shortcut_type: 4,
          location: 4,
          bag_index: slot,
          object_id: base,
        )
      })
      as "opcode.0x19d: type 4 is an ability by its Spell4Base id, the bag index is the bar slot, 0 to 2 for the large buttons"
  })
}

pub fn a_rejoin_sends_the_bar_the_player_saved_in_the_compact_form_and_an_entry_with_none_sends_the_class_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 7, level: 4)
  let shortcuts_of = fn(saved: limited_action_set.Saved) {
    let frames =
      world_entry_support.rejoining_from(
        character: character.State(..played, action_sets: saved),
        entered:,
      )
    let assert Ok(set) =
      action_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019D) }.body,
      )
      as "0x19d decodes"
    assert set.action_set_index == 0 && set.result == 1
    list.map(set.shortcuts, fn(shortcut) {
      assert shortcut.shortcut_type == 4 && shortcut.location == 4
        as "opcode.0x19d: type 4, an ability by its Spell4Base id, in the ability location"
      #(shortcut.bag_index, shortcut.object_id)
    })
  }
  let saved = fn(ids: List(Int)) {
    limited_action_set_support.taken(
      saved: limited_action_set.none(),
      level: 4,
      body: limited_action_set_support.body(ids:, set: 0),
    ).0
  }
  let none = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  assert shortcuts_of(
      saved(list.append([20_684, 27_638, 20_718], list.drop(none, 3))),
    )
    == [#(0, 20_684), #(1, 27_638), #(2, 20_718)]
    as "the set of the sitting's second save: each shortcut at its own slot"
  assert shortcuts_of(
      saved(list.append([27_638, 0, 20_325], list.drop(none, 3))),
    )
    == [#(0, 27_638), #(2, 20_325)]
    as "a gap in the bar keeps the filled slot's index, 2 and not 1"
  assert shortcuts_of(saved(none)) == []
    as "a saved set of twelve empty slots sends no shortcut"
  assert shortcuts_of(limited_action_set.none())
    == [#(0, 27_638), #(1, 20_684), #(2, 20_325)]
    as "no saved set sends the class's bar, as the entry does"
}

pub fn an_entry_with_saved_rows_sends_the_saved_bar_and_one_with_no_rows_sends_the_class_loadout_test() -> Nil {
  use <- owned_test.run(60_000)
  let zeros = fn(count) { list.repeat(0, count) }
  let entry_with = fn(rows, unset) {
    world_entry_support.joined_with_action_sets(
      class_id: 7,
      level: 4,
      action_sets: limited_action_set_support.with_rows(
        slots: rows,
        tiers: [],
        amps: [],
      ),
      unset:,
    )
  }
  let sent_with = fn(rows, unset) {
    let world_entry_support.Played(effects:, ..) =
      world_entry_support.played_in(entry_with(rows, unset))
    let frames = world_entry_support.frames_of(effects:)
    let assert Ok(set) =
      action_set.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x019D) }.body,
      )
      as "0x19d decodes"
    assert set.action_set_index == 0 && set.result == 1 && set.unlocked == 1
      as "opcode.0x19d: set 0, result 1, unlocked"
    list.map(set.shortcuts, fn(shortcut) {
      assert shortcut.shortcut_type == 4 && shortcut.location == 4
        as "opcode.0x19d: type 4 by Spell4Base id in the ability location, as the sitting's entry sends it"
      #(shortcut.bag_index, shortcut.object_id)
    })
  }
  list.each(
    [
      #(
        "rows of A: the four abilities of the sitting's save, each at its own slot",
        limited_action_set_support.rows_of(
          set: 0,
          ids: limited_action_set_support.ids_a,
        ),
        [],
        [#(0, 27_638), #(1, 20_684), #(2, 20_325), #(3, 20_718)],
      ),
      #(
        "no rows: the class's loadout, the three level 1 abilities in slots 0 to 2",
        [],
        [],
        [#(0, 27_638), #(1, 20_684), #(2, 20_325)],
      ),
      #(
        "rows naming 23468 (a level 10 ability) in slot 3: the level 4 book does not hold it",
        limited_action_set_support.rows_of(set: 0, ids: [
          27_638,
          20_684,
          20_325,
          23_468,
          ..zeros(8)
        ]),
        [],
        [#(0, 27_638), #(1, 20_684), #(2, 20_325)],
      ),
      #(
        "a gap: the filled slot after an empty one keeps its index, 2 and not 1",
        limited_action_set_support.rows_of(set: 0, ids: [
          27_638,
          0,
          20_325,
          ..zeros(9)
        ]),
        [],
        [#(0, 27_638), #(2, 20_325)],
      ),
      #(
        "a saved empty set: twelve rows of no ability send no shortcut, not the class's bar",
        limited_action_set_support.rows_of(set: 0, ids: zeros(12)),
        [],
        [],
      ),
      #(
        "rows of A and an item with no charges recorded: the store fills the charges first, and the bar of A follows the fill",
        limited_action_set_support.rows_of(
          set: 0,
          ids: limited_action_set_support.ids_a,
        ),
        [
          item_charge_support.unset(
            guid: 21,
            item2: 2509,
            location: 1,
            bag_index: 0,
            count: 1,
          ),
        ],
        [#(0, 27_638), #(1, 20_684), #(2, 20_325), #(3, 20_718)],
      ),
    ],
    fn(row) {
      let #(why, rows, unset, expected) = row
      assert sent_with(rows, unset) == expected as why
    },
  )
  let assert world_entry.ActionSlotFault(text:) =
    entry_with(
      [
        store.ActionSlotRow(
          action_set: 4,
          slot: 0,
          spell4_base_id: Some(27_638),
        ),
      ],
      [],
    )
    as "a row of set 4, which the table refuses, ends the entry"
  assert string.contains(text, "set 4") && string.contains(text, "slot 0")
    as "the sentence names the row"
}

pub fn the_loadout_comes_after_0x19b_and_before_0x61_with_the_equipped_items_first_and_the_set_last_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(frames, _) =
    entering(character: world_entry_support.character(
      class: 4,
      faction: 166,
      level: 1,
    ))
  assert cast_support.ids(frames:)
    == [
      0x00AD,
      0x0262,
      0x019B,
      0x092C,
      0x0169,
      0x0188,
      0x025E,
      0x00AE,
      0x03BE,
      0x03A6,
      0x035F,
      0x07D3,
      0x0252,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x0111,
      0x01A0,
      0x019D,
      0x019F,
      0x06BC,
      0x06B4,
      0x0636,
      0x00F1,
      0x0061,
    ]
    as "opcode.0xad, opcode.0x262, opcode.0x19b first as before; then the five armor pieces, the shield and the weapon, the three abilities, the innate and the Recall Ability item, their tiers, the action set and the innate button (0x19f), which all follow 0x19b (it sets the player) and come before 0x61 (it ends the entry); the rest as before"
}

/// The play of an Engineer of level 1 into World 3460 for whom the store holds this residence
/// (`None` for none): the entry's frames and the character the entry builds.
fn residing(
  residence residence: Option(store.HeldResidence),
) -> #(List(Frame), character.State) {
  let #(effects, played, _) =
    world_entry_support.entry_residing(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
      place: world_entry_support.join_place(),
      residence:,
      realm_id: 1,
    )
  #(world_entry_support.frames_of(effects:), played)
}

/// The ability items an entry sends, at location 4: each one's Spell4Base id and bag index, in
/// order.
fn ability_items(frames frames: List(Frame)) -> List(#(Int, Int)) {
  world_entry_support.items_added(frames:)
  |> list.filter(fn(added) { added.held_item.item.location == 4 })
  |> list.map(fn(added) {
    #(added.held_item.item.item_id, added.held_item.item.bag_index)
  })
}

/// Marked guess: the House item of the recall bar (Spell4Base 22919) is the bag's next item
/// after the Recall Ability item, sent in the entry burst that sends 0x010E, for a character
/// that holds a residence. The client reads the bar's House button as an ability press by bag
/// index (0x4DB or 0x9A), looking the index up among the items it holds
/// (`opcode.0x111.ability_bag`), and enables the button on 0x010E's residence id.
pub fn an_owners_entry_sends_the_house_item_in_the_burst_that_sends_0x010e_and_a_non_owners_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(class) = list.find(classes(), fn(class) { class.id == 2 })
  let held_before =
    list.append(class.abilities, [class.innate, recall_spells.recall_item_base])
  let with_index = fn(bases) {
    list.index_map(bases, fn(base, at) { #(base, at) })
  }
  let #(owner, owner_state) =
    residing(
      residence: Some(HeldResidence(
        residence_id: 5,
        housing_property_info_id: 35,
      )),
    )
  let #(other, other_state) = residing(residence: None)
  assert ability_items(frames: owner)
    == with_index(list.append(held_before, [recall_spells.house_item_base]))
    as "an owner's bag holds the House item (22919) right after the Recall Ability item (7575), at the next bag index"
  assert ability_items(frames: other) == with_index(held_before)
    as "a character with no residence is sent the bag it was sent before"
  assert owner_state.house_item
    as "the character the entry builds keeps the flag"
  assert !other_state.house_item as "a non-owner's character does not"
  assert world_entry_support.housing_basics_of(frames: owner)
    == [HousingBasics(residence_id: 5, field_2: 0, privacy: 0)]
    as "the burst that sends the item sends 0x010E too, once"
  let owner_ids = cast_support.ids(frames: owner)
  let other_ids = cast_support.ids(frames: other)
  assert list.count(owner_ids, fn(id) { id == 0x0111 })
    == list.count(other_ids, fn(id) { id == 0x0111 }) + 1
    as "the owner is sent one more item (0x111) than a non-owner"
  let tiers_of = fn(frames) {
    let assert Ok(tiers) =
      ability_tiers.decode(
        { world_entry_support.only_frame(frames:, message_id: 0x01A0) }.body,
      )
      as "0x1a0 decodes"
    list.filter(tiers.tiers, fn(entry) {
      entry.spell4_base_id == recall_spells.house_item_base
    })
  }
  assert tiers_of(owner)
    == list.map([0, 1, 2, 3], fn(action_set_index) {
      AbilityTier(
        spell4_base_id: recall_spells.house_item_base,
        tier: 1,
        action_set_index:,
      )
    })
    as "opcode.0x1a0: the item is a book entry like the Recall Ability item, at tier 1 in each of the four action sets"
  assert tiers_of(other) == [] as "a non-owner's 0x1A0 names no House item"
  assert world_entry_support.without_the_last(
      ids: list.filter(owner_ids, fn(id) { id != 0x010E }),
      of: 0x0111,
    )
    == other_ids
    as "the frames of the burst are otherwise the non-owner's: the item comes last of the items"
}

/// The value a property holds, as the 32-bit float the client reads.
fn property_value(
  properties properties: List(UnitProperty),
  id id: Int,
) -> Float {
  let assert Ok(property) =
    list.find(properties, fn(property) { property.property_id == id })
    as { "0x262 holds property " <> int.to_string(id) }
  let assert Ok(bits) = float32.bits(property.value)
    as "a property value is 32 bits"
  let assert Ok(value) = float32.value(bits) as "a property value is finite"
  assert property.base == property.value
    as "0x1404584b0: a property sets its base and its value, which a worn item gives alike"
  value
}

fn stat(player player: UnitCreatePlayer, id id: Int) -> Int {
  let assert Ok(value) = unit_fields.stat(tail: player.tail, stat_id: id)
    as { "0x262 holds stat " <> int.to_string(id) <> " as an integer" }
  value
}

pub fn property_7_and_stat_0_are_736_for_every_class_and_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    list.each([167, 166], fn(faction) {
      let #(frames, _) =
        entering(character: world_entry_support.character(
          class: class.id,
          faction:,
          level: 1,
        ))
      let player = player_of(frames:)
      assert property_value(properties: player.tail.properties, id: 7) == 736.0
        as "player.level1_base_health: 135.97 (CreatureLevel row 1) and 600 (the Novice armor), 736; Unit:GetMaxHealth reads property 7 (0x14064a6d0)"
      assert stat(player:, id: 0) == 736
        as "0x140458140: stat 0 is health, 736 at full"
    })
  })
}

pub fn properties_35_and_36_are_203_0625_and_55_6875_for_every_class_and_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    list.each([167, 166], fn(faction) {
      let #(frames, _) =
        entering(character: world_entry_support.character(
          class: class.id,
          faction:,
          level: 1,
        ))
      let properties = player_of(frames:).tail.properties
      assert property_value(properties: properties, id: 35)
        == float32.rounded(203.0625)
        as "0x14040df10: the weapon's Assault Rating 167.0625 and the armor's 36.0"
      assert property_value(properties: properties, id: 36)
        == float32.rounded(55.6875)
        as "0x14040df10: the weapon's Support Rating 55.6875"
    })
  })
}

pub fn property_42_is_250_for_heavy_200_for_medium_and_150_for_light_armor_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    assert property_value(
        properties: player_of(frames:).tail.properties,
        id: 42,
      )
      == float32.rounded(class.armor)
      as "0x14040e340: armor 40 x the category's and each slot's modifier, summed over the set"
  })
}

pub fn property_41_is_450_and_properties_175_176_and_178_are_the_shield_items_values_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    let properties = player_of(frames:).tail.properties
    assert property_value(properties: properties, id: 41)
      == float32.rounded(450.0)
      as "0x14040dbf0: ShieldCapacityMax 450"
    assert property_value(properties: properties, id: 175)
      == float32.rounded(0.625)
      as "0x14040dbf0: ShieldMitigationMax 0.625"
    assert property_value(properties: properties, id: 176)
      == float32.rounded(0.15)
      as "0x14040dbf0: ShieldRegenPct 0.15, in place of the unit property default 0.25 (a server choice: the item's value replaces the default, the client summing nothing)"
    assert property_value(properties: properties, id: 178) == 5125.0
      as "0x14040dbf0: ShieldRebootTime 5125, in place of the default 2500 (the same server choice)"
  })
}

pub fn stat_20_the_current_shield_equals_property_41_at_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 166,
        level: 1,
      ))
    let player = player_of(frames:)
    assert stat(player:, id: 20) == 450
      && float.round(property_value(properties: player.tail.properties, id: 41))
      == 450
      as "a full shield on entry: stat 20, the current shield, equals property 41, the maximum (a server choice: the client holds no shield rule)"
  })
}

pub fn the_unit_the_player_keeps_for_those_who_see_it_is_the_unit_it_was_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(frames, entered) =
    entering(character: world_entry_support.character(
      class: 1,
      faction: 167,
      level: 1,
    ))
  assert entered.unit == player_of(frames:)
    as "a player that sees another is sent the same 0x262, gear included"
}

pub fn a_level_9_players_health_adds_the_armors_600_to_the_creature_level_rows_base_health_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(frames, _) =
    entering(character: world_entry_support.character(
      class: 4,
      faction: 166,
      level: 9,
    ))
  let player = player_of(frames:)
  assert stat(player:, id: 0) == 2895
    && property_value(properties: player.tail.properties, id: 7) == 2895.0
    as "player.level1_base_health: the CreatureLevel row of the level, here the planted row 9's 2295.49, and the armor's 600"
}

pub fn the_player_the_connection_keeps_holds_its_loadout_and_the_gear_of_its_held_items_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, played, entered) =
    world_entry_support.entry_played(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
    )
  assert entered.loadout.weapon == Item2Id(81_353)
    && entered.loadout.weapon_slot == 16
    && entered.loadout.abilities
    == [Spell4BaseId(26_468), Spell4BaseId(25_473), Spell4BaseId(25_635)]
    as "the typed loadout: CharacterCreation row 479's weapon in slot 16 and the Engineer's three Spell4Base ids"
  assert gear.max_health(
      tables: character_tables.shared(),
      gear: played.gear,
      level: 1,
    )
    == Ok(736)
    as "player.level1_base_health: the maximum health the gear of the held items gives at level 1, as the 0x262 carries it"
  assert played.gear.properties.armor == 250.0
    as "the typed gear of the held items: the Engineer's heavy armor, 250"
  assert played.gear.weapon == Some(Item2Id(81_353))
    as "the gear's weapon is the item held at location 0, index 16"
}

pub fn the_abilities_items_have_guids_of_their_own_that_are_not_0_and_not_a_held_items_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(classes(), fn(class) {
    let #(frames, _) =
      entering(character: world_entry_support.character(
        class: class.id,
        faction: 167,
        level: 1,
      ))
    let added = world_entry_support.items_added(frames:)
    let #(abilities, held) =
      list.partition(added, fn(added) { added.held_item.item.location == 4 })
    let ability_guids =
      list.map(abilities, fn(added) { added.held_item.item.item_guid })
    let held_guids =
      list.map(held, fn(added) { added.held_item.item.item_guid })
    assert list.length(ability_guids) == 5
      as "opcode.0x111.ability_bag: the three abilities, the innate and the Recall Ability item"
    assert list.length(list.unique(ability_guids)) == 5
      as "opcode.0x111.guid: each ability item has a guid of its own"
    assert !list.contains(ability_guids, 0)
      as "opcode.0x111.guid: a guid is never 0"
    assert !list.any(ability_guids, fn(guid) { list.contains(held_guids, guid) })
      as "opcode.0x111.guid: the client finds an item by its guid, so an ability item never takes the guid of a held item"
  })
}

pub fn the_entry_sends_an_item_added_for_each_saved_item_with_its_saved_guid_and_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let saved = [
    HeldItem(
      item_guid: 12,
      item2_id: Item2Id(81_366),
      location: 1,
      bag_index: 3,
      stack_count: 5,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
    HeldItem(
      item_guid: 5_000_000_001,
      item2_id: Item2Id(81_353),
      location: 0,
      bag_index: 16,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
    HeldItem(
      item_guid: 7,
      item2_id: Item2Id(8535),
      location: 0,
      bag_index: 15,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ]
  let #(effects, played, _) =
    world_entry_support.entry_holding_played(
      tables: character_tables.shared(),
      character:,
      items: saved,
    )
  let frames = world_entry_support.frames_of(effects:)
  let added = world_entry_support.items_added(frames:)
  let held = fn(added: item_added.ItemAdded) {
    let item = added.held_item.item
    #(
      item.location,
      item.bag_index,
      item.item_guid,
      item.item_id,
      item.stack_count,
    )
  }
  assert list.take(list.map(added, held), 3)
    == [
      #(0, 15, 7, 8535, 1),
      #(0, 16, 5_000_000_001, 81_353, 1),
      #(1, 3, 12, 81_366, 5),
    ]
    as "opcode.0x111.guid: the message carries the item's whole 64-bit guid, so a guid above 2^32 and one at inventory 1/3 go out as saved; the items go in the order of their places, by location then bag index (the order the store reads them in, whatever the order of the list)"
  assert list.map(added, fn(added) { added.held_item.item.location })
    == [0, 0, 1, 4, 4, 4, 4, 4]
    as "one item added for each saved item and none more for the loadout's gear; the three abilities, the innate and the Recall Ability item (location 4, opcode.0x111.ability_bag) follow"
  assert list.all(added, fn(added) { added.held_item.item.item_guid != 0 })
    as "opcode.0x111.equipped_set: a guid is never 0"
  assert played.items == saved
    as "the player the connection keeps holds the items as they were saved"
  let ids = cast_support.ids(frames:)
  let #(before_tiers, from_tiers) =
    list.split_while(ids, fn(id) { id != 0x01A0 })
  assert list.count(before_tiers, fn(id) { id == 0x0111 }) == 8
    && !list.contains(from_tiers, 0x0111)
    as "every item added, the three saved and the five bag items, comes before the tiers (0x1a0) and the action set"
  assert played.gear.weapon == Some(Item2Id(81_353))
    as "casting reads the weapon from the item held at location 0, index 16 (0x1403afb10)"

  let #(effects, played, _) =
    world_entry_support.entry_holding_played(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 2, faction: 166, level: 1),
      items: [],
    )
  let frames = world_entry_support.frames_of(effects:)
  let added = world_entry_support.items_added(frames:)
  assert list.map(added, fn(added) { added.held_item.item.location })
    == [4, 4, 4, 4, 4]
    as "a character saved before items were stored holds no gear; its three abilities, the innate and the Recall Ability item go out at location 4 (opcode.0x111.ability_bag)"
  assert list.map(added, fn(added) { added.held_item.item.item_id })
    == [26_468, 25_473, 25_635, 31_779, recall_spells.recall_item_base]
    as "SpellLevel level 1 of the Engineer, its innate's Spell4Base id and the Recall Ability item's, as with gear"
  assert list.length(
      list.filter(cast_support.ids(frames:), fn(id) {
        id == 0x01A0 || id == 0x019D
      }),
    )
    == 2
    as "the tiers (0x1a0) and the action set (0x19d) go out as before"
  assert played.gear.weapon == None
    as "a character that holds no weapon wields none (0x1403afb10: no item at location 0, index 16)"
}

pub fn a_character_saved_without_its_weapon_enters_without_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let unarmed =
    list.filter(world_entry_support.novice_items(character:), fn(item) {
      item.bag_index != 16
    })
  let #(effects, played, _) =
    world_entry_support.entry_holding_played(
      tables: character_tables.shared(),
      character:,
      items: unarmed,
    )
  let frames = world_entry_support.frames_of(effects:)
  let player = player_of(frames:)
  assert list.map(player.tail.item_visuals, fn(visual) { visual.slot })
    == [1, 2, 4, 5, 6]
    as "opcode.0x262.worn_visuals: only the five armor pieces held at location 0 are drawn; the weapon's visual, slot 20, is not, since no weapon is held"
  assert list.count(world_entry_support.items_added(frames:), fn(added) {
      added.held_item.item.location == 0
    })
    == 6
    as "one item added for each saved item: the five armor pieces and the shield"
  assert property_value(properties: player.tail.properties, id: 35)
    == float32.rounded(36.0)
    as "0x14040df10: the armor's Assault Rating 36.0, without the weapon's 167.0625"
  assert list.all(player.tail.properties, fn(property) {
    property.property_id != 36
  })
    as "0x14040df10: the Support Rating 55.6875 came wholly from the weapon; the armor gives none, so it stays at its UnitProperty2 default 0, which the unit starts at (0x1404584b0) and the 0x262 leaves out"
  assert property_value(properties: player.tail.properties, id: 7) == 736.0
    && property_value(properties: player.tail.properties, id: 42) == 250.0
    && property_value(properties: player.tail.properties, id: 41) == 450.0
    as "the weapon gives no Base Health, Armor or shield: 135.97 and 600 round to 736, the armor is 250 and the shield 450"
  assert played.gear.weapon == None
    as "the player wields none: a spell that needs the weapon is refused"
}

pub fn a_character_saved_without_its_shield_enters_with_no_stat_20_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let unshielded =
    list.filter(world_entry_support.novice_items(character:), fn(item) {
      item.bag_index != 15
    })
  let #(effects, played, _) =
    world_entry_support.entry_holding_played(
      tables: character_tables.shared(),
      character:,
      items: unshielded,
    )
  let player = player_of(frames: world_entry_support.frames_of(effects:))
  assert unit_fields.stat(tail: player.tail, stat_id: unit_fields.shield_stat)
    == Error(Nil)
    as "stat 20 is the shield (`opcode.0x938`) and is written only for a worn shield, so a unit with none holds no stat 20 and enters the same whatever it wore before"
  assert gear.shield_capacity(gear: played.gear) == None as "no shield is worn"
}

pub fn a_join_whose_gear_has_no_base_health_row_at_the_level_ends_the_connection_naming_the_level_test() -> Nil {
  use <- owned_test.run(10_000)
  // XpPerLevel holds level 102 but CreatureLevel stops at row 101 (`table_rows`).
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 102)
  let assert world_entry.GearFault(text:) =
    world_entry_support.answered_at(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      now: world_entry_support.now(),
    )
    as "a join of a level with no Base Health row is not entered: the player is not in the world"
  assert string.contains(text, "level 102")
    as "the text the connection logs as an error names the level"
}

pub fn a_connection_that_ends_after_the_save_enters_again_with_the_gear_of_the_saved_items_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // The items the store holds once its save of the chest's move has been answered:
  // the chest (bag index 0) is in the first bag slot, the rest as the create stored.
  let saved =
    list.map(world_entry_support.novice_items(character:), fn(item) {
      case item.bag_index {
        0 -> HeldItem(..item, location: 1, bag_index: 0)
        _ -> item
      }
    })
  let #(effects, played, _) =
    world_entry_support.entry_holding_played(
      tables: character_tables.shared(),
      character:,
      items: saved,
    )
  let player = player_of(frames: world_entry_support.frames_of(effects:))
  assert list.map(player.tail.item_visuals, fn(visual) { visual.slot })
    == [2, 4, 5, 6, 20]
    as "opcode.0x262.worn_visuals: the entry draws the items held at location 0, so not the chest saved in a bag"
  assert property_value(properties: player.tail.properties, id: 7) == 586.0
    && property_value(properties: player.tail.properties, id: 42) == 187.5
    as "the chest's quarter of the 600 Base Health and of the 250 Armor is gone: 135.97 and 450 round to 586"
  assert stat(player:, id: 0) == 586 as "health at its new maximum"
  assert played.gear
    == gear.of_items(tables: character_tables.shared(), level: 1, items: saved)
    as "the player the connection keeps holds the gear of the saved items"
}

/// A held item with a random-stat word goes out in its 0x111 with the word as saved
/// (`opcode.0x111.shared_item_random_stats`, 8 bytes, least significant first), and the unit's
/// gear takes the item's rolled values: Item2 48170 is a shield whose four kind-2 entries on
/// group 14 pick, with the word 0x0100000004030201, the shield values `item_property_test`
/// derives from the client's code for the same word, worn in the place of the Novice shield.
pub fn a_held_rolled_item_is_sent_with_its_word_at_world_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let word = 0x0100000004030201
  let rolled =
    HeldItem(
      item_guid: 40,
      item2_id: Item2Id(48_170),
      location: 0,
      bag_index: 15,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: word,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    )
  let items = [
    rolled,
    ..list.filter(world_entry_support.novice_items(character:), fn(item) {
      item.bag_index != 15
    })
  ]
  let #(effects, _) =
    world_entry_support.entry_holding(
      tables: character_tables.shared(),
      character:,
      items:,
    )
  let frames = world_entry_support.frames_of(effects:)
  let assert Ok(sent) =
    list.find(world_entry_support.items_added(frames:), fn(added) {
      added.held_item.item.item_guid == 40
    })
    as "the rolled shield is sent"
  assert <<sent.held_item.item.random_stats:size(64)-little>>
    == <<0x01, 0x02, 0x03, 0x04, 0x00, 0x00, 0x00, 0x01>>
    as "opcode.0x111.shared_item_random_stats: the saved word, least significant byte first"
  let properties = player_of(frames:).tail.properties
  let bits = fn(id) {
    let assert Ok(value) = float32.of_column(number: id)
      as "the expected bits are a finite float"
    value
  }
  assert property_value(properties:, id: 41) == bits(0x4645c100)
    as "ShieldCapacityMax: entry 0 on property 41 takes 0.75 of its range"
  assert property_value(properties:, id: 175) == bits(0x3f500000)
    as "ShieldMitigationMax: entry 1 on property 175 takes 0.75"
  assert property_value(properties:, id: 176) == bits(0x3d4ccccd)
    as "ShieldRegenPct: entry 2 on property 176 takes 0"
  assert property_value(properties:, id: 178) == bits(0x45a02800)
    as "ShieldRebootTime: entry 3 on property 178 takes 0.5"
}

/// No item the Novice loadouts wear has a kind-2 or kind-4 ItemStat entry, so every item the
/// loadout puts on at entry is rolled with no byte and its word is 0.
pub fn no_novice_loadout_item_has_a_random_stat_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let loadouts =
    list.filter_map(character_creation.all(tables), fn(row) {
      loadout.of(
        tables:,
        class_id: ClassId(row.class_id),
        faction_id: row.faction_id,
      )
    })
  assert loadouts != [] as "the client's CharacterCreation holds Novice starts"
  list.each(loadouts, fn(loadout) {
    let items =
      list.append(list.map(loadout.armor, fn(equipped) { equipped.item }), [
        loadout.weapon,
      ])
    list.each(items, fn(item) {
      let assert Ok(entries) =
        item_property.stat_entries_of(tables:, item2_id: item.value)
        as "the Novice item has its Item2 and ItemStat rows"
      assert list.all(entries, fn(entry) {
        !item_stat_kind.is_crafting_socket(entry)
        && result.is_error(item_stat_kind.random_group_of(entry))
      })
        as "the Novice item holds no random entry"
      assert random_stat.roll_bytes(tables:, item2_id: item.value) == 0
        as "so no entropy is drawn for it"
    })
  })
}

pub fn starting_gear_holds_no_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Only the Novice (PreTutorial, start enum 4) rows of a player's class and faction are
  // given (`loadout.build`); the other start enums name items nothing hands out.
  let rows =
    loadout.playable_rows(tables:)
    |> list.filter(fn(row) { row.character_creation_start_enum == 4 })
  assert rows != [] as "the client's CharacterCreation holds Novice starts"
  let named = list.flat_map(rows, fn(row) { loadout.items_of(row:) })
  assert named != [] as "the rows name starting items"
  let worn =
    list.flat_map(rows, fn(row) {
      case
        loadout.of(
          tables:,
          class_id: ClassId(row.class_id),
          faction_id: row.faction_id,
        )
      {
        Ok(loadout) -> [
          loadout.weapon,
          ..list.map(loadout.armor, fn(equipped) { equipped.item })
        ]
        Error(Nil) -> []
      }
    })
  assert worn != [] as "the Novice starts have a loadout"
  let deprecated =
    list.append(list.map(named, Item2Id), worn)
    |> list.filter(fn(item) { item_property.is_deprecated(tables:, item:) })
  assert deprecated == []
    as "no item a character starts with, named by CharacterCreation or worn by its loadout, is deprecated"
}

/// An entry tells each open set by its own 0x19D and says nothing of one that is not open
/// (`lua.action_set_unlock`): the client keeps a set locked until a message says otherwise. Set 0
/// is open with no stored row (the server's choice).
pub fn entry_sends_0x19d_for_each_open_set_and_none_for_a_locked_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let action_sets =
    store.ActionSets(
      ..limited_action_set_support.with_rows(slots: [], tiers: [], amps: []),
      opened_sets: [1, 3],
    )
  let world_entry_support.Played(effects:, ..) =
    world_entry_support.played_in(
      world_entry_support.joined_with_action_sets(
        class_id: 7,
        level: 4,
        action_sets:,
        unset: [],
      ),
    )
  let sent =
    world_entry_support.frames_of(effects:)
    |> list.filter(fn(frame) { frame.message_id == action_set.message_id })
    |> list.map(fn(frame) {
      let assert Ok(set) = action_set.decode(frame.body) as "0x19d decodes"
      set
    })
  assert list.map(sent, fn(set) {
      #(set.action_set_index, int.bitwise_and(set.unlocked, 1), set.result)
    })
    == [#(0, 1, 1), #(1, 1, 1), #(3, 1, 1)]
    as "opcode.0x19d.set_value: sets 0, 1 and 3 unlocked, and no message for set 2"
  assert list.map(sent, fn(set) {
      list.map(set.shortcuts, fn(shortcut) { shortcut.object_id })
    })
    == list.repeat([27_638, 20_684, 20_325], 3)
    as "a set with no saved bar shows the class's three starting abilities"
}

pub fn entry_names_the_active_set_in_0x25e_and_gives_the_unit_its_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    list.append(
      limited_action_set_support.rows_of(
        set: 0,
        ids: limited_action_set_support.ids_a,
      ),
      limited_action_set_support.rows_of(
        set: 1,
        ids: limited_action_set_support.ids_b,
      ),
    )
  let world_entry_support.Played(effects:, unit:, ..) =
    world_entry_support.played_in(
      world_entry_support.joined_with_action_sets(
        class_id: 7,
        level: 10,
        action_sets: store.ActionSets(
          ..limited_action_set_support.with_rows(
            slots: rows,
            tiers: [],
            amps: [],
          ),
          opened_sets: [1],
          active: 1,
        ),
        unset: [],
      ),
    )
  let assert Ok(state) =
    player_character_state.decode(
      {
        world_entry_support.only_frame(
          frames: world_entry_support.frames_of(effects:),
          message_id: player_character_state.message_id,
        )
      }.body,
    )
    as "0x25e decodes"
  assert state.active_action_set == 1
  assert limited_action_set_support.slot_ids(slots: unit.copies.bars.bar)
    == limited_action_set_support.ids_b
    as "the unit holds set 1's bar"
}

pub fn a_held_armor_with_no_stat_choice_is_sent_at_world_entry_as_version_1_with_its_rune_slot_typed_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 1139 is armor of quality 3 and power level 25 with no rune instance row, so the
  // client counts one rune slot for it (`0x14040efb0`).
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let armor =
    HeldItem(
      item_guid: 900,
      item2_id: Item2Id(1139),
      location: 1,
      bag_index: 0,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    )
  let #(effects, _) =
    world_entry_support.entry_holding(
      tables: character_tables.shared(),
      character:,
      items: list.append(world_entry_support.novice_items(character:), [armor]),
    )
  let assert [sent] =
    world_entry_support.frames_of(effects:)
    |> world_entry_support.items_added
    |> list.filter(fn(added) { added.held_item.item.item_guid == 900 })
    as "the armor is sent once"
  assert sent.held_item.item.random_stats == 0x0100000000000000
    as "0x14040bd50: a word of version 0 is unpacked to no word, so version 1 with no choice is sent"
  assert list.contains(
    [128, 256, 384, 512, 640, 768],
    sent.held_item.item.rune_slots,
  )
    as "opcode.0x111.rune_words: slot 0 holds an element, 1 to 6, at bits 7 to 9, and no other slot a type"
}
