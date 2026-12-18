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
////   type 47 stay refused, as a target gate the caster's check cannot read for a struck
////   unit (`TargetPrerequisiteReadsStruckUnit` under 12): the creature does not check a gate
////   that holds type 47.
//// - `LuaUnitIsDead` `0x1406535f0` reads the same word for any unit, so a struck player's
////   gate is decided from the player's own alive flag (`PlayerState.alive`).

import genesis_prime/shared/quest/prerequisite.{Fails, Passes, Subject}
import genesis_prime/shared/spell/spell_plan.{Always, GatedOnCaster}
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
  let #(holds_47, aimed_at_the_caster) =
    behind
    |> list.filter(fn(found) {
      found.1
      == Error(spell_plan.TargetPrerequisiteReadsStruckUnit(
        spell4_id: found.0.spell_id,
        effect_id: found.0.id,
        prerequisite_type: 12,
      ))
    })
    |> list.partition(fn(found) {
      support.reaches(
        tables:,
        type_id: 47,
        row_id: { found.0 }.prerequisite_id_target_apply,
      )
    })
  assert list.map(holds_47, fn(found) { found.0.id })
    == [105_266, 131_524, 173_896, 204_593]
    as "the 4 rows whose gate also holds type 47 stay refused: the creature does not check it"
  // A press has the caster itself as its primary target, so no creature checks the gate of a row
  // aimed at the primary target (`PastTheCaster`).
  assert list.map(aimed_at_the_caster, fn(found) { found.0.id })
    == [42_095, 42_709, 42_713, 42_715, 42_729, 99_378]
    as "the 6 rows aimed at the primary target in a press, or at the caster too, have no creature to check the gate"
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
  // Spell4 45273 holds other rows (105270 is behind a type 40 gate), so the one row is read.
  let assert Ok(spell_plan.Applied(spell_plan.ReadEffects(effects: [planned]))) =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: spell_tables.effect_row_in(tables:, id: 105_266),
    )
    as "a row behind a target gate of type 12 alone plans"
  let assert spell_plan.LastingEffect(lasting:) = planned.kind
    as "the row is a lasting row"
  assert lasting.condition == Always
    as "its condition holds none of the gate: the creature the strike reaches checks it"
  let assert Ok(gate) = support.from_tables(tables:, row: 18_863)
    as "Prerequisite 18863 loads"
  assert prerequisite.checked_by_creature(prerequisite: gate)
    as "a creature checks a gate of type 12 alone from its own state"
  // The client's Prerequisite 18863 as it is: type 47 and type 12.
  let client = fixture_tables.shared()
  assert spell_plan.read_row(
      tables: client,
      sources: spell_plan.sources_of(client),
      place: spell_tables.pressed,
      effect: spell_tables.effect_row_in(tables: client, id: 105_266),
    )
    == Error(spell_plan.TargetPrerequisiteReadsStruckUnit(
      spell4_id: 45_273,
      effect_id: 105_266,
      prerequisite_type: 12,
    ))
    as "the same gate beside type 47 stays refused: the creature does not check it"
}

pub fn a_death_state_gate_on_a_struck_player_is_accepted_test() -> Nil {
  use <- owned_test.run(5000)
  let gate = support.single(id: 1, condition: #(12, 1, 0, 0))
  assert prerequisite.unread_on_a_player(prerequisite: gate) == []
    as "the caster's picture of a player holds its alive flag, so a gate of type 12 is read"
  let unread_by_the_picture =
    support.single(id: 2, condition: #(15, 1, 0, 42_007))
  assert prerequisite.unread_on_a_player(prerequisite: unread_by_the_picture)
    == [15]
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
