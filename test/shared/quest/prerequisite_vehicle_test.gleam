//// Prerequisite type 83, the vehicle the checked unit rides (`genesis_prime/shared/quest/prerequisite`):
//// comparison 1 asks that it rides the vehicle of the objectId (0 for any) in the seat of the
//// value (-1 for any), comparison 2 that it does not (`Prerequisite.prerequisiteTypeId.83`).
//// The server seats no unit, so each unit is on foot.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/prerequisite.{Fails, Passes, Subject}
import genesis_prime/shared/spell/activate
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/fixture_tables
import support/quest_support
import tools/owned_test

pub fn on_foot_type_83_passes_comparison_2_and_fails_comparison_1_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: the objectId and the value: any vehicle and any seat, and Creature2 28230's
  // seat 0.
  let asked = [#(0, -1), #(28_230, 0)]
  let comparisons = [#(1, Fails), #(2, Passes), #(3, Fails)]
  list.each(prerequisite_support.every_builder(), fn(builder) {
    let #(name, subject) = builder
    list.each(asked, fn(vehicle) {
      list.each(comparisons, fn(case_) {
        let #(comparison, expected) = case_
        assert prerequisite_support.verdict(
            condition: #(83, comparison, vehicle.0, vehicle.1),
            subject:,
          )
          == expected
          as {
            "type 83 on "
            <> name
            <> ", comparison "
            <> int.to_string(comparison)
            <> ", objectId "
            <> int.to_string(vehicle.0)
          }
      })
    })
  })
  // The link of quest 6346's creature (Creature2 29491, prerequisiteIdAnimState 10591): the
  // quest accepted (type 6) and not riding 28230 (type 83 comparison 2).
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(29_491))
    as "Creature2 29491 is a root of the fixture"
  let link = fn(rows) {
    let quests = quest_support.view_of(rows:)
    objective_link.of(
      tables:,
      activations: activate.activations(tables:),
      subject: Subject(
        ..prerequisite_support.holding(held: [], second_unit: None),
        player: Some(prerequisite_support.player()),
        quests: Some(quests),
      ),
      quests:,
      row:,
      checklist_index: 0,
    )
  }
  assert link([quest_support.accepted(6346, progress: [0, 0, 0])])
    == activate.OpenLink
    as "the link is open to a player on foot who holds the quest"
  assert link([]) == activate.ClosedLink as "and closed without the quest"
}
