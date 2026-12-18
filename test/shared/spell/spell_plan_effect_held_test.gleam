//// The rows behind an apply prerequisite that holds a type 102 condition (the first unit
//// holds a listed effect, `Prerequisite.prerequisiteTypeId.102`, `0x1404a2100` case 102).
//// Expected values come from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetApply`: a row lands
////   only where its prerequisite passes, so a row whose prerequisite the server cannot read
////   fails the load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Spell4Effects 112634 199037`): of
////   the 107 effect rows that reach a type 102 condition in an apply column, 12 are aimed
////   at the caster alone (their gate is read on the caster's own effect list) and 95 reach a
////   unit past the caster, whose list the server does not hold (a guess of the server's,
////   marked in `prerequisite.gaps`).
//// - Prerequisite 3286 is the caster apply of CCStateSet row 99347 (Spell4 43131); the
////   test that edits it makes it a type 102 condition.

import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/spell/spell_plan.{GatedOnCaster}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

/// The effect rows that reach a type 102 condition in an apply column, nested rows
/// followed, with what the plan makes of each.
fn behind_102() -> List(
  #(Int, Result(spell_plan.RowReading, spell_plan.PlanError)),
) {
  let tables = client_tables.shared()
  spell_tables.rows_read_where(tables:, keep: fn(effect) {
    support.reaches(
      tables:,
      type_id: 102,
      row_id: effect.prerequisite_id_caster_apply,
    )
    || support.reaches(
      tables:,
      type_id: 102,
      row_id: effect.prerequisite_id_target_apply,
    )
  })
  |> list.map(fn(found) { #({ found.0 }.id, found.1) })
}

const caster_aimed = [
  112_634, 112_637, 184_116, 199_037, 200_703, 200_712, 200_713, 200_714,
  200_715, 200_719, 225_221, 225_362,
]

fn struck_refusal(
  result result: Result(spell_plan.RowReading, spell_plan.PlanError),
) -> Bool {
  case result {
    Error(spell_plan.TargetPrerequisiteReadsStruckUnit(
      prerequisite_type: 102,
      ..,
    )) -> True
    _ -> False
  }
}

pub fn the_twelve_caster_aimed_rows_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows = behind_102()
  list.each(caster_aimed, fn(id) {
    let assert Ok(#(_, result)) =
      list.find_map(rows, fn(row) {
        case row.0 == id {
          True -> Ok(#(id, row.1))
          False -> Error(Nil)
        }
      })
      as { "effect " <> int.to_string(id) <> " reaches a type 102 condition" }
    assert result_is_planned(result)
      as {
        "effect "
        <> int.to_string(id)
        <> " is aimed at the caster, whose list the server holds: it plans"
      }
  })
}

fn result_is_planned(
  result: Result(spell_plan.RowReading, spell_plan.PlanError),
) -> Bool {
  result.is_ok(result)
}

pub fn a_102_gate_aimed_past_the_caster_is_refused_as_reading_the_struck_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let refused = list.filter(behind_102(), fn(row) { struck_refusal(row.1) })
  assert list.length(refused) == 95
    as "95 rows aimed past the caster are refused as reading the struck unit's list, which the server does not hold"
  assert !list.any(behind_102(), fn(row) {
    case row.1 {
      Error(spell_plan.ApplyPrerequisiteNotRead(prerequisite_type: 102, ..)) ->
        True
      _ -> False
    }
  })
    as "none is refused as an undecoded type"
}

pub fn a_102_gate_in_the_caster_apply_column_is_decided_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 3286, the caster gate of CCStateSet row 99347 (Spell4 43131), made
  // a condition of type 102 (comparison 1, objectId 224968: the caster must hold that
  // effect).
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 3286, with: [
    #("prerequisiteTypeId0", planted_table.Integer(102)),
    #("prerequisiteComparisonId0", planted_table.Integer(1)),
    #("objectId0", planted_table.Integer(224_968)),
    #("value0", planted_table.Integer(0)),
  ])
  let control =
    spell_tables.control_in(tables:, spell4_id: 43_131, effect_id: 99_347)
  let assert GatedOnCaster(gates: [gate]) = control.condition
    as "Spell4Effects.99347 is behind one caster apply prerequisite only"
  let caster_with = fn(effects) {
    prerequisite.Subject(
      ..support.holding(held: [], second_unit: None),
      effects_held: effects,
    )
  }
  assert prerequisite.check(
      prerequisite: gate,
      subject: caster_with(Some([224_968])),
    )
    == Passes
    as "a caster that holds the effect passes"
  assert prerequisite.check(prerequisite: gate, subject: caster_with(Some([])))
    == Fails
    as "a caster that holds none fails"
}

