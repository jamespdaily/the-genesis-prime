//// The coverage measure of the quests a creature gives that no stored spawn row serves
//// (`tools/coverage/giver_class`) prints the counts of what the retail giver import's rule did
//// for each (`tools/retail_giver_spawn`). The test reads the print and the counting, not the
//// join: the join's own cases are tested with the import. Expected values come from these places.
//// - The rule's header: a quest is left out for the first of six reasons that holds, or its giver
////   stands; the measure counts one quest once.
//// - The counts below are planted, one distinct number for each outcome, to tell each line from
////   the others; the counts of the real record are asserted by the import's tests.

import gleam/int
import gleam/list
import gleam/string
import tools/coverage/giver_class
import tools/owned_test
import tools/retail_giver_spawn.{
  Counts, Crowd, LeftOut, MapNotTiedToOneWorld, Namesakes, NoGroundRead,
  NoPageOnTheMap, NoZoneName, Stacked, Standing, Stands, TwoGiverCreatures,
  TwoPositions,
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

fn planted_namesakes() -> retail_giver_spawn.Namesakes {
  Namesakes(
    stored: Crowd(creatures: [10, 11, 12], quests: [1, 2, 3, 4]),
    same_name: Stacked(
      places: 2,
      crowd: Crowd(creatures: [20, 21, 22, 23], quests: [5, 6, 7, 8, 9]),
      standings: [
        Standing(
          creature_id: 20,
          name: "Hollow Warden",
          world_id: 7,
          x: 300.0,
          z: 400.0,
          quests: [5, 6],
        ),
        Standing(
          creature_id: 21,
          name: "Hollow Warden",
          world_id: 7,
          x: 300.0,
          z: 400.0,
          quests: [7],
        ),
      ],
    ),
    other_names: Stacked(
      places: 1,
      crowd: Crowd(creatures: [30, 31], quests: [40, 41]),
      standings: [],
    ),
    vetting: Crowd(creatures: [10, 11, 12, 20, 21, 22, 23], quests: [
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      9,
    ]),
  )
}

pub fn the_coverage_run_prints_the_namesake_classes_and_each_stacked_creature_with_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let namesakes = planted_namesakes()
  let counted = giver_class.render_namesakes(namesakes:, list_all: False)
  assert string.contains(
    counted,
    "Namesakes: 3 creatures and 4 quests stand within 25 units of a stored row of a creature of the same name",
  )
    as "the stored namesakes are counted"
  assert string.contains(
    counted,
    "Stacked, same name: places 2, creatures 4, quests 5: each stands at a place with another creature of its name that the import also writes",
  )
    as "the creatures of one name the import stacks have their own counts"
  assert string.contains(
    counted,
    "Stacked, other names: places 1, creatures 2, quests 2: each stands at a place with a creature of another name that the import also writes",
  )
    as "so do the creatures of different names"
  assert string.contains(
    counted,
    "Vetting list: 7 creatures and 9 quests, the stored namesakes and the creatures stacked with one of their name",
  )
    as "the vetting list is the stored namesakes and the same-name stack, once each"
  assert !string.contains(counted, "Hollow Warden")
    as "without --list no creature is named"
  let listed = giver_class.render_namesakes(namesakes:, list_all: True)
  assert string.contains(
    listed,
    "- Hollow Warden (creature 20) at world 7, x 300.0, z 400.0: quests 5, 6",
  )
    as "with --list each same-name creature has its line: name, creature, place and quests"
  assert string.contains(
    listed,
    "- Hollow Warden (creature 21) at world 7, x 300.0, z 400.0: quests 7",
  )
    as "one for each creature"
}
