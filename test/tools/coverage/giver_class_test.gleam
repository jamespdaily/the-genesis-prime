//// The coverage measure of the quests a creature gives that no stored spawn row serves
//// (`tools/coverage/giver_class`) prints the counts of what the retail giver import's rule did
//// for each (`tools/retail_giver_spawn`). The test reads the print and the counting, not the
//// join: the join's own cases are tested with the import. Expected values come from these places.
//// - The rule's header: a quest is left out for the first of six reasons that holds, or its giver
////   stands; the measure counts one quest once.
//// - The counts below are those the join gives over the real record (1,538 quests of which 152
////   stand and 362, 854, 17, 13 and 140 are left out); the number left out for want of ground is
////   a planted 3, to tell its line from the others.

import gleam/int
import gleam/list
import gleam/string
import tools/coverage/giver_class
import tools/owned_test
import tools/retail_giver_spawn.{
  Counts, LeftOut, MapNotTiedToOneWorld, NoGroundRead, NoPageOnTheMap,
  NoZoneName, Stands, TwoGiverCreatures, TwoPositions,
}

fn outcomes() -> List(retail_giver_spawn.Outcome) {
  list.flatten([
    [
      Stands(quest_id: 1, creature_id: 9611),
      Stands(quest_id: 2, creature_id: 9611),
    ],
    [LeftOut(quest_id: 3, why: NoZoneName)],
    [
      LeftOut(quest_id: 4, why: NoPageOnTheMap),
      LeftOut(quest_id: 5, why: NoPageOnTheMap),
    ],
    [LeftOut(quest_id: 6, why: TwoGiverCreatures)],
    [
      LeftOut(quest_id: 7, why: TwoPositions),
      LeftOut(quest_id: 8, why: TwoPositions),
      LeftOut(quest_id: 9, why: TwoPositions),
    ],
    [LeftOut(quest_id: 10, why: MapNotTiedToOneWorld)],
    [
      LeftOut(quest_id: 11, why: NoGroundRead),
      LeftOut(quest_id: 12, why: NoGroundRead),
      LeftOut(quest_id: 13, why: NoGroundRead),
    ],
  ])
}

pub fn the_coverage_run_lists_the_giver_counts_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let counts = retail_giver_spawn.counts(outcomes: outcomes())
  assert counts
    == Counts(
      standing: 2,
      no_zone_name: 1,
      no_page_on_the_map: 2,
      two_giver_creatures: 1,
      two_positions: 3,
      map_not_tied: 1,
      no_ground_read: 3,
    )
    as "each outcome is counted once, under its reason"
  let rendered = giver_class.render(counts:)
  let expected = [
    #(giver_class.standing_label, 2),
    #(giver_class.reason_label(why: NoZoneName), 1),
    #(giver_class.reason_label(why: NoPageOnTheMap), 2),
    #(giver_class.reason_label(why: TwoGiverCreatures), 1),
    #(giver_class.reason_label(why: TwoPositions), 3),
    #(giver_class.reason_label(why: MapNotTiedToOneWorld), 1),
    #(giver_class.reason_label(why: NoGroundRead), 3),
  ]
  list.each(expected, fn(entry) {
    assert string.contains(
      rendered,
      "- " <> entry.0 <> ": " <> int.to_string(entry.1) <> " quests",
    )
      as { "the print names " <> entry.0 <> " with its count" }
  })
  assert string.contains(rendered, "13 quests a creature gives")
    as "and the total of the quests it counts"
  assert list.unique(list.map(expected, fn(entry) { entry.0 }))
    |> list.length
    == 7
    as "each reason has a label of its own"
}
