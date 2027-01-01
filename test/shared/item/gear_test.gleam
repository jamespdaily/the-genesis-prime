//// What a player's worn items give (`genesis_prime/shared/item/gear`), from the client's
//// rows read as the shared tables (`fixture_tables`). Expected values come from
//// these places.
//// - The Novice sets and what they wear: `novice_tables` (`Item2.novice_set`,
////   `opcode.0x262.worn_visuals`), which lists each set's items from the PreTutorial
////   CharacterCreation rows and the displays of the ItemDisplaySourceEntry rows of
////   their source, type and power level, in ItemSlot order.
//// - The sums of a Novice set, `0x14040df10` (ratings), `0x14040e340` (armor),
////   `0x14040e3d0` (Base Health) and `0x14040dbf0` (the shield): Assault Rating
////   167.0625 from the weapon and 9.0 + 9.0 + 7.2 + 5.4 + 5.4 from the five armor
////   pieces, so 203.0625, Support Rating 55.6875, Armor 250 (Warrior, Engineer), 200
////   (Medic, Stalker) or 150 (Esper, Spellslinger), Base Health 600, the shield's
////   ShieldCapacityMax 450, ShieldMitigationMax 0.625, ShieldRegenPct 0.15 and
////   ShieldRebootTime 5125. The slot modifiers 1.25 (chest), 1.25 (legs), 1 (shoulder),
////   0.75 (feet) and 0.75 (hands), which the ratings above show, split Base Health and
////   Armor by piece: the chest gives a quarter of each (150 of the 600) and its Assault
////   Rating 9.0. The client works in 32-bit floats, so a test takes a sum within 0.0001.
//// - Health: CreatureLevel row 1's Base Health 135.97 and the armor's 600, 736 at level
////   1; row 9's 2295.49 and 600, 2895 (`player.level1_base_health`); the table holds
////   the rows 1 to 101.
//// - The properties without a shield: the UnitProperty2 rows' defaultValue of 41
////   (ShieldCapacityMax) 0.0, 175 (ShieldMitigationMax) 0.0, 176 (ShieldRegenPct) 0.25
////   and 178 (ShieldRebootTime) 2500.0 (`UnitProperty2.client_value`).
//// - An item the reader leaves unread: the PvP flags 0x8000 and `0x1404445d0` (the flags
////   0x4000), as `item_property` records.

import genesis_prime/data/message/float32
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/creature_level
import genesis_prime/data/table/id.{ClassId, Item2Id, UnitProperty2Id}
import genesis_prime/data/table/unit_property2
import genesis_prime/platform/store/store.{type HeldItem, HeldCostume, HeldItem}
import genesis_prime/shared/creature/creature_columns
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_property.{ItemProperties}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/item/worn_gear.{EquipSpell, Gear}
import genesis_prime/shared/item/worn_visual
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_properties
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import qcheck
import support/character_support
import support/fixture_tables
import support/item_builder
import support/novice_tables.{type Set}
import support/place_support
import support/planted_table.{Integer}
import support/properties_support
import support/unit_support
import support/worn_item_support
import tools/owned_test

/// The armor a class's Novice set gives: heavy 250, medium 200, light 150.
fn armor_of(class_id class_id: Int) -> Float {
  case class_id {
    1 | 2 -> 250.0
    4 | 5 -> 200.0
    _ -> 150.0
  }
}

/// The items of a set at a location, each at its bag index, with the guids 1 to 7.
fn held_at(set set: Set, location location: Int) -> List(HeldItem) {
  list.index_map(novice_tables.equipped_of(set:), fn(pair, index) {
    HeldItem(
      ..item_builder.held_item(),
      item_guid: index + 1,
      item2_id: Item2Id(pair.0),
      location:,
      bag_index: pair.1,
    )
  })
}

/// The set of Warrior and faction 167, CharacterCreation row 466.
fn warrior_167() -> Set {
  let assert Ok(set) =
    list.find(novice_tables.sets(), fn(set) { set.creation_id == 466 })
    as "the Novice sets hold row 466"
  set
}

/// Whether a value is the source's decimal, to the 32-bit floats' error.
fn close(value value: Float, to expected: Float) -> Bool {
  float.absolute_value(value -. expected) <. 0.0001
}

fn visuals_of(set set: Set) -> List(item_visual.ItemVisual) {
  list.map(
    novice_tables.worn_visuals(
      class_id: set.class_id,
      faction_id: set.faction_id,
    ),
    fn(pair) {
      ItemVisual(slot: pair.0, display_id: pair.1, item_color_set_id: 0, dye: 0)
    },
  )
}

