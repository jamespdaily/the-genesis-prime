//// A player's look (`genesis_prime/shared/item/look`). Expected values come from these places:
//// - `opcode.0x262.worn_visuals`: a worn item's visual is its slot, its display, colour
////   set 0 and dye 0; the Engineer of faction 166's Novice set is chest 3842 in slot 1
////   and the weapon 3409 in slot 20 (`Item2.novice_visuals`).
//// - `Spell4Effects.effectType.112`: the Eradication ExoSuit is ItemDisplay 4807
////   'AMR_Mechsuit_000' (`-- ItemDisplay 4807`) in ItemSlot 64 (`-- Item2Type 346`), and
////   the Warrior of faction 167's Novice weapon, display 119, is a WeaponPrimary display
////   in slot 20 (`Item2.novice_visuals`).
//// - `opcode.0x933.empty_display`: display 0 empties a slot, and to put back a slot that
////   held an item 0x933 carries that item's display and colour.
//// - The server's choices, which the module's doc names: the newest disguise on a slot
////   shows, and a source is held once (the properties' rule, `unit_properties`).

import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/table/id.{ItemDisplayId, ItemSlotId}
import genesis_prime/platform/store/store
import genesis_prime/shared/guild/holomark
import genesis_prime/shared/item/look.{Disguise}
import genesis_prime/shared/item/worn_visual.{WornVisual}
import gleam/list
import support/character_tables
import support/game_connection_support
import tools/owned_test
import unit/cast/cast_support

/// The EngineerMechSuit slot (`-- ItemSlot 64`) and WeaponPrimary (`-- ItemSlot 20`).
const suit_slot = 64

const weapon_slot = 20

/// The Eradication ExoSuit's display for an Exile (`-- ItemDisplay 4807`) and for a
/// Dominion player (7221).
const exile_suit = 4807

const dominion_suit = 7221

/// The Engineer of faction 166's Novice chest and weapon (`Item2.novice_visuals`).
const chest = ItemVisual(slot: 1, display_id: 3842, item_color_set_id: 0, dye: 0)

const novice_weapon =
  ItemVisual(slot: 20, display_id: 3409, item_color_set_id: 0, dye: 0)

fn disguise(slot slot: Int, display display: Int) -> look.Disguise {
  Disguise(shown: [
    WornVisual(
      slot: ItemSlotId(slot),
      display: ItemDisplayId(display),
      color_set: 0,
      dye: 0,
    ),
  ])
}

/// An Engineer whose 0x262 lists its chest and weapon and nothing in slot 64.
fn engineer() -> look.Look {
  look.new(base: [chest, novice_weapon])
}

pub fn a_disguise_on_a_slot_the_base_lacks_reports_that_slot_with_its_display_and_colour_0_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, changed) =
    look.start(
      look: engineer(),
      source: cast_support.source_of(cast_id: 1, effect_id: 112_543),
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  assert changed
    == [game_connection_support.look(slot: suit_slot, display: exile_suit)]
    as "slot 64, display 4807, colour set 0 and dye 0 (opcode.0x262.worn_visuals)"
}

