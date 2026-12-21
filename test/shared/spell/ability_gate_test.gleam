//// The abilities a class holds from level 16 only while an AMP is picked
//// (`genesis_prime/shared/spell/ability_book`, `genesis_prime/shared/item/loadout`). Expected
//// values come from these places:
//// - `SpellLevel.prerequisiteId`, `Prerequisite.prerequisiteTypeId.227` (evaluator `0x14049d760`
////   into `0x1403cdf50`): 18 Prerequisite rows hold one condition of type 227 with comparison 1,
////   each asking one AMP of the class of the SpellLevel row it gates, a level 16 ability of that
////   class (`table_rows -- SpellLevel 634 1114 932 1101 1159 1057`).
//// - The client's own check of an ability asks the SpellLevel rows against the unit's level
////   (`0x1403bb040`), so a gated ability is in the bag from level 16.
//// - The six rows below, one of each playable class (SpellLevel, AMP, Spell4, Spell4Base):
////   Medic 634, 643, 42892, 27080; Engineer 1114, 424, 38036, 22652; Warrior 932, 40, 36227,
////   21806; Spellslinger 1101, 196, 38905, 23274; Stalker 1159, 937, 38973, 23337; Esper 1057,
////   940, 36200, 21779.
//// - The AMP of a gated ability is a Spell4 the class's spell plans may leave out: the book holds
////   the ability whatever its plan, as for every other ability (`spell_plan.unplanned`).

import character/ability/limited_action_set_support
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{
  type EldanAugmentationId, type Spell4BaseId, EldanAugmentationId, Spell4BaseId,
  Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell_level
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book.{Gate}
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import shared/spell/ability_book_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// One gated ability: its class, its AMP and its Spell4Base.
type Gated {
  Gated(class_id: Int, amp: Int, base: Int)
}

/// One gated ability of each playable class.
const gated_of_each_class = [
  Gated(class_id: 4, amp: 643, base: 27_080),
  Gated(class_id: 2, amp: 424, base: 22_652),
  Gated(class_id: 1, amp: 40, base: 21_806),
  Gated(class_id: 7, amp: 196, base: 23_274),
  Gated(class_id: 5, amp: 937, base: 23_337),
  Gated(class_id: 3, amp: 940, base: 21_779),
]

/// The level a gated ability is gained at.
const gate_level = 16

fn amp_of(gated gated: Gated) -> EldanAugmentationId {
  EldanAugmentationId(gated.amp)
}

fn base_of(gated gated: Gated) -> Spell4BaseId {
  Spell4BaseId(gated.base)
}

pub fn every_type_227_row_names_an_amp_that_gates_a_class_spell_level_row_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let rows =
    list.filter(prerequisite_table.all(tables), fn(row) {
      prerequisite.amps_asked_for(row:) != []
    })
  assert list.length(rows) == 18
    as "the client's table holds 18 Prerequisite rows with a type 227 condition"
  list.each(rows, fn(row) {
    let assert [amp] = prerequisite.amps_asked_for(row:)
      as "each row asks one AMP"
    assert list.map(prerequisite.kept_conditions(row:), fn(condition) {
        #(condition.0, condition.1)
      })
      == [#(227, 1)]
      as "each row's one condition is type 227 with comparison 1"
    let assert Ok(augmentation) =
      eldan_augmentation.get(tables:, id: EldanAugmentationId(amp))
      as "the AMP is a row of the table"
    let assert [level_row] =
      list.filter(spell_level.all(tables), fn(level_row) {
        level_row.prerequisite_id == row.id
      })
      as "each row gates exactly one SpellLevel row"
    assert level_row.class_id == augmentation.class_id
      as "the gated row is of the AMP's own class"
    assert level_row.character_level == gate_level
    let assert Ok(spell) =
      spell4.get(tables:, id: Spell4Id(level_row.spell4_id))
      as "the gated row's spell is a row of the table"
    let held =
      ability_book_support.loadout_of(tables:, class_id: level_row.class_id)
    assert list.contains(
      held.later,
      loadout.Unlock(
        level: gate_level,
        base: Spell4BaseId(spell.spell4_base_id_base_spell),
        gate: Some(EldanAugmentationId(amp)),
      ),
    )
      as "the class's loadout holds the ability at level 16, gated by the AMP"
  })
}

pub fn a_gated_ability_is_available_exactly_while_its_amp_is_in_the_saved_list_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  list.each(gated_of_each_class, fn(gated) {
    let loadout =
      ability_book_support.loadout_of(tables:, class_id: gated.class_id)
    let book =
      ability_book.book(tables:, loadout:, level: 50, house_item: False)
    let gates = ability_book.gates(loadout:, level: 50)
    let why = "class " <> list_class(gated)
    assert list.contains(
      gates,
      Gate(base: base_of(gated:), amp: amp_of(gated:)),
    )
      as { why <> ": the class's gates hold the ability with its AMP" }
    assert list.contains(book, base_of(gated:))
      as {
        why <> ": the bag holds the ability whether or not the AMP is picked"
      }
    assert !list.contains(
      ability_book.available(book:, gates:, amps: []),
      base_of(gated:),
    )
      as { why <> ": with no AMP the ability is not available" }
    assert list.contains(
      ability_book.available(book:, gates:, amps: [amp_of(gated:)]),
      base_of(gated:),
    )
      as { why <> ": with its AMP the ability is available" }
    assert !list.contains(
      ability_book.available(book:, gates:, amps: [
        EldanAugmentationId(gated.amp + 1),
      ]),
      base_of(gated:),
    )
      as { why <> ": another AMP does not make it available" }
    assert ability_book.locked(gates:, amps: [])
      |> list.contains(base_of(gated:))
      as { why <> ": with no AMP the ability is locked" }
    assert !list.contains(
      ability_book.locked(gates:, amps: [amp_of(gated:)]),
      base_of(gated:),
    )
      as { why <> ": with its AMP the ability is not locked" }
  })
}

