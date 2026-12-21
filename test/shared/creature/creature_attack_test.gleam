//// The shared check of a creature's spell (`genesis_prime/shared/creature/creature_attack`
//// `loadable`), on the client's committed rows. Expected values come from these places.
//// - The creature formula reads parameter types 0 to 5, 10 to 13, and the struck unit's 7 and 15
////   (`damage.creature_unread`): `0x140566d40` sums parameter x stat for types 1 to 5, 11, 12 and
////   13 of a creature as of a player, and `0x140565600`'s creature path calls it; `0x140566ad0`
////   reads types 7 and 15 from the struck unit.
//// - Spell4 34361 (an Asura auto-attack) has damage rows 185278 (parameter types 1 and 12,
////   caster prerequisite 30526: difficulty at most 6) and 185298 (parameter types 2 and 12,
////   30527: difficulty at least 7) (`table_rows -- Spell4Effects spellId=34361` and
////   `Prerequisite 30526 30527`), so a creature of difficulty 4 strikes with the first
////   and one of difficulty 7 with the second.
//// - The client reads a damage multiplier, dataBits00, as a 32-bit float; a NaN or an
////   infinity has no value (`float32.of_column`).
//// - A target conditions row refuses a target only through the states its ccStateMask names:
////   `CheckSpellCCConditions` (`0x1403b2c40`) tests a state where the mask has its bit and
////   returns 0 otherwise (`table_rows -- Spell4CCConditions`).

import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_cc_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/creature/creature_attack.{
  FormulaNotRead, MultiplierNotFinite, NoTargetConditionsRow,
  TargetStatesNotRead,
}
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/set
import support/client_tables
import support/fixture_tables
import support/planted_table.{Float, Integer}
import support/whole_data
import tools/owned_test
import unitest

pub fn a_creatures_formula_reads_every_stat_the_client_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
    == Ok(Nil)
    as "Spell4 2764 at difficulty 4 (row 185022, Technology) is read"
  assert creature_attack.loadable(tables:, spell4_id: 2605, difficulty: 3)
    == Ok(Nil)
    as "Spell4 2605 at difficulty 3 (row 185020, Dexterity) is read"
  assert creature_attack.loadable(tables:, spell4_id: 34_361, difficulty: 7)
    == Ok(Nil)
    as "Spell4 34361 at difficulty 7 (row 185298, type 2) is read"
  assert creature_attack.loadable(tables:, spell4_id: 6651, difficulty: 2)
    == Ok(Nil)
    as "Spell4 6651 at difficulty 2 (row 185104, type 2) is read"
  let effect_ids = fn(spell4_id, difficulty) {
    let assert Ok(rows) =
      creature_attack.formulas(tables:, spell4_id:, difficulty:)
      as "the spell's damage rows are read"
    list.map(rows, fn(row) { { row.0 }.id })
  }
  assert effect_ids(34_361, 4) == [185_278]
    && effect_ids(34_361, 7) == [185_298]
    as "34361 takes row 185278 at difficulty 4 and 185298 at difficulty 7"
  // Synthetic: Spell4Effects 185022's first parameter moved to Magic (4), Wisdom (5) and
  // Stamina (11), which 0x140566d40 sums for a creature caster as for a player.
  list.each([4, 5, 11], fn(kind) {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 185_022,
      with: [#("parameterType00", Integer(kind))],
    )
    assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
      == Ok(Nil)
      as {
        "a row reading parameter type " <> int.to_string(kind) <> " is read"
      }
  })
  // Synthetic: type 8 is the caster's maximum health, a vital the creature's formula does
  // not read (0x140566ad0 reads a vital from the unit's state).
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_022,
    with: [#("parameterType00", Integer(8))],
  )
  assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
    == Error(FormulaNotRead(spell4_effects_id: 185_022, parameter_kind: 8))
    as "a vital kind of the caster is refused, with its row"
}