pub fn ending_a_disguise_over_a_slot_the_base_lacks_reports_display_0_test() -> Nil {
  use <- owned_test.run(5000)
  let started = cast_support.source_of(cast_id: 1, effect_id: 112_543)
  let #(look, _) =
    look.start(
      look: engineer(),
      source: started,
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  let #(look, changed) = look.end(look:, source: started)
  assert changed == [game_connection_support.look(slot: suit_slot, display: 0)]
    as "display 0 empties slot 64 (opcode.0x933.empty_display)"
  assert look.visuals(look:) == [chest, novice_weapon]
    as "the 0x262's list after the end is the base's"
}

pub fn a_disguise_on_a_base_slot_replaces_its_display_and_its_end_puts_the_whole_visual_back_test() -> Nil {
  use <- owned_test.run(5000)
  // The Engineer's weapon is dyed: colour set 5 and dye 0x12345, so that the restore has
  // a colour to put back (opcode.0x933.empty_display: "that item's display and colour").
  let dyed =
    ItemVisual(slot: 20, display_id: 3409, item_color_set_id: 5, dye: 0x12345)
  let held = cast_support.source_of(cast_id: 2, effect_id: 90_001)
  let #(look, started) =
    look.start(
      look: look.new(base: [chest, dyed]),
      source: held,
      disguise: disguise(slot: weapon_slot, display: 119),
    )
  assert started
    == [game_connection_support.look(slot: weapon_slot, display: 119)]
    as "the disguise's display with colour 0, over the base's"
  let #(_, ended) = look.end(look:, source: held)
  assert ended == [dyed]
    as "the base's display, colour set and dye, not colour 0"
}

pub fn two_disguises_on_one_slot_show_the_newest_and_ending_the_newest_shows_the_older_test() -> Nil {
  use <- owned_test.run(5000)
  let older = cast_support.source_of(cast_id: 1, effect_id: 112_543)
  let newer = cast_support.source_of(cast_id: 2, effect_id: 178_142)
  let #(look, _) =
    look.start(
      look: engineer(),
      source: older,
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  let #(look, second) =
    look.start(
      look:,
      source: newer,
      disguise: disguise(slot: suit_slot, display: dominion_suit),
    )
  assert second
    == [game_connection_support.look(slot: suit_slot, display: dominion_suit)]
    as "the newest shows"
  let #(look, ended_newer) = look.end(look:, source: newer)
  assert ended_newer
    == [game_connection_support.look(slot: suit_slot, display: exile_suit)]
    as "the older shows again"
  let #(_, ended_older) = look.end(look:, source: older)
  assert ended_older
    == [game_connection_support.look(slot: suit_slot, display: 0)]
}

pub fn ending_the_older_of_two_disguises_first_reports_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let older = cast_support.source_of(cast_id: 1, effect_id: 112_543)
  let newer = cast_support.source_of(cast_id: 2, effect_id: 178_142)
  let #(look, _) =
    look.start(
      look: engineer(),
      source: older,
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  let #(look, _) =
    look.start(
      look:,
      source: newer,
      disguise: disguise(slot: suit_slot, display: dominion_suit),
    )
  let #(look, ended_older) = look.end(look:, source: older)
  assert ended_older == [] as "the newer still shows, so no slot changed"
  let #(_, ended_newer) = look.end(look:, source: newer)
  assert ended_newer
    == [game_connection_support.look(slot: suit_slot, display: 0)]
    as "the older is gone, so the base's nothing shows"
}

pub fn the_same_source_started_twice_is_held_once_and_a_source_not_held_ends_with_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let held = cast_support.source_of(cast_id: 1, effect_id: 112_543)
  let #(look, first) =
    look.start(
      look: engineer(),
      source: held,
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  assert first != []
  let #(look, again) =
    look.start(
      look:,
      source: held,
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  assert again == [] as "the second start of one source reports nothing"
  let #(look, ended) = look.end(look:, source: held)
  assert ended == [game_connection_support.look(slot: suit_slot, display: 0)]
  let #(_, ended_twice) = look.end(look:, source: held)
  assert ended_twice == [] as "held once, so the second end reports nothing"
  let #(_, never_held) =
    look.end(
      look: engineer(),
      source: cast_support.source_of(cast_id: 9, effect_id: 9),
    )
  assert never_held == [] as "a source not held reports nothing"
}

pub fn a_disguise_whose_display_the_slot_already_shows_reports_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // The Engineer's weapon, 3409, worn with colour 0: a disguise of the same display with
  // colour 0 moves nothing.
  let #(look, changed) =
    look.start(
      look: engineer(),
      source: cast_support.source_of(cast_id: 1, effect_id: 90_002),
      disguise: disguise(slot: weapon_slot, display: 3409),
    )
  assert changed == [] as "the slot shows 3409 in colour 0 already"
  assert look.visuals(look:) == [chest, novice_weapon]
}

pub fn the_0x262_list_is_the_base_with_each_disguised_slots_entry_replaced_or_added_at_the_end_test() -> Nil {
  use <- owned_test.run(5000)
  let #(look, _) =
    look.start(
      look: engineer(),
      source: cast_support.source_of(cast_id: 1, effect_id: 112_543),
      disguise: disguise(slot: suit_slot, display: exile_suit),
    )
  let #(look, _) =
    look.start(
      look:,
      source: cast_support.source_of(cast_id: 1, effect_id: 90_003),
      disguise: disguise(slot: weapon_slot, display: 119),
    )
  assert look.visuals(look:)
    == [
      chest,
      game_connection_support.look(slot: weapon_slot, display: 119),
      game_connection_support.look(slot: suit_slot, display: exile_suit),
    ]
    as "slot 20 replaced in place, slot 64 added at the end (opcode.0x262.worn_visuals)"
}

pub fn a_row_with_two_displays_reports_both_in_slot_order_test() -> Nil {
  use <- owned_test.run(5000)
  // A DisguiseOutfit row can name a dataBits02 and a dataBits01 display
  // (`Spell4Effects.effectType.112`): both are shown, and one 0x933 carries them in
  // slot order.
  let #(_, changed) =
    look.start(
      look: engineer(),
      source: cast_support.source_of(cast_id: 1, effect_id: 90_004),
      disguise: Disguise(shown: [
        WornVisual(
          slot: ItemSlotId(suit_slot),
          display: ItemDisplayId(exile_suit),
          color_set: 0,
          dye: 0,
        ),
        WornVisual(
          slot: ItemSlotId(weapon_slot),
          display: ItemDisplayId(119),
          color_set: 0,
          dye: 0,
        ),
      ]),
    )
  assert changed
    == [
      game_connection_support.look(slot: weapon_slot, display: 119),
      game_connection_support.look(slot: suit_slot, display: exile_suit),
    ]
}

pub fn a_rebase_reports_each_changed_slot_and_display_0_for_an_emptied_one_test() -> Nil {
  use <- owned_test.run(5000)
  // The Engineer of faction 166's Novice set: chest 3842 (slot 1), legs 3844 (slot 2),
  // shoulder 4179 (slot 4) and weapon 3409 (slot 20) (`Item2.novice_visuals`); faction
  // 167's chest is 3838.
  let before =
    look.new(base: [
      chest,
      game_connection_support.look(slot: 2, display: 3844),
      game_connection_support.look(slot: 4, display: 4179),
      novice_weapon,
    ])
  let #(look, changed) =
    look.rebased(look: before, base: [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: 4, display: 4179),
    ])
  assert changed
    == [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: 2, display: 0),
      game_connection_support.look(slot: weapon_slot, display: 0),
    ]
    as "slot 1 shows the new chest, the emptied slots 2 and 20 show display 0 (opcode.0x933.empty_display), slot 4 is unchanged and reports nothing, in slot order"
  assert look.visuals(look:)
    == [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: 4, display: 4179),
    ]
    as "the 0x262's list is the new base"
  let #(_, again) =
    look.rebased(look:, base: [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: 4, display: 4179),
    ])
  assert again == [] as "the same base reports nothing"
  let #(_, added) =
    look.rebased(look:, base: [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: 4, display: 4179),
      game_connection_support.look(slot: weapon_slot, display: 119),
    ])
  assert added
    == [game_connection_support.look(slot: weapon_slot, display: 119)]
    as "a slot the base gains reports its visual"
  let dyed =
    ItemVisual(slot: 1, display_id: 3838, item_color_set_id: 5, dye: 0x12345)
  let #(_, dye_changed) =
    look.rebased(look:, base: [
      dyed,
      game_connection_support.look(slot: 4, display: 4179),
    ])
  assert dye_changed == [dyed]
    as "a colour set or dye that changes is a change, carried whole"
}

