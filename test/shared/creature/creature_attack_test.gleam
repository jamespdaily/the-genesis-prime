//// The shared check of a creature's spell (`genesis_prime/shared/creature/creature_attack`
//// `loadable`), on the client's committed rows. Expected values come from these places.
//// - The creature formula reads parameter types 0 to 5, 10 to 13 (`damage.creature_unread`):
////   `0x140566d40` sums parameter x stat for types 1 to 5, 11, 12 and 13 of a creature as of a
////   player, and `0x140565600`'s creature path calls it.
//// - Spell4 34361 (an Asura auto-attack) has damage rows 185278 (parameter types 1 and 12,
////   caster prerequisite 30526: difficulty at most 6) and 185298 (parameter types 2 and 12,
////   30527: difficulty at least 7) (`table_rows -- Spell4Effects spellId=34361` and
////   `Prerequisite 30526 30527`), so a creature of difficulty 4 strikes with the first
////   and one of difficulty 7 with the second.
//// - The client reads a damage multiplier, dataBits00, as a 32-bit float; a NaN or an
////   infinity has no value (`float32.of_column`).

import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/creature/creature_attack.{
  FormulaNotRead, MultiplierNotFinite,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/set
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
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
  // Synthetic: type 7 is the target's maximum health, a vital the creature's formula does
  // not read (0x140566ad0 reads a vital from the unit's state).
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_022,
    with: [#("parameterType00", Integer(7))],
  )
  assert creature_attack.loadable(tables:, spell4_id: 2764, difficulty: 4)
    == Error(FormulaNotRead(spell4_effects_id: 185_022, parameter_kind: 7))
    as "a vital kind is still refused, with its row"
}

pub fn loadable_names_an_unread_formula_for_the_creatures_difficulty_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 34361's rows read types 1 and 12 (difficulty at most 6) and 2 and 12 (at least 7):
  // both are read now, so the refusal is a planted vital kind in one row, and the other
  // difficulty's row is unchanged.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 185_298,
    with: [#("parameterType00", Integer(7))],
  )
  assert creature_attack.loadable(tables:, spell4_id: 34_361, difficulty: 4)
    == Ok(Nil)
    as "difficulty 4 takes row 185278, which is unchanged"
  assert creature_attack.loadable(tables:, spell4_id: 34_361, difficulty: 7)
    == Error(FormulaNotRead(spell4_effects_id: 185_298, parameter_kind: 7))
    as "difficulty 7 takes row 185298, which now reads a vital kind: the same spell, another difficulty"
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
  use <- owned_test.run(120_000)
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
