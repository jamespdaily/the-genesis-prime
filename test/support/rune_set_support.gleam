//// The runes, hosts and bonuses of the rune effect tests.
////
//// - Set 3: rune 79379 (power 2) and 78632 (power 1), bonuses `ItemSetBonus` 14, 24, 39, 62
////   and 77 at powers 2 to 6.
//// - Set 52: runes 86838, 86839 and 86840 (power 1) and 86854 (power 2), item level 80,
////   bonuses 212, 213 and 214 at powers 2, 3 and 4, whose spells 85638, 85639 and 85640 are
////   the tiers 100, 200 and 300 of one stack group.
//// - Rune 80989 (item level 30) has the equip spell 81974.
//// - Hosts: the chest 69754 (item level 100, five slots), the chest 90178 and the legs 90179
////   (item level 135, two slots each).

import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/gear
import genesis_prime/shared/unit/copy
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import root/unit_take_support
import support/rune_support

pub const spell_rune = 80_989

pub const set3_power2 = 79_379

pub const set3_power1 = 78_632

pub const set52_a = 86_838

pub const set52_b = 86_839

pub const set52_c = 86_840

pub const set52_power2 = 86_854

/// `item` with these runes, each in a Fusion slot, which takes a rune of any element.
pub fn filled(item item: HeldItem, ids ids: List(Int)) -> HeldItem {
  rune_support.holding(
    item:,
    types: list.map(ids, fn(_) { rune_support.fusion }),
    ids:,
  )
}

/// The chest 69754 worn with these runes.
pub fn chest(ids ids: List(Int)) -> HeldItem {
  filled(item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0), ids:)
}

/// The chest 90178 worn with these runes.
pub fn second_chest(ids ids: List(Int)) -> HeldItem {
  filled(item: rune_support.worn(guid: 61, item2_id: 90_178, index: 0), ids:)
}

/// The legs 90179 worn with these runes.
pub fn legs(ids ids: List(Int)) -> HeldItem {
  filled(item: rune_support.worn(guid: 62, item2_id: 90_179, index: 1), ids:)
}

/// `unit` after its character copies it the gear `worn`, and what it wrote.
pub fn geared(
  unit unit: unit_state.State,
  worn worn: gear.Gear,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    input: unit_input.FromCharacter(
      message: unit_message.Copy(
        from: unit_take_support.the_character(),
        revision: unit.copies.revisions.gear + 1,
        change: copy.GearChanged(gear: worn),
        before: [],
      ),
    ),
    monotonic_ms: 0,
    unit_settings:,
  )
}