pub fn a_rebase_under_a_held_look_reports_nothing_and_its_end_shows_the_new_base_test() -> Nil {
  use <- owned_test.run(5000)
  let held = cast_support.source_of(cast_id: 2, effect_id: 90_001)
  let #(look, _) =
    look.start(
      look: engineer(),
      source: held,
      disguise: disguise(slot: weapon_slot, display: 119),
    )
  // The weapon is taken off and the chest changed while the disguise holds the weapon
  // slot.
  let #(look, changed) =
    look.rebased(look:, base: [
      game_connection_support.look(slot: 1, display: 3838),
    ])
  assert changed == [game_connection_support.look(slot: 1, display: 3838)]
    as "the chest's change shows, and slot 20, which the disguise holds, reports nothing"
  assert look.visuals(look:)
    == [
      game_connection_support.look(slot: 1, display: 3838),
      game_connection_support.look(slot: weapon_slot, display: 119),
    ]
    as "the 0x262's list keeps the disguise on slot 20"
  let #(_, ended) = look.end(look:, source: held)
  assert ended == [game_connection_support.look(slot: weapon_slot, display: 0)]
    as "the end shows the new base, which holds no weapon: display 0"
  // A weapon the base holds in place of the one it had shows when the hold ends.
  let #(look, _) =
    look.start(
      look: engineer(),
      source: held,
      disguise: disguise(slot: weapon_slot, display: 119),
    )
  let #(look, changed) =
    look.rebased(look:, base: [
      chest,
      game_connection_support.look(slot: weapon_slot, display: 1354),
    ])
  assert changed == [] as "a new weapon under the disguise reports nothing"
  let #(_, ended) = look.end(look:, source: held)
  assert ended
    == [game_connection_support.look(slot: weapon_slot, display: 1354)]
    as "the end shows the new weapon, the Esper's display 1354"
}