pub fn a_caster_vital_weapon_or_passed_in_parameter_is_still_refused_naming_its_type_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 185022's first parameter (value 0.3) moved to each type the creature
  // formula leaves unread. The client's reader (0x140566ad0) reads 8, 14 and 16 of the caster for
  // any caster, and 6, 9 and 18 by rules the server has not read for a creature, so each refusal
  // is the server's stated gap, and names the row and the type.
  list.each([6, 9, 8, 14, 16, 18], fn(kind) {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 185_022,
      with: [#("parameterType00", Integer(kind))],
    )
    assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
      == Error(FormulaNotRead(spell4_effects_id: 185_022, parameter_kind: kind))
      as {
        "a row reading parameter type "
        <> int.to_string(kind)
        <> " is refused naming its row and its type"
      }
  })
  // The two target vitals the blow waits for are the boundary: read, not refused.
  list.each([7, 15], fn(kind) {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 185_022,
      with: [#("parameterType00", Integer(kind))],
    )
    assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
      == Ok(Nil)
      as {
        "a row reading parameter type "
        <> int.to_string(kind)
        <> " (a vital of the target) is read"
      }
  })
}

pub fn loadable_names_an_unread_formula_for_the_creatures_difficulty_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 34361's rows read types 1 and 12 (difficulty at most 6) and 2 and 12 (at least 7):
  // both are read, so the refusal is a planted caster vital kind (8) in one row, and the other
  // difficulty's row is unchanged.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_298,
    with: [#("parameterType00", Integer(8))],
  )
  assert creature_attack.loadable(tables:, spell4_id: 34_361, difficulty: 4)
    == Ok(Nil)
    as "difficulty 4 takes row 185278, which is unchanged"
  assert creature_attack.loadable(tables:, spell4_id: 34_361, difficulty: 7)
    == Error(FormulaNotRead(spell4_effects_id: 185_298, parameter_kind: 8))
    as "difficulty 7 takes row 185298, which reads a vital kind of the caster: the same spell, another difficulty"
}

pub fn loadable_names_a_multiplier_that_is_not_finite_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 184751's dataBits00 is 1065353216, the float 1.0; 2143289344
  // is a NaN.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 184_751,
    with: [#("dataBits00", Integer(2_143_289_344))],
  )
  assert creature_attack.loadable(tables:, spell4_id: 33_251, difficulty: 4)
    == Error(MultiplierNotFinite(
      spell4_effects_id: 184_751,
      bits: 2_143_289_344,
    ))
    as "a multiplier that is not a finite float is refused with the row and its bits"
  assert creature_attack.loadable(tables:, spell4_id: 33_251, difficulty: 7)
    == Ok(Nil)
    as "the other difficulty takes row 184829, which is unchanged"
}