pub fn a_gated_ability_is_not_available_below_level_16_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  list.each(gated_of_each_class, fn(gated) {
    let loadout =
      ability_book_support.loadout_of(tables:, class_id: gated.class_id)
    list.each(
      limited_action_set_support.levels(from: 1, to: gate_level - 1),
      fn(level) {
        let book =
          ability_book.book(tables:, loadout:, level:, house_item: False)
        let gates = ability_book.gates(loadout:, level:)
        assert !list.contains(book, base_of(gated:))
          as "below level 16 the bag does not hold the ability"
        assert !list.contains(
          gates,
          Gate(base: base_of(gated:), amp: amp_of(gated:)),
        )
          as "below level 16 the ability is no gate"
        assert !list.contains(
          ability_book.available(book:, gates:, amps: [amp_of(gated:)]),
          base_of(gated:),
        )
          as "the AMP does not give the ability before its level"
      },
    )
    assert list.contains(
      ability_book.gates(loadout:, level: gate_level),
      Gate(base: base_of(gated:), amp: amp_of(gated:)),
    )
      as "at level 16 the ability is a gate"
  })
}

pub fn the_bag_indexes_do_not_change_when_an_amp_is_picked_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  list.each(gated_of_each_class, fn(gated) {
    let loadout =
      ability_book_support.loadout_of(tables:, class_id: gated.class_id)
    let bag_at = fn(level) {
      ability_book.bag(loadout:, level:, house_item: False)
    }
    let index_in = fn(bag) {
      list.index_map(bag, fn(base, index) { #(base, index) })
      |> list.find(fn(entry) { entry.0 == base_of(gated:) })
      |> result.map(fn(entry) { entry.1 })
    }
    let before = ability_book.size(loadout:, level: 15, house_item: False)
    let assert Ok(index) = index_in(bag_at(gate_level))
      as "the bag at level 16 holds the gated ability"
    assert index >= before
      as "the ability is gained at level 16, after the bag of level 15"
    assert list.take(bag_at(gate_level), before) == bag_at(15)
      as "the bag of level 16 starts with the bag of level 15"
    assert index_in(bag_at(50)) == Ok(index)
      as "the ability keeps its bag index as the level rises"
    let book =
      ability_book.book(tables:, loadout:, level: 50, house_item: False)
    let gates = ability_book.gates(loadout:, level: 50)
    assert ability_book.available(
        book:,
        gates:,
        amps: list.map(gates, fn(gate) { gate.amp }),
      )
      == book
      as "with every AMP picked the book is the bag's book, in the same order"
    assert ability_book.available(book:, gates:, amps: [])
      == list.filter(book, fn(base) {
        !list.contains(ability_book.locked(gates:, amps: []), base)
      })
      as "the unavailable abilities leave the others in their order"
  })
}

fn list_class(gated gated: Gated) -> String {
  case gated.class_id {
    1 -> "Warrior"
    2 -> "Engineer"
    3 -> "Esper"
    4 -> "Medic"
    5 -> "Stalker"
    _ -> "Spellslinger"
  }
}

/// The SpellLevel rows an AMP gates, read straight from the Prerequisite rows whose one
/// condition is type 227 with comparison 1: each with the AMP it asks.
fn gated_rows(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  let gating =
    list.filter_map(prerequisite_table.all(tables), fn(row) {
      case prerequisite.gating_amp(row:) {
        Some(amp) -> Ok(#(row.id, amp.value))
        _ -> Error(Nil)
      }
    })
  list.filter_map(spell_level.all(tables), fn(row) {
    list.key_find(gating, row.prerequisite_id)
    |> result.map(fn(amp) { #(row.spell4_id, amp) })
  })
}

pub fn every_gated_ability_is_planned_or_listed_unplanned_with_its_error_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let gated = gated_rows(tables:)
  assert list.length(gated) == 18
    as "18 SpellLevel rows are gated by an AMP, 3 for each of the 6 classes"
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  let plans = spell_plan.plans_with_later(tables:)
  list.each(gated, fn(entry) {
    let #(spell4_id, amp) = entry
    let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
      as "the gated row's spell is a row of the table"
    let planned =
      result.is_ok(spell_plan.in_plans(
        plans:,
        base: Spell4BaseId(spell.spell4_base_id_base_spell),
      ))
    let listed = list.filter(left_out, fn(one) { one.spell4_id == spell4_id })
    let named =
      "Spell4 "
      <> int.to_string(spell4_id)
      <> " gated by AMP "
      <> int.to_string(amp)
    assert planned != { listed != [] }
      as {
        named <> " is planned or listed unplanned, never both and never neither"
      }
    list.each(listed, fn(one) {
      assert spell_plan.describe(error: one.error) != ""
        as { named <> " is listed with the sentence that says why" }
    })
  })
}

pub fn a_spell_level_row_that_names_a_missing_prerequisite_fails_the_load_naming_both_ids_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(missing) = fixture_tables.next_id(table: "Prerequisite")
    as "the Prerequisite table has rows"
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "SpellLevel",
      id: 1101,
      with: [#("prerequisiteId", Integer(missing))],
    )
    as "the committed rows hold SpellLevel 1101"
  let assert Error(error) = fixture_tables.load(rows:)
    as "a SpellLevel row whose Prerequisite row is missing is a load that fails, not an ability that is not gated"
  let reason = table_store.describe(error)
  assert string.contains(reason, "SpellLevel")
    && string.contains(reason, "1101")
    && string.contains(reason, "Prerequisite")
    && string.contains(reason, int.to_string(missing))
    as {
      "the failure names the SpellLevel id and the missing Prerequisite id: "
      <> reason
    }
}

pub fn a_gate_that_is_not_one_condition_of_type_227_with_comparison_1_is_in_neither_the_roots_nor_the_bag_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = fixture_tables.shared()
  let assert Ok(row) =
    list.find(prerequisite_table.all(shared), fn(row) {
      prerequisite.gating_amp(row:) == Some(EldanAugmentationId(937))
    })
    as "AMP 937 gates a SpellLevel row, and its augment spell is that ability"
  use tables <- fixture_tables.changed(table: "Prerequisite", id: row.id, with: [
    #("prerequisiteComparisonId0", Integer(2)),
  ])
  let assert Ok(roots) = amp_spec.roots(tables:)
  assert !list.any(roots.abilities, fn(one) {
    one.id == EldanAugmentationId(937)
  })
    as "a type 227 condition with comparison 2 does not make AMP 937 the unlock of an ability"
  let held = ability_book_support.loadout_of(tables:, class_id: 5)
  assert !list.any(ability_book.gates(loadout: held, level: 50), fn(gate) {
    gate.amp == EldanAugmentationId(937)
  })
    as "and the class's bag does not gate on it"
}
