//// What the plan makes of the prerequisite types behind the spells it refuses, over the
//// client's whole tables: each Spell4Effects row whose caster apply or target gate holds a type
//// the plan does not read names a record of the fact file (`Prerequisite.prerequisiteTypeId.N`)
//// and none is left unexplained. Each test reads the client's files and passes only where
//// they are on the machine.
//// - The rows: every Spell4Effects row through `spell_plan.read_row`, which counts a row under
////   its first error (`gleam run -m tools/table_rows -- Spell4Effects`).
//// - The types: `gleam run -m tools/table_rows -- PrerequisiteType` holds a row for each.

import genesis_prime/data/table/id.{PrerequisiteTypeId}
import genesis_prime/data/table/prerequisite_type
import genesis_prime/shared/column_reading
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan.{LeavesOut, OpenQuestion, Unbuilt}
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import support/database_support
import support/fact_file
import support/spell_tables
import tools/coverage/fact_record
import tools/coverage_support
import tools/owned_test
import unitest

/// The key of a type's record.
fn key_of(type_id type_id: Int) -> String {
  "Prerequisite.prerequisiteTypeId." <> int.to_string(type_id)
}

/// The errors of the client's rows that name a prerequisite type, in table order, read once
/// for the run: `ApplyPrerequisiteNotRead` and `TargetPrerequisiteReadsStruckUnit`.
fn prerequisite_refusals() -> List(spell_plan.PlanError) {
  database_support.once("prerequisite_refusals", fn() {
    spell_tables.rows_read_where(tables: client_tables.shared(), keep: fn(_) {
      True
    })
    |> list.filter_map(fn(found) {
      case found.1 {
        Error(spell_plan.ApplyPrerequisiteNotRead(..) as error)
        | Error(spell_plan.TargetPrerequisiteReadsStruckUnit(..) as error) ->
          Ok(error)
        _ -> Error(Nil)
      }
    })
  })
}

/// The type an apply refusal names, with the refusal.
fn apply_types() -> List(#(Int, spell_plan.PlanError)) {
  list.filter_map(prerequisite_refusals(), fn(error) {
    case error {
      spell_plan.ApplyPrerequisiteNotRead(prerequisite_type:, ..) ->
        Ok(#(prerequisite_type, error))
      _ -> Error(Nil)
    }
  })
}

/// The type a target refusal names.
fn target_types() -> List(Int) {
  list.filter_map(prerequisite_refusals(), fn(error) {
    case error {
      spell_plan.TargetPrerequisiteReadsStruckUnit(prerequisite_type:, ..) ->
        Ok(prerequisite_type)
      _ -> Error(Nil)
    }
  })
}

pub fn every_refused_apply_row_names_a_recorded_question_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let applied = apply_types()
  assert applied != [] as "the client's rows hold gates the plan refuses"
  list.each(applied, fn(found) {
    let #(type_id, error) = found
    let label = spell_plan.describe(error:)
    let refusal = spell_plan.refusal_of(error:)
    assert refusal.outcome == LeavesOut
      as { label <> ": the gate leaves the ability out" }
    case refusal.basis {
      OpenQuestion(question:) -> {
        assert question.fact == key_of(type_id:)
          as { label <> ": the question is in the type's own record" }
        coverage_support.assert_question_recorded(question:, label:)
      }
      Unbuilt -> {
        // The press and a sure record: nothing is open, the check is read and not built.
        assert prerequisite.is_read(type_id:)
          || fact_file.grade_of(record: key_of(type_id:))
          == Ok(Some(fact_record.Sure))
          as {
            label
            <> ": a type the server does not decode is unbuilt only with a sure record"
          }
      }
      other ->
        panic as {
          label
          <> ": the gate is neither a question nor unbuilt: "
          <> describe(other)
        }
    }
  })
}

pub fn every_refused_target_row_type_has_a_type_record_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let targeted = target_types()
  assert targeted != []
    as "the client's rows hold target gates the plan refuses"
  list.each(list.unique(targeted), fn(type_id) {
    assert coverage_support.has_record(
      facts: fact_file.records(),
      key: key_of(type_id:),
    )
      as {
        "prerequisite type "
        <> int.to_string(type_id)
        <> ": the fact file holds no record "
        <> key_of(type_id:)
      }
  })
}

pub fn every_type_behind_a_refused_gate_is_a_prerequisite_type_row_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let types =
    list.append(list.map(apply_types(), fn(found) { found.0 }), target_types())
    |> list.unique
  assert types != [] as "the client's rows hold gates the plan refuses"
  list.each(types, fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite_type.get(tables:, id: PrerequisiteTypeId(type_id))
      != Error(Nil)
      as { label <> ": the client's PrerequisiteType table holds no such row" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      != column_reading.Unexplained
      as { label <> ": a row of the client's table is explained by a record" }
  })
}

pub fn the_numbers_no_record_explains_hold_no_prerequisite_type_row_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  // The numbers `a_type_no_record_names_is_unexplained_test` calls unexplained.
  [0, 17, 296]
  |> list.each(fn(type_id) {
    assert prerequisite_type.get(tables:, id: PrerequisiteTypeId(type_id))
      == Error(Nil)
      as {
        "number "
        <> int.to_string(type_id)
        <> " is no row of the client's PrerequisiteType table"
      }
  })
}

fn describe(basis basis: spell_plan.Basis) -> String {
  case basis {
    spell_plan.Unexplained(fact:) -> "unexplained " <> fact
    spell_plan.Structure -> "structure"
    spell_plan.Unbuilt -> "unbuilt"
    spell_plan.OpenQuestion(question:) -> "question " <> question.fact
  }
}