pub fn the_novice_set_held_at_location_0_gives_the_loadouts_properties_visuals_and_weapon_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(novice_tables.sets(), fn(set) {
    let name =
      "class "
      <> int.to_string(set.class_id)
      <> " faction "
      <> int.to_string(set.faction_id)
    let worn =
      gear.of_items(tables:, level: 1, items: held_at(set:, location: 0))
    let properties = worn.properties
    assert close(value: properties.assault_rating, to: 203.0625)
      as { "0x14040df10: the Assault Rating of " <> name <> " is 203.0625" }
    assert close(value: properties.support_rating, to: 55.6875)
      as { "0x14040df10: the Support Rating of " <> name <> " is 55.6875" }
    assert close(value: properties.armor, to: armor_of(class_id: set.class_id))
      as { "0x14040e340: the Armor of " <> name }
    assert close(value: properties.base_health, to: 600.0)
      as { "0x14040e3d0: the Base Health of " <> name <> " is 600" }
    let assert Some(shield) = properties.shield
      as { "0x14040dbf0: the set of " <> name <> " holds a shield" }
    assert close(value: shield.capacity_max, to: 450.0)
      && close(value: shield.mitigation_max, to: 0.625)
      && close(value: shield.regen_percent, to: 0.15)
      && shield.reboot_time_ms == 5125
      as { "0x14040dbf0: the shield of " <> name }
    assert worn.visuals == visuals_of(set:)
      as {
        "opcode.0x262.worn_visuals: the set of "
        <> name
        <> " is drawn as its five armor pieces and its weapon, in slot order"
      }
    assert worn.weapon == Some(Item2Id(set.weapon))
      as { "the item in bag index 16 is the weapon of " <> name }
    assert worn.unread == []
      as { "the Novice items are read in full, " <> name }
    assert gear.max_health(tables:, gear: worn, level: 1) == Ok(736)
      as {
        "player.level1_base_health: the "
        <> name
        <> "'s 135.97 (CreatureLevel row 1) and 600 (the armor) round to 736"
      }
    let assert Ok(loadout) =
      loadout.of(
        tables:,
        class_id: ClassId(set.class_id),
        faction_id: set.faction_id,
      )
      as { "the tables hold a Novice set for " <> name }
    assert list.map(loadout.visuals, worn_visual.item_visual) == worn.visuals
      && loadout.properties == worn.properties
      && Some(loadout.weapon) == worn.weapon
      as "the loadout of the same set draws, gives and wields the same"
  })
}

pub fn items_not_at_location_0_give_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let set = warrior_167()
  let nothing =
    ItemProperties(
      base_health: 0.0,
      assault_rating: 0.0,
      support_rating: 0.0,
      armor: 0.0,
      shield: None,
      budget: dict.new(),
    )
  // The bag (location 1), the bank (location 2) and the ability bag (location 4).
  list.each([1, 2, 4], fn(location) {
    let worn = gear.of_items(tables:, level: 1, items: held_at(set:, location:))
    assert worn.properties == nothing
      && worn.visuals == []
      && worn.weapon == None
      && worn.unread == []
      as {
        "opcode.0x262.worn_visuals: only location 0 is worn, so the set at location "
        <> int.to_string(location)
        <> " gives nothing"
      }
  })
  let chest_worn =
    list.map(held_at(set:, location: 1), fn(item) {
      case item.bag_index {
        0 -> HeldItem(..item, location: 0)
        _ -> item
      }
    })
  let worn = gear.of_items(tables:, level: 1, items: chest_worn)
  assert close(value: worn.properties.base_health, to: 150.0)
    && close(value: worn.properties.assault_rating, to: 9.0)
    && worn.properties.shield == None
    && list.map(worn.visuals, fn(visual) { visual.slot }) == [1]
    as "a chest at location 0 among items in a bag gives its own 150 Base Health and 9.0 Assault Rating, and only it is drawn"
}

pub fn without_the_chest_armor_and_health_fall_by_its_values_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let set = warrior_167()
  let without_chest =
    list.filter(held_at(set:, location: 0), fn(item) { item.bag_index != 0 })
  let worn = gear.of_items(tables:, level: 1, items: without_chest)
  assert close(value: worn.properties.base_health, to: 450.0)
    as "the chest's quarter of the 600 is gone"
  assert close(value: worn.properties.armor, to: 187.5)
    as "the chest's quarter of a heavy set's 250 is gone"
  assert close(value: worn.properties.assault_rating, to: 194.0625)
    as "the chest's 9.0 of 203.0625 is gone"
  assert close(value: worn.properties.support_rating, to: 55.6875)
    as "the armor gives no Support Rating, so it stays"
  assert gear.max_health(tables:, gear: worn, level: 1) == Ok(586)
    as "135.97 and 450 round to 586"
  assert list.map(worn.visuals, fn(visual) { visual.slot }) == [2, 4, 5, 6, 20]
    as "the chest's slot 1 is not drawn, and the other four armor slots and the weapon are"
  assert worn.weapon == Some(Item2Id(81_346)) as "the weapon stays"
  let assert Ok(health) =
    gear.bases(tables:, gear: worn, level: 1, focus_pool: 0.0)
    as "CreatureLevel has row 1"
  assert health
    |> list.key_find(UnitProperty2Id(7))
    |> result_is_close(to: 586.0)
    as "property 7, BaseHealth, is the maximum health"
}

fn result_is_close(
  found found: Result(Float, Nil),
  to expected: Float,
) -> Bool {
  case found {
    Ok(value) -> close(value:, to: expected)
    Error(Nil) -> False
  }
}

