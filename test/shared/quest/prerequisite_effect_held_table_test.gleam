//// Prerequisite type 102 across the client's Prerequisite table
//// (`Prerequisite.prerequisiteTypeId.102`, `0x1404a2100` case 102). Expected values come
//// from these places.
//// - The client's table: 353 conditions of type 102 in 303 rows (counted by
////   `gleam run -m tools/table_rows -- Prerequisite`), 104 of them comparison 1 and 249
////   comparison 2, and none of another comparison.
//// - `0x1404a4fe0`: comparison 1 passes when the unit's effect list holds the objectId as a
////   Spell4Effects id, comparison 2 when it does not, any other comparison fails; the
////   value is not read.

import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite.{type Subject, Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/whole_data
import tools/coverage/measurement.{Handled, Measured}
import tools/coverage_support
import tools/owned_test
import unitest

fn holders(
  rows rows: List(prerequisite_table.Prerequisite),
) -> List(prerequisite_table.Prerequisite) {
  list.filter(rows, fn(row) {
    list.contains(prerequisite.condition_types(row:), 102)
  })
}

fn conditions_of(
  rows rows: List(prerequisite_table.Prerequisite),
) -> List(#(Int, Int, Int, Int)) {
  list.flat_map(rows, fn(row) {
    list.filter(prerequisite.kept_conditions(row:), fn(condition) {
      condition.0 == 102
    })
  })
}

pub fn every_type_102_row_decodes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = holders(rows: prerequisite_table.all(tables))
  let conditions = conditions_of(rows:)
  assert list.length(conditions) == 353
    as "the client's Prerequisite table holds 353 conditions of type 102"
  assert list.length(rows) == 303 as "they sit in 303 rows"
  assert list.count(conditions, fn(condition) { condition.1 == 1 }) == 104
    as "104 are comparison 1"
  assert list.count(conditions, fn(condition) { condition.1 == 2 }) == 249
    as "249 are comparison 2, and none is another"
  list.each(rows, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 102)
      as { label <> ": no condition of type 102 is left undecoded" }
  })
}

/// The verdict a gate of one condition of type 102 gives for an effect list.
fn decided_by_the_list(
  gate gate: prerequisite.Prerequisite,
  label label: String,
  comparison comparison: Int,
  object_id object_id: Int,
  held held: List(Int),
) -> Nil {
  let subject: Subject =
    Subject(
      ..prerequisite_support.holding(held: [], second_unit: None),
      effects_held: Some(held),
    )
  let expected = case comparison {
    1 -> list.contains(held, object_id)
    2 -> !list.contains(held, object_id)
    _ -> False
  }
  assert prerequisite.check(prerequisite: gate, subject:)
    == case expected {
      True -> prerequisite.Passes
      False -> prerequisite.Fails
    }
    as {
      label
      <> " for the effects "
      <> string.inspect(held)
      <> ": comparison "
      <> int.to_string(comparison)
      <> " against "
      <> int.to_string(object_id)
    }
}

pub fn a_row_of_every_comparison_in_the_table_is_decided_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = holders(rows: prerequisite_table.all(tables))
  let checked =
    list.filter_map(rows, fn(row) {
      let label = "Prerequisite " <> int.to_string(row.id)
      let assert Ok(gate) =
        prerequisite_support.from_tables(tables:, row: row.id)
        as { label <> " loads" }
      case row.flags, prerequisite.kept_conditions(row:) {
        0, [#(102, comparison, object_id, _)] -> {
          list.each([[], [object_id], [object_id + 1, 7]], fn(held) {
            decided_by_the_list(gate:, label:, comparison:, object_id:, held:)
          })
          Ok(comparison)
        }
        _, _ -> Error(Nil)
      }
    })
  assert list.contains(checked, 1) && list.contains(checked, 2)
    as "some rows hold one condition of each comparison alone with flags 0, each decided by the list"
  let assert Measured(types:, ..) = coverage_support.measured("Prerequisites")
    as "the Prerequisites engine's source is a table"
  let assert Ok(line) = list.find(types, fn(line) { line.type_number == 102 })
    as "type 102 is in use"
  assert line.status == Handled
    as "the coverage measure counts type 102 handled, with no unread row"
}

pub fn the_type_is_in_no_unread_list_for_any_of_the_303_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = holders(rows: prerequisite_table.all(tables))
  assert list.length(rows) == 303 as "the table holds 303 rows with type 102"
  list.each(rows, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 102)
      as { label <> ": the unit side decodes it" }
    assert !list.contains(
      prerequisite.unit_unread_types(prerequisite: gate),
      102,
    )
      as { label <> ": so does a check the unit makes" }
    assert !list.contains(
      prerequisite.press_unread_types(prerequisite: gate),
      102,
    )
      as { label <> ": a press can check it" }
  })
}