pub fn the_derived_damage_effects_of_every_spell_are_its_type_8_rows_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = spell4_effects.all(tables)
  let spells = set.from_list(list.map(rows, fn(row) { row.spell_id }))
  assert set.size(spells) > 1000
    as "the client's Spell4Effects table has rows of thousands of spells"
  // The client's effect type 8 is Damage (`Spell4Effects.effectType`); the effects of a
  // spell take effect by orderIndex, then by row id.
  let damage_rows =
    rows
    |> list.filter(fn(row) { row.effect_type == 8 })
    |> list.group(fn(row) { row.spell_id })
    |> dict.map_values(fn(_, effects) {
      list.sort(effects, fn(first, second) {
        int.compare(first.order_index, second.order_index)
        |> order.break_tie(int.compare(first.id, second.id))
      })
    })
  // The phase of a row is the plan's (`spell_plan.effects_by_spell`: a channel's phaseFlags 1
  // row names every pulse), so each derived row equals the table's but for its phase_flags.
  list.each(set.to_list(spells), fn(spell4_id) {
    let derived = creature_attack.damage_effects(tables:, spell4_id:)
    let raw = result.unwrap(dict.get(damage_rows, spell4_id), [])
    assert list.map(derived, fn(row) {
        spell4_effects.Spell4Effects(..row, phase_flags: 0)
      })
      == list.map(raw, fn(row) {
        spell4_effects.Spell4Effects(..row, phase_flags: 0)
      })
      as "the derived damage effects of every spell are what filtering the whole table gives, in every column but phase_flags"
  })
  // Discharge 58832 (a channel without spellChannelFlags bit 1) holds damage row 141368 of
  // phaseFlags 1 in the table, which the derived row reads as every pulse.
  assert list.map(
      creature_attack.damage_effects(tables:, spell4_id: 58_832),
      fn(row) { #(row.id, row.phase_flags) },
    )
    == [#(141_368, -1)]
    as "Spell4Effects 141368 (phaseFlags 1 in the table) is read as every pulse"
}

pub fn every_spell_whose_target_row_masks_no_state_passes_the_target_check_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.with_content_tables()
  // The masks as the table holds them, read apart from the check under test.
  let masks =
    spell4_cc_conditions.all(tables)
    |> list.map(fn(row) { #(row.id, row.cc_state_mask) })
    |> dict.from_list
  let sources = spell_plan.sources_of(tables:)
  let spells = spell4.all(tables)
  let naming_a_row =
    list.filter(spells, fn(row) { row.spell4_cc_conditions_id_target != 0 })
  let mask_of = fn(row: spell4.Spell4) {
    let assert Ok(mask) = dict.get(masks, row.spell4_cc_conditions_id_target)
      as {
        "Spell4 "
        <> int.to_string(row.id)
        <> " names a target conditions row the client's table holds"
      }
    mask
  }
  let masking_nothing = list.filter(naming_a_row, fn(row) { mask_of(row) == 0 })
  let masking_states = list.filter(naming_a_row, fn(row) { mask_of(row) != 0 })
  assert masking_nothing != []
    as "the client's Spell4 table has spells whose target row masks no state"
  assert masking_states != []
    as "the client's Spell4 table has spells whose target row masks states"
  // No refusal of any spell names a target row that masks nothing or one the table lacks.
  list.each(spells, fn(row) {
    case creature_attack.special_checked(tables:, sources:, spell4_id: row.id) {
      Error(TargetStatesNotRead(conditions_id:, ..)) -> {
        assert conditions_id == row.spell4_cc_conditions_id_target
          as "the refusal names the row the Spell4 names"
        assert dict.get(masks, conditions_id) |> result.unwrap(or: 0) != 0
          as {
            "Spell4 "
            <> int.to_string(row.id)
            <> " is refused for target conditions row "
            <> int.to_string(conditions_id)
            <> ", which masks no state"
          }
      }
      Error(NoTargetConditionsRow(conditions_id:, ..)) ->
        panic as {
          "Spell4 "
          <> int.to_string(row.id)
          <> " is refused for target conditions row "
          <> int.to_string(conditions_id)
          <> ", which the client's table holds"
        }
      _ -> Nil
    }
  })
  // A spell the earlier checks pass and whose target row masks states is refused naming that
  // row, as the check before the plan reads it.
  let reaching_the_check =
    list.filter(masking_states, fn(row) {
      creature_attack.evaluated(tables:, spell4_id: row.id) == Ok(Nil)
    })
  assert reaching_the_check != []
    as "some spell with a masked target row is one the attack rule evaluates"
  list.each(reaching_the_check, fn(row) {
    assert creature_attack.special_checked(tables:, sources:, spell4_id: row.id)
      == Error(TargetStatesNotRead(
        spell4_id: row.id,
        conditions_id: row.spell4_cc_conditions_id_target,
        mask: mask_of(row),
      ))
      as {
        "Spell4 "
        <> int.to_string(row.id)
        <> " with a masked target row is refused naming it"
      }
  })
}

pub fn a_spell_whose_damage_gives_every_caster_nothing_is_worth_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Spell4 7504 holds one damage row, 13347: Physical, multiplier 1.0, base 0, no stat, so it
  // is 0 whatever the caster's stats. The creatures of 18917 and 30280 are at difficulty 12
  // and 9 (Creature2 `creature2DifficultyId`).
  assert creature_attack.worth_nothing(tables:, spell4_id: 7504, difficulty: 12)
    as "Spell4 7504 at difficulty 12 is worth 0 to every caster"
  assert creature_attack.worth_nothing(tables:, spell4_id: 7504, difficulty: 9)
    as "Spell4 7504 at difficulty 9 is worth 0 to every caster"
}

pub fn a_spell_that_gives_a_caster_something_is_not_worth_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // 2764: row 185030 at difficulty 12 is Technology 0.8 + Assault Power 0.8; 44267: row 101888,
  // 2.0 + 2.0; 22659 and 22660 hit for Dexterity + Assault Power.
  list.each([2764, 44_267, 22_659, 22_660], fn(spell4_id) {
    assert !creature_attack.worth_nothing(tables:, spell4_id:, difficulty: 12)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " at difficulty 12 gives a caster something"
      }
  })
  assert creature_attack.worth_nothing(tables:, spell4_id: 7504, difficulty: 12)
    != creature_attack.worth_nothing(tables:, spell4_id: 2764, difficulty: 12)
    as "the rule tells the spell worth 0 from the rifle's attack"
}