pub fn without_a_shield_its_four_properties_are_the_defaults_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let set = warrior_167()
  let all = held_at(set:, location: 0)
  let without_shield = list.filter(all, fn(item) { item.bag_index != 15 })
  let bare = gear.of_items(tables:, level: 1, items: without_shield)
  assert bare.properties.shield == None as "no shield is worn"
  let assert Ok(bases) =
    gear.bases(tables:, gear: bare, level: 1, focus_pool: 0.0)
    as "CreatureLevel has row 1"
  assert list.filter(list.map(bases, fn(base) { { base.0 }.value }), fn(id) {
      list.contains([7, 35, 36, 41, 42, 175, 176, 178], id)
    })
    == [7, 35, 36, 41, 42, 175, 176, 178]
    as "the gear sets properties 7, 35, 36, 42 and the four shield properties, in id order"
  assert list.filter(bases, fn(base) {
      list.contains([41, 175, 176, 178], { base.0 }.value)
    })
    == [
      #(UnitProperty2Id(41), 0.0),
      #(UnitProperty2Id(175), 0.0),
      #(UnitProperty2Id(176), 0.25),
      #(UnitProperty2Id(178), 2500.0),
    ]
    as "UnitProperty2's defaultValue of ShieldCapacityMax 0, ShieldMitigationMax 0, ShieldRegenPct 0.25 and ShieldRebootTime 2500"
  let shielded = gear.of_items(tables:, level: 1, items: all)
  let assert Ok(with_shield) =
    gear.bases(tables:, gear: shielded, level: 1, focus_pool: 0.0)
    as "CreatureLevel has row 1"
  let shield_part =
    list.filter(with_shield, fn(base) {
      list.contains([41, 175, 176, 178], { base.0 }.value)
    })
    |> list.map(fn(base) { #({ base.0 }.value, base.1) })
  assert list.map(shield_part, fn(pair) { pair.0 }) == [41, 175, 176, 178]
    as "the four shield properties, in id order"
  let assert [#(_, capacity), #(_, mitigation), #(_, regen), #(_, reboot)] =
    shield_part
  assert close(value: capacity, to: 450.0)
    && close(value: mitigation, to: 0.625)
    && close(value: regen, to: 0.15)
    && close(value: reboot, to: 5125.0)
    as "0x14040dbf0: the Novice shield's capacity, mitigation, regeneration and reboot time replace the defaults"
}

pub fn a_worn_item_with_an_unread_branch_warns_with_the_reason_and_no_issue_test() -> Nil {
  use <- owned_test.run(60_000)
  let nothing =
    ItemProperties(
      base_health: 0.0,
      assault_rating: 0.0,
      support_rating: 0.0,
      armor: 0.0,
      shield: None,
      budget: dict.new(),
    )
  let chest_slot =
    ItemVisual(slot: 1, display_id: 3838, item_color_set_id: 0, dye: 0)
  // A copy of the Warrior's chest that is a PvP item, flags 0x8000: its budget rows are
  // read, its PvP branches are not, and its warning gives the reason.
  fixture_tables.added(
    table: "Item2",
    copy_of: 81_359,
    id: 99_001,
    with: [#("flags", Integer(0x8001))],
    body: fn(tables) {
      let worn =
        gear.of_items(tables:, level: 1, items: [
          HeldItem(
            ..item_builder.held_item(),
            item2_id: Item2Id(99_001),
            location: 0,
            bag_index: 0,
          ),
        ])
      assert worn.properties == nothing as "a PvP item gives no properties"
      assert worn.visuals == [chest_slot]
        as "it is worn and drawn all the same, as the chest of its source, type and level"
      assert worn.unread
        == [
          #(
            Item2Id(99_001),
            item_property.Unread(item2_id: 99_001, gap: item_property.PvpItem),
          ),
        ]
        as "it is listed unread, with its id and its reason"
      assert gear.warnings(gear: worn, known: None)
        == [
          "the worn item 99001 gives no properties: the item 99001 is not read: it is a PvP item",
        ]
        as "one warning names the item and the reason, and ends there"
      assert !string.contains(
        string.join(gear.warnings(gear: worn, known: None), " "),
        "issue",
      )
        as "no open issue is named"
    },
  )
  // A copy with the flags 0x4000: not read, and the client never dresses it.
  fixture_tables.added(
    table: "Item2",
    copy_of: 81_359,
    id: 99_001,
    with: [#("flags", Integer(0x4001))],
    body: fn(tables) {
      let worn =
        gear.of_items(tables:, level: 1, items: [
          HeldItem(
            ..item_builder.held_item(),
            item2_id: Item2Id(99_001),
            location: 0,
            bag_index: 0,
          ),
        ])
      assert worn.properties == nothing
        as "0x1404445d0: an item whose flags hold 0x4000 takes its fields from a proxy item, which the reader does not follow"
      assert worn.visuals == []
        as "0x140444130: an item whose flags hold 0x4000 is never dressed"
      let assert [
        #(Item2Id(99_001), item_property.Unread(item2_id: 99_001, ..)),
      ] = worn.unread
        as "it is listed unread"
      assert gear.warnings(gear: worn, known: None)
        == [
          "the worn item 99001 gives no properties: the item 99001 is not read: its flags hold 0x4000, so the client takes its fields from a proxy item",
        ]
        as "the warning of a proxy item ends at its reason too"
      Nil
    },
  )
}

/// Item2 13394, a level-scaled light armor of power level 1 worn in the chest slot, gives its
/// Armor and Base Health at the wearer's level (`item_property`'s test of the same item): at
/// level 10 Armor 187.5 and Base Health 750 on top of CreatureLevel row 10's 2777.491, a
/// maximum health of 3527.
pub fn worn_level_scaled_gear_gives_its_bases_at_the_wearers_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let worn =
    gear.of_items(
      tables:,
      level: 10,
      items: one_item(item2_id: 13_394, location: 0, bag_index: 0),
    )
  assert worn.unread == [] as "the level-scaled armor is read"
  let assert Ok(bases) =
    gear.bases(tables:, gear: worn, level: 10, focus_pool: 0.0)
    as "CreatureLevel has row 10"
  assert bases
    |> list.key_find(UnitProperty2Id(42))
    |> result_is_close(to: 187.5)
    as "property 42, Armor, at the level 10 of the wearer"
  assert bases
    |> list.key_find(UnitProperty2Id(7))
    |> result_is_close(to: 3527.0)
    as "property 7, Base Health: CreatureLevel row 10's 2777.491 and the armor's 750, whole"
  assert gear.max_health(tables:, gear: worn, level: 10) == Ok(3527)
  let at_one =
    gear.of_items(
      tables:,
      level: 1,
      items: one_item(item2_id: 13_394, location: 0, bag_index: 0),
    )
  assert at_one != worn as "the same item at level 1 gives other properties"
}

pub fn max_health_at_a_level_uses_that_levels_creature_level_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let worn =
    gear.of_items(
      tables:,
      level: 9,
      items: held_at(set: warrior_167(), location: 0),
    )
  assert gear.max_health(tables:, gear: worn, level: 9) == Ok(2895)
    as "the client's CreatureLevel row 9's 2295.49 and the armor's 600, 2895"
  assert gear.max_health(tables:, gear: worn, level: 102)
    == Error(gear.NoCreatureLevel(level: 102))
    as "the client's CreatureLevel holds the rows 1 to 101 and none for level 102"
  let assert Ok(bases) =
    gear.bases(tables:, gear: worn, level: 9, focus_pool: 0.0)
    as "CreatureLevel has row 9"
  assert list.key_find(bases, UnitProperty2Id(7)) == Ok(2895.0)
    as "property 7 at level 9 is the maximum health there"
  assert gear.bases(tables:, gear: worn, level: 102, focus_pool: 0.0)
    == Error(gear.NoCreatureLevel(level: 102))
    as "no row, no bases"
}

pub fn a_missing_row_101_is_logged_as_the_base_combat_row_and_not_as_a_level_test() -> Nil {
  use <- owned_test.run(10_000)
  assert gear.describe(gear.NoBaseCombatRow)
    == "CreatureLevel has no row 101 with the columns of the player's base combat properties, so the player's base chances are unknown"
    as "row 101 is not a level, and the maximum health is not what failed"
}

pub fn an_item_whose_display_row_is_missing_is_not_drawn_and_gives_one_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  // A copy of the Warrior's chest naming a display no ItemDisplay row holds. The
  // client draws a worn item from its ItemDisplay row, so there is nothing to draw,
  // and the server says so once, naming the item and the table.
  fixture_tables.added(
    table: "Item2",
    copy_of: 81_359,
    id: 99_001,
    with: [#("itemDisplayId", Integer(99_999_999))],
    body: fn(tables) {
      let worn =
        gear.of_items(tables:, level: 1, items: [
          HeldItem(
            ..item_builder.held_item(),
            item2_id: Item2Id(99_001),
            location: 0,
            bag_index: 0,
          ),
        ])
      assert worn.visuals == []
        as "an item whose display the tables lack is not drawn"
      assert gear.warnings(gear: worn, known: None)
        == [
          "the look of the item 99001 is not drawn: the table ItemDisplay has no row 99999999",
        ]
        as "one warning names the item, the table and the id"
    },
  )
  // A worn item with no display of its own and no source is invisible, not a fault.
  fixture_tables.added(
    table: "Item2",
    copy_of: 81_359,
    id: 99_001,
    with: [#("itemDisplayId", Integer(0)), #("itemSourceId", Integer(0))],
    body: fn(tables) {
      let worn =
        gear.of_items(tables:, level: 1, items: [
          HeldItem(
            ..item_builder.held_item(),
            item2_id: Item2Id(99_001),
            location: 0,
            bag_index: 0,
          ),
        ])
      assert worn.visuals == [] as "an item with no display is not drawn"
      assert gear.warnings(gear: worn, known: None) == []
        as "and that is not a fault, so there is no warning"
    },
  )
}

/// One item worn at `bag_index`, or held in the bag (location 1).
fn one_item(
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> List(HeldItem) {
  worn_item_support.held_items(items: [#(item2_id, location, bag_index)])
}

/// Item2 1375 gives property 34, Critical Hit Rating, 64.125 (`item_property`'s test of
/// the same item, ItemBudget 3, ItemStat 4, 0x14040db30). Wearing it, `bases` lists
/// property 34 at UnitProperty2 34's defaultValue 0 and 64.125; in the bag it gives
/// nothing (`opcode.0x262.worn_visuals`), and 34 is listed at its default.
pub fn a_budget_rating_is_its_default_plus_the_worn_sum_and_returns_on_unequip_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let rating_of = fn(location) {
    let worn =
      gear.of_items(
        tables:,
        level: 1,
        items: one_item(item2_id: 1375, location:, bag_index: 5),
      )
    assert worn.unread == [] as "the gloves are read in full"
    let assert Ok(bases) =
      gear.bases(tables:, gear: worn, level: 1, focus_pool: 0.0)
      as "CreatureLevel has row 1"
    list.key_find(bases, UnitProperty2Id(34))
  }
  assert rating_of(0) == Ok(64.125)
    as "0x14040db30: the default 0 and the gloves' 64.125"
  assert rating_of(1) == Ok(0.0)
    as "taken off, property 34 is at its UnitProperty2 default"
}

/// Item2 71653 (an implant, ItemSlot ArmorImplant 0x400, armorModifier 1.0) has ItemBudget 10
/// (0.5, 0.5) and ItemStat 226, which names property 6 and Base Health (7). The curve at
/// power level 21 is GameFormula 1028's 7.5 + 0.35 x 21 = 14.85, so each share is 7.425
/// points; UnitProperty2 7's valuePerPoint is 18, 133.65 as the 32-bit float
/// 0x4305a667. Base Health at level 1 is CreatureLevel row 1's 135.97 (136 alone).
pub fn a_budget_base_health_adds_to_the_maximum_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let bare = gear.of_items(tables:, level: 1, items: [])
  assert gear.max_health(tables:, gear: bare, level: 1) == Ok(136)
    as "CreatureLevel row 1's 135.97"
  let worn =
    gear.of_items(
      tables:,
      level: 1,
      items: one_item(item2_id: 71_653, location: 0, bag_index: 10),
    )
  assert worn.unread == [] as "the implant is read in full"
  assert worn.properties.base_health == 133.65000915527344
    as "0x14040db30: Base Health from the budget, the 32-bit float 0x4305a667"
  assert gear.max_health(tables:, gear: worn, level: 1) == Ok(270)
    as "135.97 and 133.65 round to 270"
  let assert Ok(bases) =
    gear.bases(tables:, gear: worn, level: 1, focus_pool: 0.0)
    as "CreatureLevel has row 1"
  assert list.key_find(bases, UnitProperty2Id(7)) == Ok(270.0)
    as "property 7 at level 1 is the maximum health there"
  assert list.key_find(bases, UnitProperty2Id(6)) == Ok(74.25)
    as "property 6: 0.5 x 14.85 x 10 = 74.25, 0x42948000, on its default 0"
}

/// Item2 48169 worn with a random-stat word. Its slot is not checked by `gear`, so any
/// bag index will do.
fn one_rolled(random_stats random_stats: Int) -> List(HeldItem) {
  [
    HeldItem(
      ..item_builder.held_item(),
      item2_id: Item2Id(fixture_tables.root("Item2", 48_169)),
      location: 0,
      bag_index: 10,
      words: store.ItemWords(..store.plain_words, random_stats:),
    ),
  ]
}

/// Item2 48169 with the word 0x0100000000030201 gives properties 34, 47 and 32 their picked
/// shares, and its own Assault Rating (`item_property`'s test of the same word,
/// 0x14040e6d0). `bases` lists each at UnitProperty2's defaultValue, 0, plus the item's
/// value, and 35 at the item's own 180 (0x43340000).
pub fn a_worn_rolled_item_adds_its_rolled_ratings_to_the_bases_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let worn =
    gear.of_items(
      tables:,
      level: 1,
      items: one_rolled(random_stats: 0x0100000000030201),
    )
  assert worn.unread == [] as "the item is read in full with its word"
  let assert Ok(bases) =
    gear.bases(tables:, gear: worn, level: 1, focus_pool: 0.0)
    as "CreatureLevel has row 1"
  let bits_of = fn(property_id) {
    list.key_find(bases, UnitProperty2Id(property_id))
    |> result.map(float32.to_bits)
  }
  assert bits_of(34) == Ok(0x42960001)
    as "property 34 at its default 0 and 0.3 of the budget"
  assert bits_of(47) == Ok(0x42480000)
    as "property 47 at its default 0 and 0.2 of the budget"
  assert bits_of(32) == Ok(0x42fa0000)
    as "property 32 at its default 0 and 0.5 of the budget"
  assert bits_of(35) == Ok(0x43340000) as "property 35 is the item's own 180"
}

/// A word whose choice for an entry the client refuses (0x14040e6d0 fails the whole build with
/// 0x70) leaves the item worn and giving none of its instance properties, not even its
/// innate Assault Rating: it is listed unread, with one warning.
pub fn a_worn_item_with_a_refused_roll_is_worn_and_gives_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let worn =
    gear.of_items(
      tables:,
      level: 1,
      items: one_rolled(random_stats: 0x0100000000000201),
    )
  let nothing =
    ItemProperties(
      base_health: 0.0,
      assault_rating: 0.0,
      support_rating: 0.0,
      armor: 0.0,
      shield: None,
      budget: dict.new(),
    )
  assert worn.properties == nothing
    as "the refused build gives no property, not even 35"
  assert worn.unread
    == [
      #(
        Item2Id(48_169),
        item_property.RandomStatsRefused(
          item2_id: 48_169,
          random_stats: 0x0100000000000201,
          entry: 2,
        ),
      ),
    ]
    as "it is listed unread, naming the entry whose byte is 0"
  assert gear.warnings(gear: worn, known: None)
    == [
      "the worn item 48169 gives no properties: the item 48169 has the random-stat word 72057594037928449, whose choice for entry 2 is 0 or past its group's rows, which the client refuses",
    ]
    as "one warning names the item and the word"
}

