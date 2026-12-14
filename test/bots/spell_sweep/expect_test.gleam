//// What the sweep expects of each ability, from the client's raw rows alone. Every figure a
//// test names was read from the client's own tables (`Spell4`, `Spell4TargetMechanics`,
//// `Spell4Effects`), never from the spell plan.

import bots/sitting_bot/ability.{type Choice, Choice, Known}
import bots/spell_sweep/expect.{type Expected, NoTierOneRow}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/target_mechanic
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

/// The classes the sweep seats: the client's Class ids of Warrior, Engineer, Esper, Medic,
/// Stalker and Spellslinger.
const classes = [1, 2, 3, 4, 5, 7]

/// The faction the sweep's expectations are made at: the Dominion.
const faction = 166

fn known(tables tables: table_store.Tables) -> ability.Known {
  let assert Ok(names) = ability.spell_names_in(tables:)
    as "the client's language file is extracted on this machine"
  Known(tables:, language: names.language)
}

fn expected_of_class(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> List(Expected) {
  let choices =
    ability.class_choices(known: known(tables:), class_id:, faction_id: faction)
  let assert Ok(rows) = expect.of_choices(tables:, choices:)
    as "every ability of the class has a tier-1 row and a target mechanic"
  rows
}

fn the_ability(
  tables tables: table_store.Tables,
  class_id class_id: Int,
  base base: Int,
) -> Expected {
  let assert Ok(found) =
    list.find(expected_of_class(tables:, class_id:), fn(row) {
      row.spell4_base_id == base
    })
    as "the class's bag holds the base"
  found
}

/// The tier-1 row of a Spell4Base, read straight from the client's rows.
fn raw_row(tables tables: table_store.Tables, base base: Int) -> spell4.Spell4 {
  let assert [row] =
    list.filter(spell4.all(tables), fn(row) {
      row.spell4_base_id_base_spell == base && row.tier_index == 1
    })
    as "one Spell4 row of tier 1 holds the base"
  row
}

/// Class 3's base 19030 (Spell4 32820) has Spell4.castTime 1250 and class 1's base 35468
/// has 500, both read from the client's rows; every ability of every class carries its raw
/// row's cast time.
pub fn expect_cast_time_from_raw_row_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let esper = the_ability(tables:, class_id: 3, base: 19_030)
  assert esper.spell4_id == 32_820
    as "Spell4 32820 is the tier-1 row of base 19030"
  assert esper.cast_time_ms == 1250
    as "Spell4.castTime of 32820 is 1250 (the client's row)"
  let warrior = the_ability(tables:, class_id: 1, base: 35_468)
  assert warrior.cast_time_ms == 500
    as "Spell4.castTime of base 35468's tier-1 row is 500 (the client's row)"
  // Every ability of every class carries the raw row's cast time, as the client reads it.
  list.each(classes, fn(class_id) {
    list.each(expected_of_class(tables:, class_id:), fn(row) {
      assert row.cast_time_ms
        == raw_row(tables:, base: row.spell4_base_id).cast_time
        as "the expected cast time is Spell4.castTime of the tier-1 row"
    })
  })
}

/// The cooldown is Spell4.spellCoolDown of the tier-1 row. Class 3's base 19033 (Spell4
/// 32823) holds 45000 ms and class 7's base 16454 (Spell4 30006) 35000 ms; the cooldown a
/// group names (SpellCoolDown.cooldownTime) is never what the expectation holds, so each
/// ability that names a cooldown group is read from the Spell4 row too.
pub fn expect_cooldown_from_raw_row_not_plan_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert the_ability(tables:, class_id: 3, base: 19_033).cooldown_ms == 45_000
    as "Spell4.spellCoolDown of 32823 is 45000"
  assert the_ability(tables:, class_id: 7, base: 16_454).cooldown_ms == 35_000
    as "Spell4.spellCoolDown of 30006 is 35000"
  let in_a_group = fn(row: spell4.Spell4) {
    row.spell_cool_down_id00 != 0
    || row.spell_cool_down_id01 != 0
    || row.spell_cool_down_id02 != 0
  }
  let named =
    list.fold(classes, 0, fn(count, class_id) {
      list.fold(expected_of_class(tables:, class_id:), count, fn(count, row) {
        let raw = raw_row(tables:, base: row.spell4_base_id)
        assert row.cooldown_ms == raw.spell_cool_down
          as "the expected cooldown is Spell4.spellCoolDown of the tier-1 row"
        case in_a_group(raw) {
          True -> count + 1
          False -> count
        }
      })
    })
  assert named > 0
    as "some ability names a cooldown group, so the group's figure could have been taken in place of the row's"
}

