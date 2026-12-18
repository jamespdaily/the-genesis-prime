//// Prerequisite type 123 across the client's tables (`Prerequisite.prerequisiteTypeId.123`,
//// `0x1404a09d0`). Expected values come from the client's tables, counted by
//// `gleam run -m tools/table_rows -- Prerequisite`: 130 rows hold a condition of type 123 and
//// 140 reach one (10 only through a nested row of type 11); the 184 conditions are
//// comparison 1 (86), 4 (86), 5 (7), 3 (3) and 6 (2), no other, and 20 of those at least
//// conditions have the value 0. `-- Creature2 49490` holds prerequisiteIdPriority00 24277
//// (type 123, comparison 1, objectId 201, value 0).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite.{Passes}
import gleam/int
import gleam/list
import shared/quest/prerequisite_support
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn type_123_prerequisite_rows_all_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let direct =
    list.filter(prerequisite_table.all(tables), fn(row) {
      list.contains(prerequisite.condition_types(row:), 123)
    })
  assert list.length(direct) == 130
    as "130 rows of the client's table hold a type 123 condition"
  let conditions =
    list.flat_map(direct, fn(row) {
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 123
      })
    })
  assert list.length(conditions) == 184
    as "they hold 184 conditions of type 123"
  let comparisons = fn(code) {
    list.count(conditions, fn(condition) { condition.1 == code })
  }
  assert [
      comparisons(1),
      comparisons(2),
      comparisons(3),
      comparisons(4),
      comparisons(5),
      comparisons(6),
    ]
    == [86, 0, 3, 86, 7, 2]
    as "the comparisons are 1 (86), 3 (3), 4 (86), 5 (7) and 6 (2), no other"
  assert list.count(conditions, fn(condition) {
      condition.1 == 4 && condition.3 == 0
    })
    == 20
    as "20 of the at least conditions ask for 0, which a count of 0 meets"
  let reaching =
    list.filter(prerequisite_table.all(tables), fn(row) {
      prerequisite_support.reaches(tables:, type_id: 123, row_id: row.id)
    })
  assert list.length(reaching) == 140
    as "140 rows reach a type 123 condition, 10 of them only through a nested row of type 11"
  list.each(reaching, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row.id)
      as { label <> " loads" }
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 123)
      as { label <> ": no condition of type 123 is left undecoded" }
  })
}

pub fn type_123_creature_priority_gate_passes_for_a_zero_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(49_490))
    as "the tables hold Creature2 49490"
  assert creature.prerequisite_id_priority00 == 24_277
    as "Creature2 49490's priority gate is Prerequisite 24277"
  let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: 24_277)
    as "Prerequisite 24277 loads"
  assert prerequisite.unread_types(prerequisite: gate) == []
    as "Prerequisite 24277 (type 123, comparison 1, objective 201, value 0) reads whole"
  assert prerequisite.check(
      prerequisite: gate,
      subject: prerequisite.of_creature(
        facts: prerequisite_support.creature_facts(),
      ),
    )
    == Passes
    as "no public event runs, so objective 201 counts 0 and the gate holds"
}