/// Item2 11671 (boots) has ItemBudget 3 (one share of 1.0) and ItemStat 12, which names
/// property 5, BaseFocusPool (valuePerPoint 1.5). The base pool is the class's content
/// row, 1000 for a healer, which `bases` adds to property 5's default 0 and what the worn
/// items give (`0x14040db30`: a budget property is its default plus the worn sum), so
/// taking the item off returns the base and the pool is not counted twice. A class with
/// no Focus pool, which the caller gives 0, has the item's value alone.
pub fn a_worn_items_focus_pool_adds_to_the_classes_base_and_returns_on_unequip_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The boots' value: one budget share of 1.0 at power level 8, 7.5 + 0.35 x 8 = 10.3
  // points (GameFormula 1028), x the feet's slot modifier 0.75 x property 5's valuePerPoint
  // 1.5 = 11.5875; the client works in 32-bit floats, so a value is taken within 0.0001.
  let item_value = 11.5875
  let pool_of = fn(focus_pool, items) {
    let worn = gear.of_items(tables:, level: 1, items:)
    assert worn.unread == [] as "the boots are read in full"
    let assert Ok(bases) =
      gear.bases(tables:, gear: worn, level: 1, focus_pool:)
      as "CreatureLevel has row 1"
    list.key_find(bases, UnitProperty2Id(5))
  }
  let worn = one_item(item2_id: 11_671, location: 0, bag_index: 5)
  let in_bag = one_item(item2_id: 11_671, location: 1, bag_index: 5)
  // Name, the pool the class gives, the items held, property 5's base.
  [
    #("a Medic with no gear", 1000.0, [], 1000.0),
    #("a Medic wearing the boots", 1000.0, worn, 1000.0 +. item_value),
    #("the boots in the bag", 1000.0, in_bag, 1000.0),
    #("a Warrior wearing them", 0.0, worn, item_value),
    #("a Warrior with no gear", 0.0, [], 0.0),
  ]
  |> list.each(fn(row) {
    let #(name, focus_pool, items, base) = row
    let assert Ok(held) = pool_of(focus_pool, items) as "property 5 is listed"
    assert close(value: held, to: base)
      as {
        name
        <> ": property 5 is the class's pool, plus the worn items' budget on UnitProperty2 5's default 0"
      }
  })
}

