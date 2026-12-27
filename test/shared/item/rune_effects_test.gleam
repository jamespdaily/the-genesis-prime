//// What a worn item's runes give beside their stats (`genesis_prime/shared/item/rune_effects`,
//// read through `gear`), on the client's rows; the rows of a case that the client does not
//// hold are planted. Expected values come from these places.
//// - Set power counts inside one item: the client lists one entry for each (item, set) and
////   never adds two items (`0x14041b190`; text 739519 "matched together in an item", 739520
////   "they'll stack independently"). Within one item a set rune of one id counts once and a
////   rune that does not fit not at all (`0x14040cba0`, `0x14040c0b0`).
//// - Every bonus whose requiredPower is at most the item's power is active, each on its own
////   (`0x140677330`).
//// - A property bonus has an `offset`, added, or a `scalar`, a factor, never both
////   (`ItemSetBonus`).
//// - A rune's equip spell is its own ItemSpecial's, at the rune's level (`0x14040cba0`).
//// - Several factors on one property multiply: the server's guess (`gear.gaps`).

import genesis_prime/data/table/creature_level
import genesis_prime/data/table/id.{CreatureLevelId, Item2Id, UnitProperty2Id}
import genesis_prime/data/table/loader/store.{RowMissing} as _table_store
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/worn_gear.{EquipSpell, PropertyChange}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/equip_spell
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import root/unit_take_support
import support/fixture_tables
import support/planted_table.{Float, Integer}
import support/rune_set_support as runes
import tools/owned_test
import unit/cast/cast_support

fn of(tables tables, items items: List(HeldItem)) -> gear.Gear {
  gear.of_items(tables:, items:, level: 1)
}

fn set_spell_ids(worn worn: gear.Gear) -> List(Int) {
  list.map(worn.set_spells, fn(spell) { spell.spell4_id })
}

fn close(value: Float, to expected: Float) -> Bool {
  float.loosely_equals(value, expected, tolerating: 0.0001)
}

/// The changes as whole numbers of millionths, so a 32-bit float compares with its decimal.
fn changes(worn worn: gear.Gear) -> List(#(Int, Int, Int)) {
  list.map(worn.set_changes, fn(change) {
    let PropertyChange(property:, offset:, factor:) = change
    #(
      property.value,
      float.round(offset *. 1_000_000.0),
      float.round(factor *. 1_000_000.0),
    )
  })
}

pub fn a_sets_power_is_summed_within_one_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let spells = fn(items) { set_spell_ids(of(tables:, items:)) }
  assert spells([runes.second_chest([runes.set52_a, runes.set52_b])])
    == [85_638]
    as "two runes of a set in one item add their power, 1 and 1"
  assert spells([
      runes.second_chest([runes.set52_a, 0]),
      runes.legs([runes.set52_b, 0]),
    ])
    == []
    as "0x14041b190: the power of one set in two items is never added"
  assert spells([runes.second_chest([runes.set52_a, runes.set52_a])]) == []
    as "a set rune of one id counts once in an item"
  assert spells([
      runes.second_chest([runes.set52_power2, 0]),
      runes.legs([runes.set52_power2, 0]),
    ])
    == [85_638]
    as "two items that each reach the bonus name its spell once"
  fixture_tables.changed(
    table: "Item2",
    id: runes.set52_b,
    with: [#("requiredItemLevel", Integer(999))],
    body: fn(tables) {
      let worn =
        of(tables:, items: [
          runes.second_chest([runes.set52_a, runes.set52_b]),
        ])
      assert worn.set_spells == []
        as "a rune that no longer fits its slot adds nothing"
    },
  )
}

