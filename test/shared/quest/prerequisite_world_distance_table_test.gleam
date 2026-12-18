//// Prerequisite type 16 across the client's Prerequisite table
//// (`Prerequisite.prerequisiteTypeId.16`, `0x14049e490`). Expected values come from the
//// client's tables, counted by `gleam run -m tools/table_rows -- Prerequisite`: 154
//// conditions of type 16 in 134 rows, comparison 6 in 111, 5 in 24, 3 in 17 and 4 in 2, and
//// 51 of them (25 objectIds, the objectId 0 among them) name no WorldLocation2 row, which
//// the client reads as false.

import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/world_location2
import genesis_prime/shared/quest/prerequisite
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import shared/quest/prerequisite_support
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn type_16_prerequisite_rows_all_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows =
    list.filter(prerequisite_table.all(tables), fn(row) {
      list.contains(prerequisite.condition_types(row:), 16)
    })
  assert list.length(rows) == 134
    as "134 rows of the client's table hold a type 16 condition"
  let conditions =
    list.flat_map(rows, fn(row) {
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 16
      })
    })
  assert list.length(conditions) == 154 as "they hold 154 conditions of type 16"
  let comparisons = fn(code) {
    list.count(conditions, fn(condition) { condition.1 == code })
  }
  assert [comparisons(3), comparisons(4), comparisons(5), comparisons(6)]
    == [17, 2, 24, 111]
    as "the comparisons are 6 (111), 5 (24), 3 (17) and 4 (2), no other"
  let unnamed =
    list.filter(conditions, fn(condition) {
      world_location2.get(tables:, id: WorldLocation2Id(condition.2))
      |> result.is_error
    })
  assert list.length(unnamed) == 51
    as "51 conditions name no WorldLocation2 row"
  assert set.size(
      set.from_list(list.map(unnamed, fn(condition) { condition.2 })),
    )
    == 25
    as "they name 25 objectIds"
  assert list.any(unnamed, fn(condition) { condition.2 == 0 })
    as "the objectId 0 is one of them"
  list.each(rows, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row.id)
      as { label <> " loads, with or without a row for each of its locations" }
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 16)
      as { label <> ": no condition of type 16 is left undecoded" }
  })
}
