//// The quests whose accept prerequisite holds a type 117 condition (a public event being
//// active, `Prerequisite.prerequisiteTypeId.117`, `0x1404a0540`). Expected values come from
//// these places.
//// - The rule: comparison 1 passes when the event is active and comparison 2 when it is
////   not; the server holds no public event, so none is active (a marked guess).
//// - The client's table (`gleam run -m tools/table_rows -- Quest2 ...`, counted over every
////   Quest2 row whose `prerequisiteId` reaches a type 117 condition): 10 quests. Quest2 5284,
////   6967, 7021, 7044, 7045, 7056 and 7660 hold Prerequisites 7127, 11881, 12064, 12288,
////   12294, 12511 and 14685, each one condition of type 117 with comparison 2; Quest2 10115,
////   10116 and 10117 hold Prerequisite 39049, `117, comparison 1, objectId 822`.

import genesis_prime/character/quest/quest
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/quest2
import gleam/int
import gleam/list
import shared/quest/prerequisite_support
import support/achievement_support
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

/// The mask that asks check 12, the prerequisite, alone (bit 10).
const prerequisite_check = 0x400

pub fn type_117_quest_accepts_decide_by_the_comparison_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let asker = achievement_support.dominion(level: 50)
  let accept = fn(quest_id) {
    let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
      as "the quest is a row of the client's table"
    let assert Ok(verdict) =
      quest.can_accept(tables:, quest: row, asker:, mask: prerequisite_check)
      as "the quest's rows are in the tables"
    verdict
  }
  let reaching =
    quest2.all(tables)
    |> list.filter(fn(row) {
      prerequisite_support.reaches(
        tables:,
        type_id: 117,
        row_id: row.prerequisite_id,
      )
    })
    |> list.map(fn(row) { row.id })
  assert reaching
    == [5284, 6967, 7021, 7044, 7045, 7056, 7660, 10_115, 10_116, 10_117]
    as "10 quests of the client's table hold a prerequisite that reaches a type 117 condition"
  list.each([5284, 6967, 7021, 7044, 7045, 7056, 7660], fn(quest_id) {
    assert accept(quest_id) == quest.Acceptable
      as {
        "Quest2 "
        <> int.to_string(quest_id)
        <> " holds comparison 2: no public event is active, so its prerequisite passes"
      }
  })
  list.each([10_115, 10_116, 10_117], fn(quest_id) {
    assert accept(quest_id) == quest.Refused(code: 12)
      as {
        "Quest2 "
        <> int.to_string(quest_id)
        <> " holds comparison 1: no public event is active, so it is refused 12"
      }
  })
}
