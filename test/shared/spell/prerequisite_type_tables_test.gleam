//// What the plan makes of the prerequisite types behind the spells it refuses, over the
//// client's whole tables: each Spell4Effects row whose caster apply or target gate holds a type
//// the plan does not read names a record of the fact file (`Prerequisite.prerequisiteTypeId.N`)
//// and none is left unexplained. Each test reads the client's files and passes only where
//// they are on the machine.
//// - The rows: every Spell4Effects row through `spell_plan.read_row`, which counts a row under
////   its first error (`gleam run -m tools/table_rows -- Spell4Effects`).
//// - The types: `gleam run -m tools/table_rows -- PrerequisiteType` holds a row for each.
//// - The gates on types 27, 30, 76, 142, 167 and 295 (`Prerequisite.prerequisiteTypeId.N`,
////   `0x1404a2100`: the first five reach the stub slot `0x140001ba0`, which fails; 295 answers
////   from whether the check has a first unit): the server decodes them, so no gate on one is
////   refused and no Prerequisite row that holds one fails to load or reads as undecoded.

import genesis_prime/data/table/id.{PrerequisiteId, PrerequisiteTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/prerequisite_type
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/column_reading
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan.{LeavesOut, OpenQuestion, Unbuilt}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/quest/prerequisite_support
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

/// The types the server decides without state: the five the client's stub slot fails (27, 30,
/// 76, 142, 167) and 295, whose answer is whether the check has a first unit.
const decided_types = [27, 30, 76, 142, 167, 295]

/// The stub types: those of `decided_types` whose condition fails whatever the unit.
const stub_types = [27, 30, 76, 142, 167]

/// The PrerequisiteTypes a gate column of a row leaves a plan or a press unable to check, in
/// the prerequisite it names and the rows that one nests. A column of 0 names none; a column
/// that names a row the table lacks, or one that does not load, panics with the row.
fn undecided_types(
  tables tables: table_store.Tables,
  column column: Int,
  label label: String,
) -> List(Int) {
  case
    spell_plan.column_of(
      id: column,
      rows: prerequisite.table_rows(tables:),
      arcs: prerequisite.table_arcs(tables:),
      quests: prerequisite.table_quests(tables:),
    )
  {
    Ok(None) -> []
    Ok(Some(gate)) ->
      list.append(
        prerequisite.unread_types(prerequisite: gate),
        prerequisite.press_unread_types(prerequisite: gate),
      )
    Error(error) -> panic as { label <> ": " <> spell_plan.describe(error:) }
  }
}

pub fn no_refusal_of_a_spell_row_names_a_stub_type_or_295_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  // The rows the plan refuses: a Spell4Effects row's apply, target or press gate.
  let refused =
    list.append(list.map(apply_types(), fn(found) { found.0 }), target_types())
  assert refused != [] as "the client's rows hold gates the plan refuses"
  list.each(refused, fn(type_id) {
    assert !list.contains(decided_types, type_id)
      as {
        "a refused gate names type "
        <> int.to_string(type_id)
        <> ", which the server decides"
      }
  })
  // A row the plan refuses for another reason is counted under that one, so the columns
  // of every row are read here too: a Spell4 row's CasterCast, TargetCast and persistence
  // columns, and a Spell4Effects row's apply, persistence and suspend columns.
  let spell4_columns =
    list.flat_map(spell4.all(tables), fn(row) {
      let label = "Spell4 " <> int.to_string(row.id)
      [
        #(label <> " CasterCast", row.prerequisite_id_caster_cast),
        #(label <> " TargetCast", row.prerequisite_id_target_cast),
        #(label <> " CasterPersistence", row.prerequisite_id_caster_persistence),
        #(label <> " TargetPersistence", row.prerequisite_id_target_persistence),
      ]
    })
  let effect_columns =
    list.flat_map(spell4_effects.all(tables), fn(row) {
      let label = "Spell4Effects " <> int.to_string(row.id)
      [
        #(label <> " CasterApply", row.prerequisite_id_caster_apply),
        #(label <> " TargetApply", row.prerequisite_id_target_apply),
        #(label <> " CasterPersistence", row.prerequisite_id_caster_persistence),
        #(label <> " TargetPersistence", row.prerequisite_id_target_persistence),
        #(label <> " TargetSuspend", row.prerequisite_id_target_suspend),
      ]
    })
  list.each(list.append(spell4_columns, effect_columns), fn(column) {
    let #(label, id) = column
    let undecided = undecided_types(tables:, column: id, label:)
    assert list.filter(undecided, list.contains(decided_types, _)) == []
      as {
        label
        <> ": the gate names a type the server decides ("
        <> int.to_string(id)
        <> ") as one it does not read"
      }
  })
}

