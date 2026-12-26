//// The coverage measure of the quests a creature gives that no stored spawn row serves
//// (`tools/coverage/giver_class`) prints the counts of what the retail giver import's rule did
//// for each (`tools/retail_giver_spawn`). The test reads the print and the counting, not the
//// join: the join's own cases are tested with the import. Expected values come from these places.
//// - The rule's header: a quest's giver yields to a client circle, is left out for the first of
////   six reasons that holds, or stands; the measure counts one quest once.
//// - The counts below are planted, one distinct number for each outcome, to tell each line from
////   the others; the counts of the real record are asserted by the import's tests.
//// - The mark (`retail_giver_spawn.location_mark`, written to the spawn table's
////   `location_guess_of`): a stand at the first of the N locations its page lists, N two or more,
////   is a server guess "location 1 of N"; a stand of a page of one location carries none.

import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/retail_giver_support as support
import tools/coverage/giver_class
import tools/owned_test
import tools/retail_giver_import
import tools/retail_giver_spawn.{
  AtItsCircle, CallOnly, Counts, Crowd, LeftOut, MapNotTiedToOneWorld, Namesakes,
  NoGroundRead, NoPageOnTheMap, NoZoneName, NotStarted, Stacked, Standing,
  Stands, TwoGiverCreatures, TwoPositions,
}

fn outcomes() -> List(retail_giver_spawn.Outcome) {
  list.flatten([
    [
      Stands(quest_id: 1, creature_id: 9611),
      Stands(quest_id: 2, creature_id: 9611),
    ],
    [
      AtItsCircle(quest_id: 14, creature_id: 9611, world_id: 7),
      AtItsCircle(quest_id: 15, creature_id: 9611, world_id: 7),
      AtItsCircle(quest_id: 16, creature_id: 9611, world_id: 7),
      AtItsCircle(quest_id: 17, creature_id: 9611, world_id: 7),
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
      LeftOut(quest_id: 11, why: NoGroundRead(0, 0.0, 0.0)),
      LeftOut(quest_id: 12, why: NoGroundRead(0, 0.0, 0.0)),
      LeftOut(quest_id: 13, why: NoGroundRead(0, 0.0, 0.0)),
    ],
    list.map([18, 19, 20, 21, 22], fn(quest_id) {
      LeftOut(quest_id:, why: NotStarted(9611))
    }),
    list.map([23, 24, 25, 26, 27, 28], fn(quest_id) {
      LeftOut(quest_id:, why: CallOnly(9611))
    }),
  ])
}