/// `ItemSpecial.spell4IdOnEquip` of an item's special: Item2 91747 and 85762 name ItemSpecial
/// 9402, whose equip spell is Spell4 82325 and whose use spell is none; Item2 12631 names
/// ItemSpecial 4463, whose only spell is the use spell 42389.
pub fn a_worn_item_that_names_an_equip_spell_gives_it_and_an_item_in_a_bag_or_with_none_gives_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Name, the items held as Item2 id, location and bag index, the equip spells given.
  [
    #("a worn item that names one", [#(91_747, 0, 15)], [
      EquipSpell(82_325, Item2Id(91_747)),
    ]),
    #("the same item in a bag", [#(91_747, 1, 0)], []),
    #("an item whose special names only a use spell", [#(12_631, 0, 5)], []),
    #(
      "the item worn beside one that names none",
      [#(12_631, 0, 5), #(91_747, 0, 15)],
      [EquipSpell(82_325, Item2Id(91_747))],
    ),
  ]
  |> list.each(fn(row) {
    let #(name, items, spells) = row
    let worn =
      gear.of_items(
        tables:,
        level: 1,
        items: worn_item_support.held_items(items:),
      )
    assert worn.equip_spells == spells
      as { name <> ": ItemSpecial.spell4IdOnEquip of the worn item's special" }
  })
}

