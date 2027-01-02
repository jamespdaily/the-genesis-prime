//// The checklist goals of the client's tables that count units of their reward pane beside
//// those of their own TargetGroup (`genesis_prime/data/world/pane_checklist`).
////
//// - `0x140550c50.reward_pane`: the client counts a unit of an objective's reward pane for it.
//// - QuestObjective 13965 (Quest2 7682) and 14622 (Quest2 8096), type 14, TargetGroup 4685,
////   reward panes 7461 and 7753: the circuits of the two crashed ships. Their priority
////   prerequisites (14763 and 20740) are type 94 on objective 1 of the quest. Creature2 37853
////   is in TargetGroup 4685 itself, so it is added to neither.
//// - No other type 14 objective's pane holds a unit outside its group whose own columns name
////   it (`Prerequisite.prerequisiteTypeId.94`).

import genesis_prime/data/table/quest2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/pane_checklist
import gleam/int
import gleam/list
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn the_checklist_goals_the_pane_rule_changes_are_these_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()

  // Each as the objective, its quest and the units added to it.
  let changed =
    list.flat_map(quest2.all(tables), fn(quest) {
      list.filter_map(checklist_index.objective_ids(quest:), fn(objective_id) {
        case pane_checklist.added(tables:, objective_id:) {
          [] -> Error(Nil)
          units ->
            Ok(#(
              objective_id,
              quest.id,
              list.map(units, fn(unit) { unit.value }) |> list.sort(int.compare),
            ))
        }
      })
    })

  assert changed
    == [
      #(13_965, 7682, [39_974, 39_975, 39_976, 39_977, 39_978]),
      #(14_622, 8096, [50_601, 50_603, 50_604, 50_605, 50_606, 50_607]),
    ]
}
