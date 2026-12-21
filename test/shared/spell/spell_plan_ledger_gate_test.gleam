//// The rows behind a target apply prerequisite of type 15, 59 or 129, which a creature checks
//// from its ledger of casts (`prerequisite.checked_by_creature`, `spell_plan.StruckGate`).
//// Expected values come from these places.
//// - Ruin's remove (Spell4 38841, row 144869): effectType 80, targetFlags 4, target apply 13148
////   (`table_rows -- Spell4Effects 144869 -- Prerequisite 13148`), kept in the fixture. Each
////   test edits Prerequisite 13148 into the gate it names and, where it says so, the row's
////   targetFlags (2: the primary target, 4: the area).
//// - A creature a strike names holds the casts of every caster on it, so it checks a gate of
////   these types for a row that reaches only the units a strike names (`StruckUnits`); the
////   primary target of a press is no unit a strike names, and a player a heal reaches holds no
////   ledger of the server's, so those rows are refused or keep the caster's own reading.

import genesis_prime/data/table/id.{PrerequisiteId, Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan.{type Condition, type Spell}
import gleam/list
import gleam/string
import shared/quest/prerequisite_support as support
import support/fixture_tables
import support/planted_table
import support/spell_tables
import tools/owned_test

/// Kept edit: Prerequisite 13148 made one condition of this type, comparison, objectId and
/// value.
fn gate_of(
  prerequisite_type prerequisite_type: Int,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> List(#(String, planted_table.Cell)) {
  [
    #("prerequisiteTypeId0", planted_table.Integer(prerequisite_type)),
    #("prerequisiteComparisonId0", planted_table.Integer(comparison)),
    #("objectId0", planted_table.Integer(object_id)),
    #("value0", planted_table.Integer(value)),
  ]
}

/// The gates of the three types, as (type, comparison, objectId, value): a live cast of Fissure
/// (Spell4 41886), at least 2 stacks of it, and a cast of a spell of group 313.
fn the_three_gates() -> List(#(Int, Int, Int, Int)) {
  [#(15, 1, 0, 41_886), #(59, 4, 41_886, 2), #(129, 1, 313, 0)]
}

fn remove_condition(spell spell: Spell, effect_id effect_id: Int) -> Condition {
  let assert Ok(row) =
    list.find(
      spell_plan.payloads(spell:, as_kind: spell_plan.as_remove),
      fn(row) { row.effect_id == Spell4EffectsId(effect_id) },
    )
    as "the plan lists the row among the spell's removes"
  row.condition
}

pub fn a_row_aimed_at_struck_units_with_a_type_15_gate_plans_a_struck_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(the_three_gates(), fn(gate) {
    let #(prerequisite_type, comparison, object_id, value) = gate
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 13_148,
      with: gate_of(prerequisite_type:, comparison:, object_id:, value:),
    )
    let assert Ok(spell) =
      spell_tables.planned_alone(tables:, spell4_id: 38_841)
      as "a remove aimed at the area behind a gate on the casts held on the unit plans"
    assert remove_condition(spell:, effect_id: 144_869) == spell_plan.Always
      as "the cast rule checks no gate of the row: the creature the strike names does"
    let assert [struck] = spell.struck_gates
      as "the spell tells its one gated row's gate to the creatures its strike reaches"
    assert struck.effect_id == Spell4EffectsId(144_869)
    assert prerequisite.id(struck.prerequisite) == PrerequisiteId(13_148)
    assert struck.aim == spell_plan.AimsAtArea
      as "Spell4Effects.144869: targetFlags 4, the area"
  })
}

pub fn a_row_aimed_at_the_primary_target_of_a_press_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 13148 a type 59 gate (a stack count of the spell itself, 38841: at
  // most 1), and remove 144869 aimed by targetFlags 2, the primary target. A press has the
  // caster itself as its primary target, which no strike names.
  use tables <- fixture_tables.changed(
    table: "Prerequisite",
    id: 13_148,
    with: gate_of(
      prerequisite_type: 59,
      comparison: 6,
      object_id: 38_841,
      value: 1,
    ),
  )
  let assert Ok(row) = spell4_effects.get(tables:, id: Spell4EffectsId(144_869))
    as "the client's rows hold Ruin's remove"
  let on_the_primary_target =
    spell4_effects.Spell4Effects(..row, target_flags: 2, flags: 2)
  let in_a_press =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: on_the_primary_target,
    )
  assert in_a_press
    == Error(spell_plan.TargetPrerequisiteReadsStruckUnit(
      spell4_id: 38_841,
      effect_id: 144_869,
      prerequisite_type: 59,
    ))
    as "in a press the row would be checked on no unit, so the load refuses it"
  let assert Error(error) = in_a_press
  assert string.contains(spell_plan.describe(error:), "a unit no strike names")
    as "the refusal names the unit it cannot reach: the primary target of a press"
  let assert Ok(_) =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.started_on_each_struck(
        spell4_id: 1,
        proxy_effect_id: 2,
      ),
      effect: on_the_primary_target,
    )
    as "the same row of a child started on a struck unit is read: its primary target is that creature"
  Nil
}