/// Item2 91747 and 85762 both name the equip spell 82325 and both are Item2Type 53 (ItemSlot 43, the worn shield slot 15),
/// so the real data never wears them together; the test wears one twice to see its spell listed
/// once, and both to see each listed with its own item, as two standing casts. Every one of the
/// 19 roots several items name sits in one slot, which is why no rule is needed beyond dropping
/// an exact repeat. The order half is a guard: `of_items` sorts the
/// worn items by bag index, so the list follows the worn order and the half passes without
/// the list's own sort; Item2 11671 (boots, bag index 5) is edited to name ItemSpecial 9264,
/// whose equip spell is 82021, since no two slotted rows of the fixture name different
/// equip spells.
pub fn the_list_drops_an_exact_repeat_and_keeps_the_worn_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let twice =
    worn_item_support.held_items(items: [#(91_747, 0, 15), #(91_747, 0, 16)])
  let worn =
    gear.of_items(tables: fixture_tables.shared(), level: 1, items: twice)
  assert worn.equip_spells == [EquipSpell(82_325, Item2Id(91_747))]
    as "the same item worn twice lists its spell once"
  let both =
    worn_item_support.held_items(items: [#(91_747, 0, 15), #(85_762, 0, 16)])
  let worn =
    gear.of_items(tables: fixture_tables.shared(), level: 1, items: both)
  assert worn.equip_spells
    == [
      EquipSpell(82_325, Item2Id(91_747)),
      EquipSpell(82_325, Item2Id(85_762)),
    ]
    as "two worn items naming one spell list it with each item, since each item's level is its own"
  fixture_tables.changed(
    table: "Item2",
    id: 11_671,
    with: [#("itemSpecialId00", Integer(9264))],
    body: fn(tables) {
      let reversed =
        worn_item_support.held_items(items: [#(91_747, 0, 15), #(11_671, 0, 5)])
      let worn = gear.of_items(tables:, level: 1, items: reversed)
      assert worn.equip_spells
        == [
          EquipSpell(82_021, Item2Id(11_671)),
          EquipSpell(82_325, Item2Id(91_747)),
        ]
        as "the list follows the worn order, the bag index, whatever order the items are held in"
    },
  )
}

/// The bases of the gear of the Warrior's Novice set, or of no gear, at `level`.
fn bases_of(
  worn worn: Bool,
  level level: Int,
) -> List(#(id.UnitProperty2Id, Float)) {
  let tables = fixture_tables.shared()
  let items = case worn {
    True -> held_at(set: warrior_167(), location: 0)
    False -> []
  }
  let assert Ok(bases) =
    gear.bases(
      tables:,
      gear: gear.of_items(tables:, level:, items:),
      level:,
      focus_pool: 0.0,
    )
    as "the fixture holds CreatureLevel rows 1 to 101"
  bases
}

/// The 27 base combat properties of `bases`, as (id, 32-bit word) in the order listed.
fn combat_words(
  bases bases: List(#(id.UnitProperty2Id, Float)),
) -> List(#(Int, Int)) {
  let ids = list.map(properties_support.base_combat_rows, fn(row) { row.0 })
  list.filter_map(bases, fn(base) {
    case list.contains(ids, { base.0 }.value) {
      True -> Ok(#({ base.0 }.value, float32.to_bits(base.1)))
      False -> Error(Nil)
    }
  })
}

pub fn no_base_combat_property_is_a_gear_budget_property_or_one_the_gear_sets_itself_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let bases = bases_of(worn: True, level: 1)
  let ids = list.map(bases, fn(base) { { base.0 }.value })
  assert list.length(list.unique(ids)) == list.length(ids)
    as "each property is listed once, so none of the 27 is also one the gear sets (7, 35, 36, 41, 42, 175, 176, 178) or a budget property"
  list.each(properties_support.base_combat_rows, fn(row) {
    assert list.contains(ids, row.0) as "every base combat property is listed"
    let assert Ok(unit_property) =
      unit_property2.get(tables:, id: UnitProperty2Id(row.0))
      as "UnitProperty2 has the row"
    assert unit_property.value_per_point == 0.0
      as "a property worth nothing per point is no item budget property"
  })
}

pub fn a_players_base_combat_properties_are_the_same_at_every_level_and_with_any_gear_test() -> Nil {
  use <- owned_test.run(10_000)
  let expected =
    list.map(properties_support.base_combat_rows, fn(row) {
      #(row.0, float32.to_bits(row.1))
    })
  qcheck.given(
    qcheck.tuple2(qcheck.bounded_int(from: 1, to: 50), qcheck.bool()),
    fn(drawn) {
      let #(level, worn) = drawn
      assert combat_words(bases: bases_of(worn:, level:)) == expected
        as "CreatureLevel row 101's columns and the two guessed multi-hit bases, whatever the level and the worn items (`0x1404585c0`)"
    },
  )
}

pub fn the_entry_lists_only_the_base_combat_properties_that_differ_from_their_default_test() -> Nil {
  use <- owned_test.run(10_000)
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: character_support.character(number: 1),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
    |> player_unit.with_gear(
      replacing: [],
      item_visuals: [],
      bases: bases_of(worn: True, level: 1),
      defaults: properties_support.defaults(),
      shield: None,
    )
  let ids = list.map(properties_support.base_combat_rows, fn(row) { row.0 })
  let listed =
    list.filter(unit.tail.properties, fn(property) {
      list.contains(ids, property.property_id)
    })
  assert listed
    == [
      UnitProperty(
        property_id: 101,
        base: float32.to_bits(0.05),
        value: float32.to_bits(0.05),
      ),
      UnitProperty(
        property_id: 102,
        base: float32.to_bits(0.05),
        value: float32.to_bits(0.05),
      ),
      UnitProperty(
        property_id: 112,
        base: float32.to_bits(0.3),
        value: float32.to_bits(0.3),
      ),
      UnitProperty(
        property_id: 154,
        base: float32.to_bits(0.05),
        value: float32.to_bits(0.05),
      ),
    ]
    as "only 101, 102, 112 and 154 differ from UnitProperty2's defaults (0.0); 165 is 1.0 as its default is, and the 22 others are 0.0"
}

pub fn every_base_combat_property_but_the_multi_hits_is_the_last_creature_level_rows_value_at_its_id_less_100_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let assert Ok(bases) = gear.player_combat_bases(tables:)
    as "the fixture holds CreatureLevel row 101"
  assert list.map(bases, fn(base) { { base.0 }.value })
    == list.map(properties_support.base_combat_rows, fn(row) { row.0 })
    as "the 27 ids, in id order"
  let assert Ok(last) =
    creature_level.get(
      tables:,
      id: id.CreatureLevelId(unit_properties.high_property_creature_level),
    )
    as "the fixture holds the rows 1 to 101"
  let columns = creature_columns.level_values(row: last)
  // The two multi-hit bases (112 and 154) are guesses, not the row's columns, which hold 0.
  let #(guessed, from_row) =
    list.partition(properties_support.base_combat_rows, fn(row) {
      list.contains([112, 154], row.0)
    })
  assert list.map(guessed, fn(row) {
      let assert Ok(column) = columns |> list.drop(row.0 - 100) |> list.first
        as "row 101 holds the columns 0 to 99"
      #(row.0, column, list.key_find(bases, UnitProperty2Id(row.0)))
    })
    == [#(112, 0.0, Ok(0.3)), #(154, 0.0, Ok(0.05))]
  list.each(from_row, fn(row) {
    let #(property, expected) = row
    let assert Ok(base) = list.key_find(bases, UnitProperty2Id(property))
      as "every id of the 27 has a base"
    assert float32.to_bits(base) == float32.to_bits(expected)
      as {
        "UnitProperty2 "
        <> int.to_string(property)
        <> " is CreatureLevel row 101's column "
        <> int.to_string(property - 100)
        <> ", "
        <> float.to_string(expected)
      }
    let assert Ok(column) = columns |> list.drop(property - 100) |> list.first
      as "row 101 holds the columns 0 to 99"
    assert float32.to_bits(column) == float32.to_bits(base)
      as "the same word as the creature path reads (`0x1404585c0`)"
    let assert Ok(row) =
      unit_property2.get(tables:, id: UnitProperty2Id(property))
      as "UnitProperty2 has the row"
    assert int.bitwise_and(row.flags, 1) == 0
      as "the client reads CreatureLevel for a creature's property only when flags bit 0 is clear (`0x1404585c0`)"
  })
}

/// The Medic's maximum health at `level` in a Novice set (Medic, Exile), as the player's
/// life reads it.
fn medics_health_at(level level: Int) -> Result(Int, gear.HealthError) {
  let tables = fixture_tables.shared()
  let assert Ok(set) =
    list.find(novice_tables.sets(), fn(set) {
      set.class_id == 4 && set.faction_id == 167
    })
    as "the Novice sets hold a Medic of faction 167"
  gear.max_health(
    tables:,
    gear: gear.of_items(tables:, level:, items: held_at(set:, location: 0)),
    level:,
  )
}

pub fn a_level_3_medics_health_is_the_clients_table_value_test() -> Nil {
  use <- owned_test.run(60_000)
  // CreatureLevel row 3 holds unitPropertyValue07 (Health) 342.0863; the Novice Medic set
  // adds Base Health 600 (`0x14040e3d0`), so the client's maximum is 342.0863 + 600 =
  // 942.0863, whole 942. (Level 1: 135.97 + 600 = 736, which `gear_test` already holds.)
  let assert Ok(row) =
    creature_level.get(
      tables: fixture_tables.shared(),
      id: id.CreatureLevelId(3),
    )
    as "CreatureLevel has row 3"
  assert close(value: row.unit_property_value07, to: 342.0863)
    as "the table's level 3 Health"
  assert medics_health_at(level: 3) == Ok(942)
    as "the Medic's level 3 maximum health is the table's 342 plus the set's 600"
}

/// Item2 6411 is armor of power level 99, so it holds 119 points, and Item2 13272 is a weapon
/// of power level 10, so it holds 30 (`0x1403b5400`); each names an equip spell through its
/// special. A broken item, one with no point left, gives nothing while it stays worn: it keeps
/// its look and stays the weapon, and it is not listed as unread.
pub fn a_broken_item_gives_no_stats_or_equip_spell_and_keeps_its_look_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held = fn(armor_lost: Int, weapon_lost: Int) {
    worn_item_support.held_items(items: [#(6411, 0, 0), #(13_272, 0, 16)])
    |> list.zip([armor_lost, weapon_lost])
    |> list.map(fn(pair) {
      let #(item, durability_lost) = pair
      HeldItem(..item, words: store.ItemWords(..item.words, durability_lost:))
    })
  }
  let whole = gear.of_items(tables:, level: 1, items: held(0, 0))
  let bare = gear.of_items(tables:, level: 1, items: [])
  let nearly = gear.of_items(tables:, level: 1, items: held(118, 29))
  let broken = gear.of_items(tables:, level: 1, items: held(119, 30))
  assert whole.properties != bare.properties && whole.equip_spells != []
    as "the two items give properties and equip spells while whole"
  assert nearly == whole as "one point left gives everything"
  assert broken.properties == bare.properties
    as "a broken item gives no properties"
  assert broken.equip_spells == [] as "a broken item gives no equip spell"
  assert broken.visuals == whole.visuals as "a broken item keeps its look"
  assert broken.weapon == Some(Item2Id(13_272))
    as "a broken weapon stays the weapon"
  assert broken.unread == [] as "broken is not an item the reader refuses"
}

/// A costume changes what is drawn and nothing else: the properties, the weapon and the equip
/// spells stay the worn items'. 69754 is a level 50 chest and 81348 a weapon of another class.
pub fn a_costume_changes_no_stat_and_no_weapon_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let items = held_at(set: warrior_167(), location: 0)
  let worn = gear.of_items(tables:, items:, level: 1)
  let dressed =
    gear.of_dressed(
      tables:,
      items:,
      level: 1,
      costume: Some(
        HeldCostume(
          index: 0,
          shown_slots: 0x7F,
          pieces: [
            69_754,
            0,
            0,
            0,
            0,
            0,
            81_348,
          ],
          dyes: [0, 0, 0, 0, 0, 0, 0],
        ),
      ),
    )
  assert dressed.visuals != worn.visuals as "the costume is drawn"
  assert Gear(..dressed, visuals: worn.visuals) == worn
    as "and nothing but what is drawn differs"
}
