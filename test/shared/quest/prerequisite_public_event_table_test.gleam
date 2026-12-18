//// Prerequisite type 117 across the client's Prerequisite table
//// (`Prerequisite.prerequisiteTypeId.117`, `0x1404a0540`). Expected values come from the
//// client's tables, counted by `gleam run -m tools/table_rows -- Prerequisite`: 415 rows hold
//// a condition of type 117 and 455 reach one (40 only through a nested row of type 11); the
//// 458 conditions are comparison 1 (296) and comparison 2 (162), no other.

import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite
import gleam/int
import gleam/list
import shared/quest/prerequisite_support
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn type_117_prerequisite_rows_all_decode_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let direct =
    list.filter(prerequisite_table.all(tables), fn(row) {
      list.contains(prerequisite.condition_types(row:), 117)
    })
  assert list.length(direct) == 415
    as "415 rows of the client's table hold a type 117 condition"
  let conditions =
    list.flat_map(direct, fn(row) {
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 117
      })
    })
  assert list.length(conditions) == 458
    as "they hold 458 conditions of type 117"
  let comparisons = fn(code) {
    list.count(conditions, fn(condition) { condition.1 == code })
  }
  assert [comparisons(1), comparisons(2)] == [296, 162]
    as "the comparisons are 1 (296) and 2 (162), no other"
  let reaching =
    list.filter(prerequisite_table.all(tables), fn(row) {
      prerequisite_support.reaches(tables:, type_id: 117, row_id: row.id)
    })
  assert list.length(reaching) == 455
    as "455 rows reach a type 117 condition, 40 of them only through a nested row of type 11"
  list.each(reaching, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 117)
      as { label <> ": no condition of type 117 is left undecoded" }
  })
}