/// The first three conditions of a row the client keeps, as (type, comparison, objectId,
/// value): those before the first of type 0 (`0x1404a5190`).
fn kept_conditions(
  row row: prerequisite_table.Prerequisite,
) -> List(#(Int, Int, Int, Int)) {
  [
    #(
      row.prerequisite_type_id0,
      row.prerequisite_comparison_id0,
      row.object_id0,
      row.value0,
    ),
    #(
      row.prerequisite_type_id1,
      row.prerequisite_comparison_id1,
      row.object_id1,
      row.value1,
    ),
    #(
      row.prerequisite_type_id2,
      row.prerequisite_comparison_id2,
      row.object_id2,
      row.value2,
    ),
  ]
  |> list.take(list.length(prerequisite.condition_types(row:)))
}

/// The rows that hold one of the six types, or nest a row that does, however deep, in table
/// order.
fn holders_of_a_decided_type(
  rows rows: List(prerequisite_table.Prerequisite),
) -> List(prerequisite_table.Prerequisite) {
  let direct =
    list.filter(rows, fn(row) {
      list.any(kept_conditions(row:), fn(condition) {
        list.contains(decided_types, condition.0)
      })
    })
  let known = set.from_list(list.map(direct, fn(row) { row.id }))
  let all = nesting(rows:, known:)
  list.filter(rows, fn(row) { set.contains(all, row.id) })
}

/// `known` with every row that nests a row of it added, until no row is added.
fn nesting(
  rows rows: List(prerequisite_table.Prerequisite),
  known known: set.Set(Int),
) -> set.Set(Int) {
  let grown =
    list.fold(rows, known, fn(known, row) {
      case
        list.any(kept_conditions(row:), fn(condition) {
          condition.0 == prerequisite.nested_type
          && set.contains(known, condition.2)
        })
      {
        True -> set.insert(known, row.id)
        False -> known
      }
    })
  case set.size(grown) == set.size(known) {
    True -> known
    False -> nesting(rows:, known: grown)
  }
}

pub fn every_gate_on_a_stub_type_or_295_decodes_to_a_condition_its_row_names_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  list.each(decided_types, fn(type_id) {
    assert list.any(rows, fn(row) {
      list.contains(prerequisite.condition_types(row:), type_id)
    })
      as {
        "the client's Prerequisite table holds a condition of type "
        <> int.to_string(type_id)
      }
  })
  let subject = prerequisite_support.holding(held: [], second_unit: None)
  list.each(holders_of_a_decided_type(rows:), fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let gate = case
      prerequisite.load(
        id: PrerequisiteId(row.id),
        rows: prerequisite.table_rows(tables:),
        arcs: prerequisite.table_arcs(tables:),
        quests: prerequisite.table_quests(tables:),
      )
    {
      Ok(gate) -> gate
      Error(error) ->
        panic as { label <> ": " <> prerequisite.describe_load_error(error:) }
    }
    // A condition that decodes to `Unread` is listed by both. A row may hold other types the
    // server does not read (24027 holds 167 and 168), so only the six are looked for.
    assert list.filter(
        prerequisite.unread_types(prerequisite: gate),
        list.contains(decided_types, _),
      )
      == []
      as { label <> ": no condition of a decided type is left undecoded" }
    assert list.filter(
        prerequisite.press_unread_types(prerequisite: gate),
        list.contains(decided_types, _),
      )
      == []
      as { label <> ": a press can check every condition of a decided type" }
    // A row of one stub condition alone: a gating check fails (`Unread` would be `NotRead`)
    // and a visibility check is `NotRead` of the type (`NoCase` would fail).
    case prerequisite.condition_types(row:) {
      [type_id] ->
        case list.contains(stub_types, type_id) {
          True -> {
            assert prerequisite.check(prerequisite: gate, subject:)
              == prerequisite.Fails
              as {
                label
                <> ": a gate on type "
                <> int.to_string(type_id)
                <> " fails"
              }
            assert prerequisite.check_for_visibility(
                prerequisite: gate,
                subject:,
              )
              == prerequisite.NotRead(prerequisite_type: type_id)
              as {
                label
                <> ": a visibility check on type "
                <> int.to_string(type_id)
                <> " is not decided"
              }
          }
          False -> Nil
        }
      _ -> Nil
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
