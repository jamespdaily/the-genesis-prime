//// The bot measure's rules (`bot_measure`): which rows it runs and how a run is held to
//// the committed baseline. Expected values come from these places.
//// - The rows are the enabled CharacterCreation rows of start 4 (PreTutorial, the Novice
////   start), race 1, sex 1: each class of `Class.enumName` (1 Warrior, 2 Engineer, 3 ESPer,
////   4 Medic, 5 Stalker, 7 Spellslinger) once for each faction, 166 the Dominion and 167 the
////   Exile (`start_place`).
//// - A run is held to its row's own route: more checkpoints than the baseline holds is a
////   gain to record, fewer is a regression, and the same count with another way of ending
////   is a change; a route of another name is not comparable.

import bots/bot_measure.{
  type Checkpoint, Entered, Finished, Landed, Measured, ObjectiveCredited,
  QuestTold, Row, Stopped,
}
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/platform/socket/frame.{Frame}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import support/fixture_tables
import support/game_wire_support
import support/quest_plan_support
import tools/owned_test

fn medic(reached reached: Int) -> bot_measure.Measured {
  Measured(
    key: "Medic Exile",
    route: "tutorial_script",
    reached:,
    ended: Finished,
  )
}

fn warrior(
  reached reached: Int,
  reason reason: String,
) -> bot_measure.Measured {
  Measured(
    key: "Warrior Exile",
    route: "tutorial_script",
    reached:,
    ended: Stopped(reason:),
  )
}

fn the_twelve() -> List(bot_measure.Row) {
  [
    Row(key: "Medic Exile", creation_id: 477, class_id: 4, faction_id: 167),
    Row(key: "Warrior Exile", creation_id: 466, class_id: 1, faction_id: 167),
  ]
}

pub fn a_row_that_passes_fewer_checkpoints_of_its_route_is_a_regression_test() -> Nil {
  use <- owned_test.run(5000)
  let other_route = Measured(..medic(reached: 9), route: "another_script")
  let fewer_of_another_route =
    Measured(..medic(reached: 3), route: "another_script")
  let cases = [
    #(
      medic(reached: 9),
      medic(reached: 8),
      Error(bot_measure.Regression(
        baseline: medic(reached: 9),
        measured: medic(reached: 8),
      )),
      "fewer checkpoints",
    ),
    #(medic(reached: 9), medic(reached: 9), Ok(Nil), "the same checkpoints"),
    #(
      medic(reached: 9),
      other_route,
      Error(bot_measure.NotComparable(
        baseline: medic(reached: 9),
        measured: other_route,
      )),
      "a route of another name is not comparable",
    ),
    #(
      medic(reached: 9),
      fewer_of_another_route,
      Error(bot_measure.NotComparable(
        baseline: medic(reached: 9),
        measured: fewer_of_another_route,
      )),
      "fewer checkpoints of another route are still not comparable",
    ),
  ]
  list.each(cases, fn(row) {
    let #(baseline, measured, expected, why) = row
    assert bot_measure.compare_row(baseline:, measured:) == expected as why
  })
  assert string.contains(
    bot_measure.describe_mismatch(bot_measure.Regression(
      baseline: medic(reached: 9),
      measured: medic(reached: 8),
    )),
    "regression",
  )
    as "the failure names a regression"
}

pub fn a_gain_over_the_baseline_fails_with_the_line_to_record_test() -> Nil {
  use <- owned_test.run(5000)
  let gain = medic(reached: 11)
  assert bot_measure.compare_row(baseline: medic(reached: 9), measured: gain)
    == Error(bot_measure.Gain(baseline: medic(reached: 9), measured: gain))
    as "a gain fails: the clock is driven, so a gain is never chance"
  let text =
    bot_measure.describe_mismatch(bot_measure.Gain(
      baseline: medic(reached: 9),
      measured: gain,
    ))
  assert string.contains(text, "Medic Exile\ttutorial_script\t11\tfinished")
    as { "the failure holds the baseline line to commit: " <> text }
  let stopped_gain =
    bot_measure.describe_mismatch(bot_measure.Gain(
      baseline: warrior(reached: 1, reason: "slot 2 holds nothing"),
      measured: warrior(reached: 4, reason: "press 3 refused with result 7"),
    ))
  assert string.contains(
    stopped_gain,
    "Warrior Exile\ttutorial_script\t4\tstopped: press 3 refused with result 7",
  )
    as { "the line records the stop's reason: " <> stopped_gain }
}