/// The item visual of a mark: a banner part in its slot, or a mark's model.
fn mark(slot slot: Int, display display: Int, dye dye: Int) -> ItemVisual {
  ItemVisual(slot:, display_id: display, item_color_set_id: 0, dye:)
}

/// The mark slots as they empty.
fn emptied() -> List(ItemVisual) {
  list.map([52, 54, 55, 56, 61, 62, 63], mark(_, 0, 0))
}

pub fn a_members_look_carries_the_marks_it_may_show_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // GuildStandardPart 4, 5 and 6: displays 2634, 2635 and 2961. DyeColorRamp 2, 3 and 4 have
  // the rampIndexes 1, 2 and 3.
  let part = fn(part_id, color_1, color_2, color_3) {
    GuildStandardPart(part_id:, color_1:, color_2:, color_3:)
  }
  let banner =
    GuildStandard(
      background_icon: part(4, 4, 3, 2),
      foreground_icon: part(5, 0, 0, 0),
      scan_lines: part(6, 0, 0, 0),
    )
  let background_dye = 0x8000_0000 + 3 + 2 * 1024 + 1 * 1_048_576
  let plain = 0x8000_0000
  let choice = store.no_holomark_choice
  let marks = fn(banner, choice, sides) {
    holomark.marks(tables:, banner:, choice:, sides:)
  }
  let painted = [
    mark(52, 2961, plain),
    mark(54, 2634, background_dye),
    mark(55, 2635, plain),
    mark(56, 5411, 0),
  ]
  let back = mark(61, 5580, 0)
  let left = mark(62, 5581, 0)
  let right = mark(63, 5582, 0)
  let all = list.append(painted, [back, left, right])

  assert marks(banner, choice, True) == all as "a member's seven slots"
  assert marks(banner, store.HolomarkChoice(..choice, back_hidden: True), True)
    == list.append(painted, [left, right])
    as "the back one hidden"
  assert marks(banner, store.HolomarkChoice(..choice, left_hidden: True), True)
    == list.append(painted, [back, right])
    as "the left one hidden"
  assert marks(banner, store.HolomarkChoice(..choice, right_hidden: True), True)
    == list.append(painted, [back, left])
    as "the right one hidden"
  assert marks(banner, store.HolomarkChoice(..choice, near: True), True)
    == list.append(painted, [
      mark(61, 7163, 0),
      mark(62, 7164, 0),
      mark(63, 7165, 0),
    ])
    as "the near distance"
  assert marks(banner, choice, False) == list.append(painted, [back])
    as "without reward property 28, no sides"
  assert marks(store.no_banner, choice, True) == []
    as "a guild with no banner shows nothing"

  let #(member, changed) = look.marked(look: engineer(), marks: all)
  assert changed == all
  assert look.visuals(look: member) == list.append([chest, novice_weapon], all)
  // A worn item moves: the marks stay.
  let #(moved, changed) = look.rebased(look: member, base: [novice_weapon])
  assert changed == [mark(1, 0, 0)]
  assert look.visuals(look: moved) == list.append([novice_weapon], all)

  let #(left_guild, changed) = look.marked(look: member, marks: [])
  assert changed == emptied() as "one who leaves has display 0 in all seven"
  assert look.visuals(look: left_guild) == [chest, novice_weapon]
}
