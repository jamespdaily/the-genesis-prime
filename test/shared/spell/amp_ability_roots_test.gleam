//// The AMPs a type 227 Prerequisite condition names, which gate a class ability
//// (`genesis_prime/shared/spell/amp_spec` `roots`, `genesis_prime/shared/spell/spell_plan`
//// `amp_plans` and `unplanned_amps`, `tools/coverage/standing_root`). Expected values come from
//// these places:
//// - 18 Prerequisite rows hold a type 227 condition, naming the AMPs 643, 708, 675, 424, 520,
////   552, 40, 66, 98, 196, 470, 254, 937, 938, 939, 940, 941 and 942 (`table_rows --
////   Prerequisite 24286 24294 24295 24296 24297 24298 24539 24564 24580 24725 24726 24727
////   24735 24736 24737 24739 24740 24741`).
//// - For the AMPs 937, 938, 939, 941 and 942 the `spell4IdAugment` column holds the Spell4 of
////   the gated ability itself: 38973, 39642, 39497, 33366 and 33272, an active spell with a
////   recharge, so the AMP puts no lasting spell on the player (`table_rows -- SpellLevel 1159
////   1174 984 1065 1071`, `EldanAugmentation 937 938 939 941 942`). The other 13 hold a
////   different spell.

import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{EldanAugmentationId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell_level
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import support/fixture_tables
import tools/coverage/standing_root
import tools/owned_test

/// The AMPs whose augment spell is the gated ability itself.
const own_ability_amps = [937, 938, 939, 941, 942]

/// The Spell4 of those AMPs, in the same order.
const own_ability_spells = [38_973, 39_642, 39_497, 33_366, 33_272]

/// The words of the reason the 18 AMPs were left out for.
const removed_reason = "unlocks a class ability"

/// The AMP and the Spell4 its augment column holds, for each AMP a type 227 condition names.
fn gating_amps(tables tables: store.Tables) -> List(#(Int, Int)) {
  prerequisite_table.all(tables)
  |> list.flat_map(fn(row) { prerequisite.amps_asked_for(row:) })
  |> list.map(fn(amp) {
    let assert Ok(row) =
      eldan_augmentation.get(tables:, id: EldanAugmentationId(amp))
      as "a type 227 condition names a row of the AMP table"
    #(amp, row.spell4_id_augment)
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// Whether the AMP's augment spell is the spell of the SpellLevel row its Prerequisite gates.
fn augment_is_the_ability(
  tables tables: store.Tables,
  amp amp: Int,
  spell4_id spell4_id: Int,
) -> Bool {
  list.any(prerequisite_table.all(tables), fn(row) {
    list.contains(prerequisite.amps_asked_for(row:), amp)
    && list.any(spell_level.all(tables), fn(level_row) {
      level_row.prerequisite_id == row.id && level_row.spell4_id == spell4_id
    })
  })
}

pub fn no_amp_is_left_out_as_unlocking_a_class_ability_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let gating = gating_amps(tables:)
  assert list.length(gating) == 18
    as "a type 227 condition names 18 AMPs, one each"
  let assert Ok(found) = amp_spec.roots(tables:)
  let own_spells =
    list.filter_map(gating, fn(entry) {
      case augment_is_the_ability(tables:, amp: entry.0, spell4_id: entry.1) {
        True -> Ok(entry.1)
        False -> Error(Nil)
      }
    })
  let other_spells =
    list.filter_map(gating, fn(entry) {
      case augment_is_the_ability(tables:, amp: entry.0, spell4_id: entry.1) {
        True -> Error(Nil)
        False -> Ok(entry.1)
      }
    })
  assert list.length(other_spells) == 13
    as "13 of the 18 AMPs name a spell other than the ability they gate"
  assert list.all(other_spells, fn(spell4_id) {
    list.contains(found.spells, spell4_id)
  })
    as "the spell of each of the 13 AMPs with an augment spell of its own is a root, as no AMP is left out for gating an ability"
  assert list.all(own_spells, fn(spell4_id) {
    !list.contains(found.spells, spell4_id)
  })
    as "the ability an AMP's own augment is stays out of the roots: it stands as no AMP spell"
}

pub fn the_five_amps_whose_augment_is_the_ability_have_no_lasting_spell_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let gating = gating_amps(tables:)
  assert list.filter_map(gating, fn(entry) {
      case augment_is_the_ability(tables:, amp: entry.0, spell4_id: entry.1) {
        True -> Ok(entry.0)
        False -> Error(Nil)
      }
    })
    == own_ability_amps
    as "the AMPs whose augment is the gated ability are 937, 938, 939, 941 and 942"
  list.zip(own_ability_amps, own_ability_spells)
  |> list.each(fn(pair) {
    let #(amp, spell4_id) = pair
    let assert Ok(row) =
      eldan_augmentation.get(tables:, id: EldanAugmentationId(amp))
    assert row.spell4_id_augment == spell4_id
      as { "AMP " <> int.to_string(amp) <> " names its ability as its augment" }
    assert !dict.has_key(spell_plan.amp_plans(tables), spell4_id)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is no standing AMP spell: it is an active ability"
      }
    assert !list.any(spell_plan.unplanned_amps(tables), fn(one) {
      one.spell4_id == spell4_id
    })
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is not listed as an AMP spell left out: no AMP spell stands for it"
      }
  })
}

pub fn the_thirteen_amps_with_their_own_augment_spell_are_classified_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let planned = spell_plan.amp_plans(tables)
  let left_out = spell_plan.unplanned_amps(tables)
  let own =
    list.filter(gating_amps(tables:), fn(entry) {
      !augment_is_the_ability(tables:, amp: entry.0, spell4_id: entry.1)
    })
  assert list.length(own) == 13
    as "13 AMPs name a spell other than the ability they gate"
  list.each(own, fn(entry) {
    let #(amp, spell4_id) = entry
    let named =
      "AMP " <> int.to_string(amp) <> ", Spell4 " <> int.to_string(spell4_id)
    case dict.has_key(planned, spell4_id) {
      True -> Nil
      False -> {
        let assert Ok(one) =
          list.find(left_out, fn(one) { one.spell4_id == spell4_id })
          as { named <> " is planned or listed with a plan error" }
        assert !string.contains(
          spell_plan.describe(error: one.error),
          removed_reason,
        )
          as { named <> " is not listed as unlocking a class ability" }
      }
    }
  })
}

pub fn the_coverage_standing_line_no_longer_lists_unlocking_amps_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let report = standing_root.measure_amps(tables:)
  assert list.all(report.left_out, fn(entry) {
    !string.contains(entry.1, removed_reason)
  })
    as "no AMP spell is left out as unlocking a class ability"
  assert !string.contains(standing_root.render(report:), removed_reason)
    as "the printed line of the AMPs does not name the reason"
  assert !string.contains(standing_root.report_of(tables:), removed_reason)
    as "the whole measure does not name the reason"
}