pub fn a_missing_duplicate_or_unknown_baseline_row_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let warrior_row = warrior(reached: 1, reason: "slot 2 holds nothing")
  let cases = [
    #([medic(reached: 9), warrior_row], [], "a row all ok"),
    #(
      [medic(reached: 9)],
      ["Warrior Exile"],
      "a measured row the baseline lacks",
    ),
    #(
      [medic(reached: 9), warrior_row, warrior_row],
      ["Warrior Exile"],
      "a baseline row held twice",
    ),
    #(
      [
        medic(reached: 9),
        warrior_row,
        Measured(..warrior_row, key: "Bard Exile"),
      ],
      ["Bard Exile"],
      "a baseline row that is none of the twelve",
    ),
  ]
  list.each(cases, fn(row) {
    let #(baseline, named, why) = row
    let failures =
      bot_measure.compare(
        baseline:,
        measured: [medic(reached: 9), warrior_row],
        rows: the_twelve(),
      )
    assert list.length(failures) == list.length(named) as why
    list.each(named, fn(key) {
      assert list.any(failures, string.contains(_, key)) as why
    })
  })
  let failures =
    bot_measure.compare(
      baseline: [medic(reached: 9), warrior_row],
      measured: [medic(reached: 9)],
      rows: the_twelve(),
    )
  assert list.any(failures, string.contains(_, "Warrior Exile"))
    as "a row the run did not measure fails"
}

pub fn a_stop_at_the_same_checkpoint_with_another_reason_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let baseline = warrior(reached: 1, reason: "slot 2 holds nothing")
  let measured = warrior(reached: 1, reason: "press 3 refused with result 7")
  assert bot_measure.compare_row(baseline:, measured:)
    == Error(bot_measure.Changed(baseline:, measured:))
    as "the same checkpoint with another reason fails"
  let text =
    bot_measure.describe_mismatch(bot_measure.Changed(baseline:, measured:))
  assert string.contains(text, "slot 2 holds nothing")
    && string.contains(text, "press 3 refused with result 7")
    as { "the failure shows both reasons: " <> text }
  assert bot_measure.compare_row(baseline:, measured: baseline) == Ok(Nil)
    as "the same reason at the same checkpoint passes"
}

