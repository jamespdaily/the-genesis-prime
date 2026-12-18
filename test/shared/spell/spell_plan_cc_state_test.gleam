//// The rows behind an apply prerequisite that holds a type 56 or 77 condition (the unit's
//// crowd-control states, `Prerequisite.prerequisiteTypeId.56` and `.77`, `0x1404a2100` cases 56
//// and 77). Expected values come from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetApply`: a row lands
////   only where its prerequisite passes, so a row whose prerequisite the server cannot read
////   fails the load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 18863 3286`, `--
////   Spell4Effects 105266 99347`): Prerequisite 18863 is the target apply of row 105266
////   (Spell4 45273, effectType 81, targetFlags 4): a condition of type 47 (comparison 1,
////   value 15408) and one of type 12 (comparison 1); Prerequisite 3286 is the caster apply of
////   CCStateSet row 99347 (Spell4 43131). The tests below change their conditions to type 56
////   (comparison 1 passes a state held).
//// - The whole table, in the nightly sweep: of the 80 rows with type 56 in an apply column
////   (nested rows followed) 34 were refused as not read before the server read the type, and
////   2 stay refused as `ControlPersistenceNotRead` (effect ids 99734 and 100955, spells 43539
////   and 43962: a CCStateSet aimed past the caster behind a persistence gate, refused whatever
////   the type says); the 11 rows of spell 42375 hold type 77.
//// - A creature or a player a struck row reaches holds its crowd-control states in the
////   caster's picture (`Caster.creatures_held`, `PlayerState.held`), a press at a creature holds
////   them too, and the caster's own come from the casts it holds (`Caster.restrictions`), so
////   each producer of a gate holds the table the client's evaluator reads.

import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/spell/spell_plan.{
  Always, GatedOnCaster, GatedOnTarget,
}
import gleam/list
import gleam/option.{None}
import gleam/result
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn rows_behind_cc_state_plan_without_the_not_read_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let behind = fn(type_id) {
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      support.reaches(
        tables:,
        type_id:,
        row_id: effect.prerequisite_id_caster_apply,
      )
      || support.reaches(
        tables:,
        type_id:,
        row_id: effect.prerequisite_id_target_apply,
      )
    })
  }
  let with_56 = behind(56)
  assert list.length(with_56) == 80
    as "80 effect rows hold type 56 in an apply column, nested rows followed"
  let refused =
    list.filter_map(with_56, fn(found) {
      case found.1 {
        Error(refusal) -> Ok(#({ found.0 }.id, refusal))
        Ok(_) -> Error(Nil)
      }
    })
  assert list.map(refused, fn(one) { one.0 }) == [99_734, 100_955]
    as "only the two CCStateSet rows behind a persistence gate stay refused"
  assert list.all(refused, fn(one) {
    case one.1 {
      spell_plan.ControlPersistenceNotRead(..) -> True
      _ -> False
    }
  })
    as "and for the persistence gate, whatever type 56 says"
  let with_77 = behind(77)
  assert list.length(with_77) == 11
    as "11 effect rows hold type 77 in an apply column"
  assert list.all(with_77, fn(found) {
    { found.0 }.spell_id == 42_375 && result.is_ok(found.1)
  })
    as "they are the rows of spell 42375 and plan"
}

pub fn a_cc_state_gate_alone_on_a_struck_unit_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 18863, the target gate of row 105266 (Spell4 45273), made two
  // conditions of type 56 (comparison 1, value 6, objectId 0): a gate of type 56 alone.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 18_863, with: [
    #("prerequisiteTypeId0", planted_table.Integer(56)),
    #("prerequisiteTypeId1", planted_table.Integer(56)),
    #("prerequisiteComparisonId0", planted_table.Integer(1)),
    #("prerequisiteComparisonId1", planted_table.Integer(1)),
    #("objectId0", planted_table.Integer(0)),
    #("objectId1", planted_table.Integer(0)),
    #("value0", planted_table.Integer(6)),
    #("value1", planted_table.Integer(6)),
  ])
  let assert Ok(spell_plan.Applied(spell_plan.ReadEffects(effects: [planned]))) =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: spell_tables.effect_row_in(tables:, id: 105_266),
    )
    as "a row behind a target gate of type 56 alone plans"
  let assert spell_plan.LastingEffect(lasting:) = planned.kind
    as "the row is a lasting row"
  assert lasting.condition == Always
    as "its condition holds none of the gate: the creature the strike reaches checks it"
  let assert Ok(gate) = support.from_tables(tables:, row: 18_863)
    as "Prerequisite 18863 loads"
  assert prerequisite.checked_by_creature(prerequisite: gate)
    as "a creature checks a gate of type 56 alone from the states it holds"
  assert prerequisite.unread_on_a_struck_unit(prerequisite: gate) == []
    as "a struck unit the caster's picture shows holds its states: the gate is read"
  assert prerequisite.unread_on_a_player(prerequisite: gate) == []
    as "a player the picture shows holds its states too"
}

pub fn a_cc_state_gate_beside_type_47_plans_as_never_passing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 18863 holds type 47 (comparison 1, value 15408) and, as the
  // client has it, a second condition; the second is made type 56 (comparison 1, value 6). Type 47
  // is decoded as a server gate that no unit passes, so the row is gated, not refused.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 18_863, with: [
    #("prerequisiteTypeId1", planted_table.Integer(56)),
    #("prerequisiteComparisonId1", planted_table.Integer(1)),
    #("objectId1", planted_table.Integer(0)),
    #("value1", planted_table.Integer(6)),
  ])
  let assert Ok(spell_plan.Applied(spell_plan.ReadEffects(effects: [planned]))) =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: spell_tables.effect_row_in(tables:, id: 105_266),
    )
    as "a row behind a gate of type 47 and type 56 plans"
  let assert spell_plan.LastingEffect(lasting:) = planned.kind
    as "the row is a lasting row"
  let assert GatedOnTarget(prerequisite: gate) = lasting.condition
    as "the cast rule checks the gate for each unit the row reaches"
  let holding_6 =
    prerequisite.with_cc_states(
      subject: support.holding(held: [], second_unit: None),
      cc_states: [6],
    )
  assert prerequisite.check(prerequisite: gate, subject: holding_6) == Fails
    as "a unit that holds state 6 still fails the gate: type 47 never passes"
}

pub fn a_caster_cc_state_gate_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 3286, the caster gate of CCStateSet row 99347 (Spell4 43131), made
  // a condition of type 56 (comparison 1, value 2: the caster must hold Root).
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 3286, with: [
    #("prerequisiteTypeId0", planted_table.Integer(56)),
    #("prerequisiteComparisonId0", planted_table.Integer(1)),
    #("objectId0", planted_table.Integer(0)),
    #("value0", planted_table.Integer(2)),
  ])
  let control =
    spell_tables.control_in(tables:, spell4_id: 43_131, effect_id: 99_347)
  let assert GatedOnCaster(gates: [gate]) = control.condition
    as "Spell4Effects.99347 is behind one caster apply prerequisite only"
  let caster_with = fn(states) {
    prerequisite.with_cc_states(
      subject: support.holding(held: [], second_unit: None),
      cc_states: states,
    )
  }
  assert prerequisite.check(prerequisite: gate, subject: caster_with([2]))
    == Passes
    as "a caster that holds Root passes a gate of value 2"
  assert prerequisite.check(prerequisite: gate, subject: caster_with([]))
    == Fails
    as "a caster that holds nothing fails it"
}