pub fn a_heal_row_reaching_players_with_a_type_15_gate_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 13148 made each of the three gates, a heal aimed at the caster and
  // the area (targetFlags 5) in a place that finds allies, as the healing potions' row 69976
  // is behind a type 15 gate. The gate is the creature's to check, and a player a heal
  // reaches is no creature: the row keeps the caster's own heal.
  list.each(the_three_gates(), fn(gate) {
    let #(prerequisite_type, comparison, object_id, value) = gate
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 13_148,
      with: gate_of(prerequisite_type:, comparison:, object_id:, value:),
    )
    let assert Ok(loaded) = support.from_tables(tables:, row: 13_148)
    assert prerequisite.checked_by_creature(prerequisite: loaded)
      as "a creature would check this gate from its ledger"
    let place = spell_plan.RowPlace(..spell_tables.pressed, finds_allies: True)
    let assert Ok(row) =
      spell4_effects.get(tables:, id: Spell4EffectsId(144_869))
    let heal_row =
      spell4_effects.Spell4Effects(
        ..row,
        effect_type: 10,
        target_flags: 5,
        delay_time: 0,
        tick_time: 0,
      )
    let assert Ok(reading) =
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place:,
        effect: heal_row,
      )
      as "the row is read, not refused"
    let assert [heal] =
      list.filter_map(spell_tables.planned_kinds(reading:), spell_plan.as_heal)
      as "the row is read as one heal"
    assert heal.aim == spell_plan.AimsAtCaster
      as "the heal reaches the caster alone: a player's casts are not in a creature's ledger"
  })
}

pub fn a_primary_target_row_inside_a_strike_a_proxy_started_plans_a_struck_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 13148 made each of the three gates and remove 144869 aimed by
  // targetFlags 2, the primary target, in a child started on a struck unit: the primary target
  // is that creature, which the strike names.
  list.each(the_three_gates(), fn(gate) {
    let #(prerequisite_type, comparison, object_id, value) = gate
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 13_148,
      with: gate_of(prerequisite_type:, comparison:, object_id:, value:),
    )
    let assert Ok(row) =
      spell4_effects.get(tables:, id: Spell4EffectsId(144_869))
    let assert Ok(reading) =
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place: spell_tables.started_on_each_struck(
          spell4_id: 1,
          proxy_effect_id: 2,
        ),
        effect: spell4_effects.Spell4Effects(..row, target_flags: 2),
      )
      as "a row aimed at the primary target inside a started child plans behind a ledger gate"
    let assert [spell_plan.RemoveEffect(remove:)] =
      spell_tables.planned_kinds(reading:)
    assert remove.condition == spell_plan.Always
      as "the creature the strike names checks the gate, so the cast rule keeps none"
  })
}

pub fn the_plan_error_for_the_remaining_rows_names_the_gap_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([15, 59, 129], fn(prerequisite_type) {
    let text =
      spell_plan.describe(error: spell_plan.TargetPrerequisiteReadsStruckUnit(
        spell4_id: 1,
        effect_id: 2,
        prerequisite_type:,
      ))
    assert string.ends_with(
      text,
      "which reads what the casts held on the unit it reaches hold; a creature the strike names holds them and checks a gate that reads only them and its own state, and this row reaches a unit no strike names or its gate reads more",
    )
      as "the refusal names the two gaps: a unit no strike names, and a gate that reads more than the creature holds"
  })
}