pub fn every_reached_bonus_holds_and_an_unreached_one_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let of_chest = fn(ids) { of(tables:, items: [runes.chest(ids)]) }
  assert set_spell_ids(of_chest([runes.set52_a])) == []
    as "power 1 is below the first bonus's requiredPower 2"
  assert set_spell_ids(of_chest([runes.set52_power2])) == [85_638]
    as "power 2 is at it"
  assert set_spell_ids(of_chest([runes.set52_power2, runes.set52_a]))
    == [85_638, 85_639]
    as "0x140677330: at power 3 every reached bonus is active, not the highest"
  assert set_spell_ids(
      of_chest([runes.set52_power2, runes.set52_a, runes.set52_b]),
    )
    == [85_638, 85_639, 85_640]
  // ItemSetBonus 14: property 7, scalar 1.00175. 24: property 154, offset 0.004.
  assert changes(of_chest([runes.set3_power1])) == []
  assert changes(of_chest([runes.set3_power2])) == [#(7, 0, 1_001_750)]
  assert changes(of_chest([runes.set3_power2, runes.set3_power1]))
    == [#(7, 0, 1_001_750), #(154, 4000, 1_000_000)]
}

pub fn a_rune_gives_its_equip_spell_while_its_item_is_worn_and_unbroken_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let item = runes.chest([runes.spell_rune, runes.set52_a, runes.set52_b, 0, 0])
  let spell = EquipSpell(81_974, Item2Id(runes.spell_rune))
  let worn = of(tables:, items: [item])
  assert worn.rune_spells == [spell] as "the worn chest's rune gives its spell"
  assert set_spell_ids(worn) == [85_638]
  let bagged = of(tables:, items: [HeldItem(..item, location: 1)])
  assert bagged.rune_spells == [] && bagged.set_spells == []
    as "an item in a bag gives nothing"
  let broken =
    of(tables:, items: [
      HeldItem(
        ..item,
        words: ItemWords(
          ..item.words,
          durability_lost: durability.most_of(tables:, item:),
        ),
      ),
    ])
  assert broken.rune_spells == [] && broken.set_spells == []
    as "a broken item gives no rune spell and no set bonus"
  // The chest made a PvP item, whose stats the reader refuses.
  fixture_tables.changed(
    table: "Item2",
    id: 69_754,
    with: [#("flags", Integer(0x8000))],
    body: fn(tables) {
      let refused = of(tables:, items: [item])
      assert refused.unread != [] as "the setup: the item gives no stats"
      assert refused.rune_spells == [] && refused.set_spells == []
        as "an item that gives no stats gives no rune spell and no set bonus"
    },
  )
  fixture_tables.changed(
    table: "Item2",
    id: runes.spell_rune,
    with: [#("requiredItemLevel", Integer(999))],
    body: fn(tables) {
      assert of(tables:, items: [item]).rune_spells == []
        as "a rune that no longer fits gives no spell"
    },
  )
  // The rune's item level is 30 and the chest's 100.
  let plans =
    dict.from_list([#(81_974, cast_support.child(spell4_id: 81_974, base: 1))])
  let #(wanted, _) =
    casting.worn_wanted(gear: worn, tables:, equip_plans: plans)
  let assert [
    cast_state.Standing(from: Some(cast_state.Item(item_level:, ..)), ..),
  ] = wanted
    as "the rune's spell is wanted, pressed from an item"
  assert item_level == 30 as "0x14040cba0: a rune spell's level is the rune's"
}

/// The bonuses of set 3 made each a change of one property, all reached at power 2, and the
/// rune without stats of its own, so that a base differs from the bare item's by its bonuses
/// alone.
fn planted_property_bonuses(body body: fn(_) -> Nil) -> Nil {
  let bonus = fn(id, property, scalar, offset) {
    #("ItemSetBonus", id, [
      #("requiredPower", Integer(2)),
      #("unitProperty2Id", Integer(property)),
      #("scalar", Float(scalar)),
      #("offset", Float(offset)),
    ])
  }
  fixture_tables.changes(
    edits: [
      bonus(14, 7, 1.5, 0.0),
      bonus(24, 42, 2.0, 0.0),
      bonus(39, 5, 1.5, 0.0),
      bonus(62, 107, 0.0, 0.5),
      bonus(77, 127, 0.0, 0.25),
      bonus(20, 35, 0.0, 10.0),
      #("ItemSet", 3, [#("itemSetBonusId05", Integer(20))]),
      #("Item2", runes.set3_power2, [
        #("itemStatId", Integer(0)),
        #("itemBudgetId", Integer(0)),
      ]),
    ],
    body:,
  )
}

