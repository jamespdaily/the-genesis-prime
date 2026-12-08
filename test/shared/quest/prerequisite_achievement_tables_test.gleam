//// Prerequisite types 7 and 201 against the client's own Prerequisite table. Expected values
//// come from these places:
//// - `0x14049f770` (`Prerequisite.prerequisiteTypeId.7`) and `0x14049f810`
////   (`Prerequisite.prerequisiteTypeId.201`): the types the server decodes, from the
////   Achievement ids the row names, the comparison and the value.
//// - The counts of the client's table at its kept conditions (those up to the first type 0),
////   counted with `table_rows -- Prerequisite`: type 7 holds 1096 conditions in 974 rows, by
////   comparison and value (1, 0) 397, (1, 1) 593, (1, 3) 1 (Prerequisite 2239) and (2, 1) 105;
////   type 201 holds 93 conditions in 83 rows, 22 of comparison 1 and 71 of comparison 2, on
////   bits 0 to 11. No row asks a bit of 64 or more.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite
import gleam/int
import gleam/list
import shared/quest/prerequisite_support as support
import support/client_tables
import tools/owned_test
import unitest

/// Every kept condition of these rows of the type, as (row id, comparison, objectId, value).
fn conditions_of(
  rows rows: List(prerequisite_table.Prerequisite),
  type_id type_id: Int,
) -> List(#(Int, Int, Int, Int)) {
  list.flat_map(rows, fn(row) {
    prerequisite.kept_conditions(row:)
    |> list.filter(fn(condition) { condition.0 == type_id })
    |> list.map(fn(condition) {
      #(row.id, condition.1, condition.2, condition.3)
    })
  })
}

fn count_of(
  conditions conditions: List(#(Int, Int, Int, Int)),
  comparison comparison: Int,
  value value: Int,
) -> Int {
  list.count(conditions, fn(condition) {
    condition.1 == comparison && condition.3 == value
  })
}

fn rows_holding(
  rows rows: List(prerequisite_table.Prerequisite),
  type_id type_id: Int,
) -> List(prerequisite_table.Prerequisite) {
  list.filter(rows, fn(row) {
    list.any(prerequisite.kept_conditions(row:), fn(condition) {
      condition.0 == type_id
    })
  })
}

pub fn every_type_7_and_201_condition_decodes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = prerequisite_table.all(tables)
  let sevens = rows_holding(rows:, type_id: 7)
  let two_hundred_ones = rows_holding(rows:, type_id: 201)
  let seven_conditions = conditions_of(rows:, type_id: 7)
  let bit_conditions = conditions_of(rows:, type_id: 201)
  assert #(list.length(seven_conditions), list.length(sevens)) == #(1096, 974)
    as "the client's table holds 1096 type 7 conditions in 974 rows"
  assert #(list.length(bit_conditions), list.length(two_hundred_ones))
    == #(93, 83)
    as "and 93 type 201 conditions in 83 rows"
  assert [
      count_of(conditions: seven_conditions, comparison: 1, value: 0),
      count_of(conditions: seven_conditions, comparison: 1, value: 1),
      count_of(conditions: seven_conditions, comparison: 1, value: 3),
      count_of(conditions: seven_conditions, comparison: 2, value: 1),
    ]
    == [397, 593, 1, 105]
    as "type 7 is asked as (1, 0) 397, (1, 1) 593, (1, 3) 1 and (2, 1) 105: the four cases add to every condition"
  assert list.count(bit_conditions, fn(condition) { condition.1 == 1 }) == 22
    as "22 type 201 conditions are comparison 1"
  assert list.count(bit_conditions, fn(condition) { condition.1 == 2 }) == 71
    as "71 are comparison 2"
  assert list.all(bit_conditions, fn(condition) {
    condition.3 >= 0 && condition.3 <= 11
  })
    as "every type 201 condition asks a bit from 0 to 11, inside the two words"
  list.each(list.append(sevens, two_hundred_ones), fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(loaded) = support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    let unread = prerequisite.unread_types(prerequisite: loaded)
    assert !list.contains(unread, 7) && !list.contains(unread, 201)
      as {
        label <> " holds a type 7 or 201 condition, which the server decodes"
      }
  })
  nested_rows_load(tables:, rows:)
}

fn nested_rows_load(
  tables tables: table_store.Tables,
  rows rows: List(prerequisite_table.Prerequisite),
) -> Nil {
  // A row that reaches a type 7 or 201 only through a type 11 row loads and names neither as
  // unread either.
  let through_nesting =
    list.filter(rows, fn(row) {
      !list.any(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 7 || condition.0 == 201
      })
      && {
        support.reaches(tables:, type_id: 7, row_id: row.id)
        || support.reaches(tables:, type_id: 201, row_id: row.id)
      }
    })
  assert through_nesting != []
    as "the client's table holds rows that reach a type 7 condition through a nested row (Prerequisite 22591)"
  list.each(through_nesting, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(loaded) = support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    let unread = prerequisite.unread_types(prerequisite: loaded)
    assert !list.contains(unread, 7) && !list.contains(unread, 201)
      as {
        label <> " reaches a type 7 or 201 condition, which the server decodes"
      }
  })
}