pub fn the_twelve_rows_are_the_enabled_start_4_race_1_sex_1_creation_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let creations = creation_table.all(fixture_tables.shared())
  let rows = bot_measure.rows(creations)
  let classes = [1, 2, 3, 4, 5, 7]
  let factions = [166, 167]
  let wanted =
    list.flat_map(classes, fn(class_id) {
      list.map(factions, fn(faction_id) { #(class_id, faction_id) })
    })
  assert list.sort(
      list.map(rows, fn(row) { #(row.class_id, row.faction_id) }),
      by: fn(left, right) {
        int.compare(left.0 * 1000 + left.1, right.0 * 1000 + right.1)
      },
    )
    == wanted
    as "each of the six classes once for each of the two factions"
  list.each(rows, fn(row) {
    let assert Ok(creation) =
      list.find(creations, fn(creation) { creation.id == row.creation_id })
      as "the row's creation id is a CharacterCreation row"
    assert creation.class_id == row.class_id
      && creation.faction_id == row.faction_id
      && creation.race_id == 1
      && creation.sex == 1
      && creation.enabled
      && creation.character_creation_start_enum == 4
      as "the row is an enabled start 4, race 1, sex 1 row of its class and faction"
  })
  assert list.length(list.unique(list.map(rows, fn(row) { row.key }))) == 12
    as "each row has a key of its own"
}

pub fn a_run_that_stopped_nowhere_is_finished_only_at_the_routes_last_checkpoint_test() -> Nil {
  use <- owned_test.run(5000)
  let last =
    list.length(bot_measure.route(faction_id: bot_measure.exile_faction))
  let cases = [
    #(last, None, Ok(Finished), "the last checkpoint reached and no stop"),
    #(
      last - 1,
      None,
      Error(bot_measure.NotLanded(reached: last - 1, of: last)),
      "no stop and the landing not reached is an execution failure, not a finish",
    ),
    #(
      2,
      Some("slot 2 holds nothing"),
      Ok(Stopped(reason: "slot 2 holds nothing")),
      "a stop is kept whatever it reached",
    ),
  ]
  list.each(cases, fn(row) {
    let #(reached, stopped, expected, why) = row
    assert bot_measure.ended(
        faction_id: bot_measure.exile_faction,
        reached:,
        stopped:,
      )
      == expected
      as why
  })
}

pub fn the_measures_conditions_line_names_every_planted_recharge_test() -> Nil {
  use <- owned_test.run(5000)
  // The first doc lines of the measure's test file state its conditions; each Spell4 whose
  // recharge the whole-server runs plant to 0 is named there, so the table is not read as
  // the client's recharge of the stuns.
  let assert Ok(text) = simplifile.read("test/root/game_wire_quest_test.gleam")
    as "the measure's test file reads"
  let conditions =
    string.split(text, "\n")
    |> list.take_while(fn(line) { string.starts_with(line, "////") })
    |> string.join("\n")
  list.each(game_wire_support.without_the_interrupters_recharge, fn(planted) {
    let #(_, spell4_id, _) = planted
    assert string.contains(conditions, int.to_string(spell4_id))
      as { "the conditions name Spell4 " <> int.to_string(spell4_id) }
  })
}

/// A quest of a route as the script reaches it: told Accepted, each slot credited, then told
/// in the state it ends in (2 Achieved, 3 Completed).
fn quest(
  quest_id: Int,
  slots slots: List(Int),
  ends ends: Int,
) -> List(Checkpoint) {
  list.flatten([
    [QuestTold(quest_id:, state: 1)],
    list.map(slots, fn(objective_index) {
      ObjectiveCredited(quest_id:, objective_index:)
    }),
    [QuestTold(quest_id:, state: ends)],
  ])
}

pub fn the_dominion_route_is_the_literal_list_of_its_quests_test() -> Nil {
  use <- owned_test.run(5000)
  // The nine quests of the Dominion's training chain, which the entry's grant of 10521
  // opens (Quest2 10521, preq_quest 0; each next quest names the one before it), with the
  // required slots of each as its Quest2 row and its objectives' flags give them (the
  // Exile route's rule), 10530 ending Achieved since the landing's own quest is the next,
  // then the landing at Levian Bay (WorldLocation2 42148, world 1387: the Veteran start of a
  // Dominion Cassian, a retail record in `start_place`).
  assert bot_measure.route(faction_id: bot_measure.dominion_faction)
    == list.flatten([
      [Entered],
      quest(10_521, slots: [0, 1, 2, 3, 4], ends: 3),
      quest(10_532, slots: [0, 1, 2, 3, 4], ends: 3),
      quest(10_524, slots: [0, 1, 2, 3, 4, 5], ends: 3),
      quest(10_533, slots: [0], ends: 3),
      quest(10_526, slots: [0, 1, 2, 3, 4, 5], ends: 3),
      quest(10_541, slots: [1, 2], ends: 3),
      quest(10_522, slots: [0, 1, 2], ends: 3),
      quest(10_523, slots: [0, 1, 2, 3, 4], ends: 3),
      quest(10_530, slots: [0, 1, 2], ends: 2),
      [Landed(1387)],
    ])
}

pub fn a_row_is_measured_against_its_factions_route_test() -> Nil {
  use <- owned_test.run(5000)
  // Quest 10521 is the first of the Dominion's route and no quest of the Exile's.
  let frames = [
    Frame(message_id: 0x01BC, body: <<>>),
    quest_plan_support.told(quest: 10_521, state: 1),
  ]
  assert bot_measure.reached(faction_id: bot_measure.dominion_faction, frames:)
    == 2
    as "the entry and the grant of 10521 are two checkpoints of the Dominion's route"
  assert bot_measure.reached(faction_id: bot_measure.exile_faction, frames:)
    == 1
    as "the Exile's route has only the entry among them"
  assert bot_measure.route_name(faction_id: bot_measure.exile_faction)
    == "tutorial_script"
    as "the Exile's baseline lines name the route they always did"
  assert bot_measure.route_name(faction_id: bot_measure.dominion_faction)
    != bot_measure.route_name(faction_id: bot_measure.exile_faction)
    as "a Dominion line is not comparable with an Exile's"
}