pub fn a_sets_property_bonus_moves_the_bases_and_goes_with_the_rune_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- planted_property_bonuses
  let bases = fn(worn) {
    let assert Ok(bases) =
      gear.bases(tables:, gear: worn, level: 1, focus_pool: 1000.0)
      as "CreatureLevel has row 1"
    fn(id) {
      let assert Ok(value) = list.key_find(bases, UnitProperty2Id(id))
        as "the property is among the bases"
      value
    }
  }
  let defaults = unit_properties.defaults(tables:)
  let default = fn(id) {
    let assert Ok(value) = list.key_find(defaults, UnitProperty2Id(id))
      as "UnitProperty2 has the row"
    value
  }
  let two_slots = fn(rune) {
    [runes.second_chest([rune, 0]), runes.legs([rune, 0])]
  }
  let bare = of(tables:, items: two_slots(0))
  let one =
    of(tables:, items: [
      runes.second_chest([runes.set3_power2, 0]),
      runes.legs([0, 0]),
    ])
  let two = of(tables:, items: two_slots(runes.set3_power2))
  let without = bases(bare)
  let with = bases(one)
  let twice = bases(two)
  list.each([107, 127], fn(id) {
    assert without(id) == default(id)
      as "a property no other list holds is at its default with no rune"
  })
  assert without(112) == default(112) && without(137) == default(137)
  assert close(with(107), to: default(107) +. 0.5) as "offset added"
  assert close(with(127), to: default(127) +. 0.25)
  assert close(with(35), to: without(35) +. 10.0)
    as "an offset adds to what the items give"
  assert close(with(42), to: without(42) *. 2.0) as "a factor on armor"
  assert close(with(5), to: without(5) *. 1.5)
    as "a factor on the Focus pool, the class's base with it"
  assert close(twice(107), to: default(107) +. 1.0) as "two items add twice"
  assert close(twice(42), to: without(42) *. 4.0) as "two factors multiply"
  let assert Ok(row) = creature_level.get(tables:, id: CreatureLevelId(1))
    as "CreatureLevel has row 1"
  let health = row.unit_property_value07 +. bare.properties.base_health
  let assert Ok(most) = gear.max_health(tables:, gear: one, level: 1)
    as "CreatureLevel has row 1"
  assert most == float.round(health *. 1.5)
    as "the factor is applied before the one rounding"
  assert with(7) == int.to_float(most)
    as "the maximum at entry equals the base of 7"
  // The factor's rune goes while the player stands at full health.
  let settings = UnitSettings(..unit_take_support.the_unit_settings(), tables:)
  let copied = fn(unit: unit_state.State, worn) {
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
      unit_settings: settings,
    ).0
  }
  let geared = copied(unit_take_support.entered(), one)
  let #(healed, _) =
    player_life.healed(
      life: geared.life,
      vital: effect_kind.Health,
      amount: 100_000,
      properties: geared.properties,
    )
  let full = unit_state.State(..geared, life: healed)
  let full_vitals = player_life.vitals(life: full.life)
  assert full_vitals.health == full_vitals.max_health
    as "the setup: the player stands at full health"
  let after = player_life.vitals(life: copied(full, bare).life)
  assert after.max_health < full_vitals.max_health
    as "the setup: the maximum falls with the factor"
  assert after.health == after.max_health
    as "the current health is capped at the new maximum"
}

pub fn the_spells_of_runes_and_set_bonuses_are_standing_roots_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(roots) = equip_spell.roots(tables: fixture_tables.shared())
    as "the rows are all there"
  assert list.contains(roots, 81_974) as "a rune's special is a root"
  assert list.contains(roots, 85_638) as "a set bonus's spell is a root"
  // Item2.flags 0x4000: a proxy, which is never fitted.
  fixture_tables.changed(
    table: "Item2",
    id: runes.spell_rune,
    with: [#("flags", Integer(0x4000))],
    body: fn(tables) {
      let assert Ok(roots) = equip_spell.roots(tables:)
        as "the rows are all there"
      assert !list.contains(roots, 81_974) as "a proxy rune's spell is no root"
    },
  )
}

pub fn a_set_or_bonus_row_the_tables_lack_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("ItemRuneInstance", 5, "itemSetId", 999_999, "ItemSet"),
      #("ItemSet", 3, "itemSetBonusId00", 999_999, "ItemSetBonus"),
      #("ItemSet", 3, "itemSetBonusId11", 999_999, "ItemSetBonus"),
      #("ItemSetBonus", 14, "spell4Id", 999_999, "Spell4"),
      #("ItemSetBonus", 24, "unitProperty2Id", 999, "UnitProperty2"),
    ],
    fn(row) {
      let #(table, id, column, value, target) = row
      let assert Ok(edited) =
        fixture_tables.change_all(rows: fixture_tables.rows(), edits: [
          #(table, id, [#(column, Integer(value))]),
        ])
        as "the row is there"
      let assert Error(RowMissing(from_table:, to_table:, id: missing, ..)) =
        fixture_tables.load_deriving(rows: edited, derivations: [])
        as { table <> "." <> column <> " names a row the tables lack" }
      assert #(from_table, to_table, missing) == #(table, target, value)
    },
  )
  Nil
}