/// Targeted for targetType 1, 3, 5 and 8, the caster for 0, 2, 6 and 7, and the ground for 4
/// (the client sends 0x9b for it); each ability's kind is the Spell4TargetMechanics row its
/// Spell4Base names.
pub fn expect_target_need_from_target_mechanic_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert list.map([0, 1, 2, 3, 4, 5, 6, 7, 8], fn(target_type) {
      target_mechanic.kind_of(target_type:)
    })
    == [
      target_mechanic.Caster,
      target_mechanic.Targeted,
      target_mechanic.Caster,
      target_mechanic.Targeted,
      target_mechanic.Ground,
      target_mechanic.Targeted,
      target_mechanic.Caster,
      target_mechanic.Caster,
      target_mechanic.Targeted,
    ]
    as "the client's picker (0x14055bdc0): targeted 1, 3, 5, 8; caster 0, 2, 6, 7; ground 4 (0x9b, 0x14039a040)"
  let all =
    list.flat_map(classes, fn(class_id) {
      expected_of_class(tables:, class_id:)
    })
  let targeted =
    list.filter(all, fn(row) { row.kind == target_mechanic.Targeted })
    |> list.map(fn(row) { #(row.class_id, row.spell4_base_id) })
  assert list.sort(targeted, by: fn(a, b) { int.compare(a.1, b.1) })
    == [#(7, 16_454), #(3, 19_030), #(3, 19_031), #(3, 19_033)]
    as "the targetType of the Spell4TargetMechanics row is 1, 3, 5 or 8 for these four abilities and no other of the 168"
  let ground =
    list.filter(all, fn(row) { row.kind == target_mechanic.Ground })
    |> list.map(fn(row) { row.spell4_base_id })
  assert list.sort(ground, by: int.compare) == [23_236, 23_481]
    as "targetType 4 is held by Spell4Base 23236 (class 5) and 23481 (class 7), both later abilities"
}

/// Each ability's effect types are the effectType of the Spell4Effects rows whose spellId is
/// its tier-1 Spell4, in row order: class 1's Spell4 58591 holds types 4 and 8 and
/// Spell4 32078 holds none of 4.
pub fn expect_effect_types_from_raw_rows_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let kick = the_ability(tables:, class_id: 1, base: 38_017)
  assert kick.spell4_id == 58_591
    as "Spell4 58591 is the tier-1 row of base 38017"
  assert kick.effect_types == [4, 8]
    as "Spell4Effects rows of spell 58591 have effectType 4 and 8"
  list.each(classes, fn(class_id) {
    list.each(expected_of_class(tables:, class_id:), fn(row) {
      let raw =
        list.filter(spell4_effects.all(tables), fn(effect) {
          effect.spell_id == row.spell4_id
        })
        |> list.sort(by: fn(a, b) { int.compare(a.id, b.id) })
        |> list.map(fn(effect) { effect.effect_type })
      assert list.sort(row.effect_types, by: int.compare)
        == list.sort(raw, by: int.compare)
        as "the expected effect types are the effectType of the Spell4Effects rows of the spell"
    })
  })
}

/// A class's bag at level 50 holds 28 abilities and the Recall item, 29 slots; at level 1 it
/// holds 5 (the level-1 abilities, the innate and the Recall item). Each class of 1, 2, 3, 4,
/// 5 and 7 is counted.
pub fn expect_bag_count_per_class_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(classes, fn(class_id) {
    let abilities = expected_of_class(tables:, class_id:)
    assert list.length(abilities) == 28
      as "28 abilities for the class (the level-1 abilities, the innate, and the later unlocks)"
    assert expect.bag_slots(abilities:, level: 50) == 29
      as "28 abilities and the Recall item at level 50"
    assert expect.bag_slots(abilities:, level: 1) == 5
      as "the level-1 abilities, the innate and the Recall item at level 1"
  })
}

/// A Spell4Base with no tier-1 Spell4 row (the client's bases 3, 17, 18, 33 and 268 have
/// none) fails the load.
pub fn expect_missing_tier_one_row_fails_load_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let choice: Choice =
    Choice(class_id: 1, level: 1, spell4_base_id: 3, name: "no tier one")
  assert expect.of_choices(tables:, choices: [choice])
    == Error(NoTierOneRow(spell4_base_id: 3))
    as "Spell4Base 3 has no Spell4 row of tier 1, so the load fails naming it"
}
