//// The rows behind an apply prerequisite that holds a type 12 condition (the unit's death
//// state, `Prerequisite.prerequisiteTypeId.12`, `0x1404a2100` case 12). Expected values come
//// from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetApply`: a row lands
////   only where its prerequisite passes, so a row whose prerequisite the server cannot read
////   fails the load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 18863 3286`, `--
////   Spell4Effects 105266 99347`): Prerequisite 18863 is the target apply of row 105266
////   (Spell4 45273, effectType 81, targetFlags 4): a condition of type 47 (comparison 1,
////   value 15408) and one of type 12 (comparison 1); Prerequisite 3286 is the caster apply of
////   CCStateSet row 99347 (Spell4 43131), kept in the fixture.
//// - The whole table, in the nightly sweep: of the rows refused under type 12 before the
////   server read it, those that hold no other unread type load, and the rows that also hold
////   type 47 are refused under 47.
//// - `LuaUnitIsDead` `0x1406535f0` reads the same word for any unit, so a struck player's
////   gate is decided from the player's own alive flag (`PlayerState.alive`).

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/quest/prerequisite.{Fails, Passes, Subject}
import genesis_prime/shared/spell/spell_plan.{GatedOnCaster, GatedOnTarget}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn rows_behind_death_state_plan_without_the_not_read_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Every row whose caster apply or target apply is, or nests, a row with a type 12 condition.
  let behind =
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      support.reaches(
        tables:,
        type_id: 12,
        row_id: effect.prerequisite_id_caster_apply,
      )
      || support.reaches(
        tables:,
        type_id: 12,
        row_id: effect.prerequisite_id_target_apply,
      )
    })
  list.each(behind, fn(found) {
    let #(effect, reading) = found
    assert case reading {
      Error(spell_plan.ApplyPrerequisiteNotRead(prerequisite_type: 12, ..)) ->
        False
      _ -> True
    }
      as {
        "Spell4Effects "
        <> int.to_string(effect.id)
        <> " plans without the not-read refusal under type 12"
      }
  })
  let refused_under_47 =
    list.filter(behind, fn(found) {
      case found.1 {
        Error(spell_plan.TargetPrerequisiteReadsStruckUnit(
          prerequisite_type: 47,
          ..,
        )) -> True
        _ -> False
      }
    })
  assert list.length(refused_under_47) == 4
    as "4 rows that also hold type 47 are refused under 47, not under 12"
}

pub fn a_death_state_gate_alone_on_a_struck_creature_is_checked_by_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 18863, the target gate of row 105266 (Spell4 45273), which holds
  // a condition of type 47 and one of type 12, made two conditions of type 12 (comparison 1,
  // value 0): a gate of type 12 alone.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 18_863, with: [
    #("prerequisiteTypeId0", planted_table.Integer(12)),
    #("prerequisiteComparisonId0", planted_table.Integer(1)),
    #("value0", planted_table.Integer(0)),
  ])
  let assert Ok(spell) = spell_tables.planned_alone(tables:, spell4_id: 45_273)
    as "a row behind a target gate of type 12 alone plans"
  let assert Ok(row) =
    list.find(
      spell_plan.payloads(spell:, as_kind: spell_plan.as_lasting),
      fn(row) { row.effect_id == Spell4EffectsId(105_266) },
    )
  let assert GatedOnTarget(prerequisite: gate) = row.condition
    as "the row keeps its target apply gate"
  assert prerequisite.checked_by_creature(prerequisite: gate)
    as "the creature it strikes checks the gate"
  // The client's Prerequisite 18863 as it is: type 47 and type 12.
  let assert Error(error) =
    spell_tables.planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 45_273,
    )
    as "a row behind type 47 past the caster is refused"
  assert error
    == spell_plan.TargetPrerequisiteReadsStruckUnit(
      spell4_id: 45_273,
      effect_id: 105_266,
      prerequisite_type: 47,
    )
    as "the refusal names 47 and not 12"
}

pub fn a_death_state_gate_on_a_struck_player_is_accepted_test() -> Nil {
  use <- owned_test.run(5000)
  let gate = support.single(id: 1, condition: #(12, 1, 0, 0))
  assert prerequisite.unread_on_a_player(prerequisite: gate) == []
    as "the caster's picture of a player holds its alive flag, so a gate of type 12 is read"
  let beside_47 = support.single(id: 2, condition: #(47, 1, 0, 15_408))
  assert prerequisite.unread_on_a_player(prerequisite: beside_47) == [47]
    as "a type the picture does not hold stays named"
}

pub fn a_caster_death_state_gate_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 3286, the caster gate of CCStateSet row 99347 (Spell4 43131), made
  // a condition of type 12 (comparison 1, value 1: the caster must be dead).
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 3286, with: [
    #("prerequisiteTypeId0", planted_table.Integer(12)),
    #("prerequisiteComparisonId0", planted_table.Integer(1)),
    #("objectId0", planted_table.Integer(0)),
    #("value0", planted_table.Integer(1)),
  ])
  let control =
    spell_tables.control_in(tables:, spell4_id: 43_131, effect_id: 99_347)
  let assert GatedOnCaster(gates: [gate]) = control.condition
    as "Spell4Effects.99347 is behind one caster apply prerequisite only"
  let caster_with = fn(dead) {
    Subject(..support.holding(held: [], second_unit: None), dead:)
  }
  assert prerequisite.check(
      prerequisite: gate,
      subject: caster_with(Some(True)),
    )
    == Passes
    as "a dead caster passes a gate of value 1"
  assert prerequisite.check(
      prerequisite: gate,
      subject: caster_with(Some(False)),
    )
    == Fails
    as "a living caster fails a gate of value 1"
}