pub fn the_coverage_run_lists_the_giver_counts_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let counts = retail_giver_spawn.counts(outcomes: outcomes())
  assert counts
    == Counts(
      standing: 2,
      at_its_circle: 4,
      no_zone_name: 1,
      no_page_on_the_map: 2,
      two_giver_creatures: 1,
      two_positions: 3,
      map_not_tied: 1,
      no_ground_read: 3,
      not_started: 5,
      call_only: 6,
    )
    as "each outcome is counted once, under its reason"
  let rendered =
    giver_class.render(
      plan: retail_giver_spawn.Plan(outcomes: outcomes(), needs: [], stands: []),
    )
  let expected = [
    #(giver_class.standing_label(mark: None), 2),
    #(giver_class.at_its_circle_label, 4),
    #(giver_class.reason_label(why: NoZoneName), 1),
    #(giver_class.reason_label(why: NoPageOnTheMap), 2),
    #(giver_class.reason_label(why: TwoGiverCreatures), 1),
    #(giver_class.reason_label(why: TwoPositions), 3),
    #(giver_class.reason_label(why: MapNotTiedToOneWorld), 1),
    #(giver_class.reason_label(why: NoGroundRead(0, 0.0, 0.0)), 3),
    #(giver_class.reason_label(why: NotStarted(0)), 5),
    #(giver_class.reason_label(why: CallOnly(0)), 6),
  ]
  list.each(expected, fn(entry) {
    assert string.contains(
      rendered,
      "- " <> entry.0 <> ": " <> int.to_string(entry.1) <> " quests",
    )
      as { "the print names " <> entry.0 <> " with its count" }
  })
  assert string.contains(rendered, "28 quests a creature gives")
    as "and the total of the quests it counts"
  assert list.unique(list.map(expected, fn(entry) { entry.0 }))
    |> list.length
    == 10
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
          mark: Some(4),
        ),
        Standing(
          creature_id: 21,
          name: "Hollow Warden",
          world_id: 7,
          x: 300.0,
          z: 400.0,
          quests: [7],
          mark: None,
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

pub fn the_list_prints_location_1_of_n_after_a_marked_quest_and_stand_and_nothing_after_a_one_position_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let plain = "the giver stands at the retail page's position"
  assert giver_class.standing_label(mark: None) == plain
    as "a quest of a one-position page has the plain label"
  assert giver_class.standing_label(mark: Some(4))
    == plain <> " [server guess: location 1 of 4]"
    as "a quest of a page of four locations names the guess and the count"
  // each same-name creature's line of the stands the list prints
  let listed =
    giver_class.render_namesakes(namesakes: planted_namesakes(), list_all: True)
  assert string.contains(
    listed,
    "- Hollow Warden (creature 20) at world 7, x 300.0, z 400.0: quests 5, 6 [server guess: location 1 of 4]\n",
  )
    as "a stand of a page of four locations ends with its mark"
  assert string.ends_with(
    listed,
    "- Hollow Warden (creature 21) at world 7, x 300.0, z 400.0: quests 7",
  )
    as "a stand of a page of one location ends with its quests and no mark"
  // each quest's line of the import's list, over the scene where two stands are marked (the
  // page of four locations) and one is not
  let report =
    retail_giver_import.report(
      done: support.done_of(inputs: support.mixed()),
      list_all: True,
      dry_run: True,
    )
  let lines = string.split(report, "\n")
  list.each(
    [
      #(support.quest_id, support.giver, Some(4)),
      #(support.second_quest_id, support.namesake, Some(4)),
      #(support.third_quest_id, support.second_anchor, None),
      #(support.fourth_quest_id, support.giver, Some(4)),
      #(support.fifth_quest_id, support.second_anchor, None),
    ],
    fn(quest) {
      let line =
        "quest "
        <> int.to_string(quest.0)
        <> ": "
        <> giver_class.standing_label(mark: quest.2)
        <> " (creature "
        <> int.to_string(quest.1)
        <> ")"
      assert list.contains(lines, line) as { "the list has the line " <> line }
    },
  )
  assert list.count(lines, string.contains(_, "[server guess: location 1 of 4]"))
    == 3 + 2
    as "the marks are on the 3 marked quests' lines and the 2 marked stands' lines, and on no other"
  // a part's line carries the mark of the stand that serves it: here quest 3172, whose giver
  // stands unmarked, talks to the creature of four locations
  let talk =
    retail_giver_spawn.Need(
      role: retail_giver_spawn.Talk(1),
      quest: retail_giver_spawn.Quest(
        ..support.quest(),
        id: support.third_quest_id,
        creatures: [support.giver],
      ),
    )
  let with_need =
    retail_giver_import.report(
      done: support.done_of(
        inputs: retail_giver_spawn.Inputs(..support.mixed(), needs: [talk]),
      ),
      list_all: True,
      dry_run: True,
    )
  assert list.contains(
    string.split(with_need, "\n"),
    "quest 3172 talk objective 1: stands [server guess: location 1 of 4] (creature 9611)",
  )
    as "a need's line names the guess as a giver's does"
}

pub fn the_coverage_run_counts_marked_and_unmarked_stands_in_its_giver_line_test() -> Nil {
  use <- owned_test.run(60_000)
  // two stands are marked (3 quests) and one is not (2 quests), over the scene of one page of
  // four locations and one of one
  let done = support.done_of(inputs: support.mixed())
  let rendered = giver_class.render(plan: done.plan)
  assert string.contains(
    rendered,
    "- the giver stands at the retail page's position: 5 quests\n  - marked (a server guess, location 1 of N): 3 quests, 2 stands\n  - unmarked (the page lists one location): 2 quests, 1 stands\n",
  )
    as "the standing quests are counted, then split into the marked stands' and the unmarked stands'"
  assert string.contains(rendered, "5 quests a creature gives")
    as "and the total counts each quest once"
}