pub fn a_spell_is_worth_nothing_only_when_every_applying_effect_gives_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 2764 holds row 185022 (caster prerequisite 30526: difficulty at most 6) and row
  // 185030 (30527: difficulty at least 7), each Technology and Assault Power.
  let nothing = [
    #("parameterValue00", Float(0.0)),
    #("parameterValue01", Float(0.0)),
  ]
  // The row of difficulty 7 or more gives nothing: a creature of difficulty 12 is worth 0 even
  // though the other row, gated to difficulty 6 or less, still has a value.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_030,
    with: nothing,
  )
  assert creature_attack.worth_nothing(tables:, spell4_id: 2764, difficulty: 12)
    as "the one applying row at difficulty 12 gives nothing; the valued row of another difficulty does not count"
  assert !creature_attack.worth_nothing(tables:, spell4_id: 2764, difficulty: 4)
    as "at difficulty 4 the valued row 185022 applies"
  // Row 185022 made unconditional, so both rows apply at difficulty 12: one valued row among
  // a zero one is something, and two zero rows are nothing.
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 185_030, nothing),
    #("Spell4Effects", 185_022, [#("prerequisiteIdCasterApply", Integer(0))]),
  ])
  assert !creature_attack.worth_nothing(
    tables:,
    spell4_id: 2764,
    difficulty: 12,
  )
    as "a valued applying row among a zero one is worth something"
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 185_030, nothing),
    #("Spell4Effects", 185_022, [
      #("prerequisiteIdCasterApply", Integer(0)),
      ..nothing
    ]),
  ])
  assert creature_attack.worth_nothing(tables:, spell4_id: 2764, difficulty: 12)
    as "every applying row of zero is worth nothing"
}

pub fn a_spell_with_no_applying_damage_effect_or_an_unreadable_one_is_not_worth_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Synthetic: Spell4Effects 185030 made a non-damage effect (type 9), so a creature of
  // difficulty 12 has no applying damage row of Spell4 2764.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_030,
    with: [#("effectType", Integer(9))],
  )
  assert creature_attack.formulas(tables:, spell4_id: 2764, difficulty: 12)
    == Ok([])
    as "no damage row applies"
  assert !creature_attack.worth_nothing(
    tables:,
    spell4_id: 2764,
    difficulty: 12,
  )
    as "a spell with no applying damage effect is not worth nothing"
  // Synthetic: row 185030's first parameter (value 0.8) a caster vital kind (8) the creature formula
  // does not read: the row is unreadable and stays `loadable`'s refusal. A parameter with value
  // 0 is not read, so the value stays.
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 185_030, [#("parameterType00", Integer(8))]),
  ])
  assert !creature_attack.worth_nothing(
    tables:,
    spell4_id: 2764,
    difficulty: 12,
  )
    as "an unreadable formula is not worth nothing"
  assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 12)
    == Error(FormulaNotRead(spell4_effects_id: 185_030, parameter_kind: 8))
    as "the load still refuses the unreadable row"
}