pub fn rows_that_stay_refused_for_another_reason_keep_that_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows =
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      list.contains(
        [98_473, 188_540, 188_541, 188_542, 191_239, 180_971, 195_056, 195_058],
        effect.id,
      )
    })
    |> list.map(fn(found) { #({ found.0 }.id, found.1) })
  // #(effect id, Prerequisite row of the gate that holds type 102, what refuses the row)
  list.each(
    [
      #(98_473, 17_020, "control"),
      #(188_540, 31_184, "control"),
      #(188_541, 31_185, "control"),
      #(188_542, 31_186, "control"),
      #(191_239, 33_085, "control"),
      #(180_971, 37_124, "allies"),
      #(195_056, 34_016, "allies"),
      #(195_058, 34_017, "allies"),
    ],
    fn(expected) {
      let #(id, gate_id, reason) = expected
      let label = "effect " <> int.to_string(id)
      let assert Ok(#(_, result)) =
        list.find_map(rows, fn(row) {
          case row.0 == id {
            True -> Ok(#(id, row.1))
            False -> Error(Nil)
          }
        })
        as { label <> " is a row of the client's table" }
      case reason, result {
        "control", Error(spell_plan.ControlPersistenceNotRead(..)) -> Nil
        "allies", Error(spell_plan.AlliesModifierGateNotRead(..)) -> Nil
        _, _ ->
          panic as {
            label <> " keeps its structural refusal, not a type 102 one"
          }
      }
      let assert Ok(gate) = support.from_tables(tables:, row: gate_id)
        as { label <> "'s gate loads" }
      assert !list.contains(prerequisite.unread_types(prerequisite: gate), 102)
        as { label <> ": its gate no longer holds type 102 as undecoded" }
    },
  )
}

pub fn a_persistence_only_102_gate_is_read_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Spell4Effects 231041 (Spell4 88266, a Proxy aimed at the caster) holds Prerequisite
  // 44271 as its caster persistence: type 102, comparison 1, objectId 230148.
  let assert Ok(gate) = support.from_tables(tables:, row: 44_271)
    as "Prerequisite 44271 loads"
  assert prerequisite.unread_types(prerequisite: gate) == []
    as "the persistence gate holds no type the server cannot decode"
  let caster_with = fn(effects) {
    prerequisite.Subject(
      ..support.holding(held: [], second_unit: None),
      effects_held: effects,
    )
  }
  assert prerequisite.check(
      prerequisite: gate,
      subject: caster_with(Some([230_148])),
    )
    == Passes
    as "a caster that holds the effect keeps the cast"
  assert prerequisite.check(prerequisite: gate, subject: caster_with(Some([])))
    == Fails
    as "a caster that holds none ends it"
  assert prerequisite.check(prerequisite: gate, subject: caster_with(None))
    == prerequisite.NotRead(prerequisite_type: 102)
    as "a subject with no list is not read"
}

pub fn after_the_step_107_rows_split_into_12_loaded_and_95_named_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let rows = behind_102()
  let loaded = list.filter(rows, fn(row) { list.contains(caster_aimed, row.0) })
  let struck = list.filter(rows, fn(row) { struck_refusal(row.1) })
  assert list.length(loaded) == 12
    && list.all(loaded, fn(row) { result_is_planned(row.1) })
    as "12 rows load"
  assert list.length(struck) == 95
    as "95 rows are refused as reading the struck unit, each naming its effect and type 102"
  assert list.length(loaded) + list.length(struck) == 107
    as "together they are the 107 rows that were refused as an undecoded type 102"
}
