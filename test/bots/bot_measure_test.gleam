//// The bot measure's rules (`bot_measure`): which rows it runs and how a run is held to
//// the committed baseline. Expected values come from these places.
//// - The rows are the enabled CharacterCreation rows of start 4 (PreTutorial, the Novice
////   start), race 1, sex 1: each class of `Class.enumName` (1 Warrior, 2 Engineer, 3 ESPer,
////   4 Medic, 5 Stalker, 7 Spellslinger) once for each faction, 166 the Dominion and 167 the
////   Exile (`start_place`).
//// - A run is held to its row's own route: more checkpoints than the baseline holds is a
////   gain to record, fewer is a regression, and the same count with another way of ending
////   is a change; a route of another name is not comparable.

import bots/bot_measure.{Entered, Finished, Landed, Measured, Row, Stopped}
import bots/game_client
import bots/quest_plan.{Aside}
import bots/tutorial_bot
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
import support/tutorial_bot_support
import tools/owned_test

fn medic(reached reached: Int) -> bot_measure.Measured {
  Measured(
    key: "Medic Exile",
    route: "tutorial_script",
    reached:,
    ended: Finished,
    level: 1,
    last_quest: 0,
    after_landing: 0,
    stood_in: 0,
    set_aside: [],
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
    level: 1,
    last_quest: 0,
    after_landing: 0,
    stood_in: 0,
    set_aside: [],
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
  let dominion = fn(level, after_landing, set_aside) {
    Measured(
      ..medic(reached: 56),
      key: "Warrior Dominion",
      route: "dominion_tutorial_script",
      level:,
      last_quest: 8964,
      after_landing:,
      set_aside:,
    )
  }
  let more_quests =
    bot_measure.describe_mismatch(bot_measure.Gain(
      baseline: dominion(3, 9, [
        Aside(quest_id: 8967, slot: None, reason: "no unit of Creature2 51101"),
      ]),
      measured: dominion(4, 12, [
        Aside(
          quest_id: 5868,
          slot: None,
          reason: "no spawn row of Creature2 26072 or 26199",
        ),
        Aside(quest_id: 5867, slot: Some(0), reason: "type 22"),
      ]),
    ))
  assert string.contains(
    more_quests,
    "Warrior Dominion\tdominion_tutorial_script\t56\tfinished\t4\t8964\t12\t0\t5868:-:no spawn row of Creature2 26072 or 26199 | 5867:0:type 22",
  )
    as {
      "the line records the level, the quests played and the asides: "
      <> more_quests
    }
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
  // A baseline line of the eight columns written before the stood-in column does not parse,
  // and the failure holds the line, so a baseline never read as nine columns is not
  // compared.
  let eight =
    "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5\t3667:0:a step with no action"
  assert bot_measure.parse_baseline(eight <> "\n")
    == Error(bot_measure.BadLine(eight))
    as "an eight-field line fails to parse and the failure names the line"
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
  // The same checkpoint and the same stop with another list of quests set aside: the quests the
  // bot could not play are part of what the baseline holds, so the run is changed, and the
  // failure shows both lists as the baseline line holds them.
  let before = [
    Aside(quest_id: 3667, slot: Some(0), reason: "a step with no action"),
  ]
  let after = [
    Aside(quest_id: 5868, slot: None, reason: "no spawn row of Creature2 26072"),
  ]
  let baseline = Measured(..baseline, set_aside: before)
  let measured = Measured(..baseline, set_aside: after)
  assert bot_measure.compare_row(baseline:, measured:)
    == Error(bot_measure.Changed(baseline:, measured:))
    as "another list of quests set aside fails"
  let text =
    bot_measure.describe_mismatch(bot_measure.Changed(baseline:, measured:))
  assert string.contains(text, "3667:0:a step with no action")
    && string.contains(text, "5868:-:no spawn row of Creature2 26072")
    as { "the failure shows both lists: " <> text }
  assert bot_measure.compare_row(baseline:, measured: baseline) == Ok(Nil)
    as "the same list passes"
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
      bot_measure.chain_quest(10_521, objectives: [0, 1, 2, 3, 4], ends: 3),
      bot_measure.chain_quest(10_532, objectives: [0, 1, 2, 3, 4], ends: 3),
      bot_measure.chain_quest(10_524, objectives: [0, 1, 2, 3, 4, 5], ends: 3),
      bot_measure.chain_quest(10_533, objectives: [0], ends: 3),
      bot_measure.chain_quest(10_526, objectives: [0, 1, 2, 3, 4, 5], ends: 3),
      bot_measure.chain_quest(10_541, objectives: [1, 2], ends: 3),
      bot_measure.chain_quest(10_522, objectives: [0, 1, 2], ends: 3),
      bot_measure.chain_quest(10_523, objectives: [0, 1, 2, 3, 4], ends: 3),
      bot_measure.chain_quest(10_530, objectives: [0, 1, 2], ends: 2),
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

/// A Medic Exile run that reached all 56 checkpoints, with the columns past the landing.
fn past_the_landing(
  level level: Int,
  last_quest last_quest: Int,
  after_landing after_landing: Int,
  ended ended: bot_measure.Ended,
) -> bot_measure.Measured {
  Measured(..medic(reached: 56), level:, last_quest:, after_landing:, ended:)
}

pub fn a_run_is_less_far_by_checkpoints_then_quests_finished_after_the_landing_test() -> Nil {
  use <- owned_test.run(5000)
  // Decision 2026-12-02: once the checkpoints are equal, a quest finished after the landing
  // is progress.
  let baseline =
    past_the_landing(
      level: 3,
      last_quest: 3741,
      after_landing: 5,
      ended: Finished,
    )
  let stopped = Stopped(reason: "no spawn row of Creature2 12737")
  let cases = [
    #(
      Measured(..baseline, reached: 55, after_landing: 9),
      Error(bot_measure.Regression(
        baseline:,
        measured: Measured(..baseline, reached: 55, after_landing: 9),
      )),
      "fewer checkpoints, whatever follows",
    ),
    #(
      Measured(..baseline, after_landing: 4),
      Error(bot_measure.Regression(
        baseline:,
        measured: Measured(..baseline, after_landing: 4),
      )),
      "equal checkpoints and fewer quests after the landing",
    ),
    #(
      Measured(..baseline, level: 4),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, level: 4),
      )),
      "equal checkpoints and quests and another level",
    ),
    #(
      Measured(..baseline, last_quest: 3480),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, last_quest: 3480),
      )),
      "another last quest",
    ),
    #(
      Measured(..baseline, ended: stopped),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, ended: stopped),
      )),
      "another stop",
    ),
    #(baseline, Ok(Nil), "equal in everything"),
    #(
      Measured(..baseline, after_landing: 6),
      Error(bot_measure.Gain(
        baseline:,
        measured: Measured(..baseline, after_landing: 6),
      )),
      "more quests after the landing",
    ),
    #(
      Measured(..baseline, route: "dominion_tutorial_script", after_landing: 9),
      Error(bot_measure.NotComparable(
        baseline:,
        measured: Measured(
          ..baseline,
          route: "dominion_tutorial_script",
          after_landing: 9,
        ),
      )),
      "another route name",
    ),
  ]
  list.each(cases, fn(row) {
    let #(measured, expected, why) = row
    assert bot_measure.compare_row(baseline:, measured:) == expected as why
  })
  let gain = Measured(..baseline, after_landing: 6)
  let text =
    bot_measure.describe_mismatch(bot_measure.Gain(baseline:, measured: gain))
  assert string.contains(text, "\t3\t3741\t6")
    as {
      "the line printed for a gain holds the level, last quest and quests: "
      <> text
    }
}

pub fn the_baseline_lines_hold_level_last_quest_and_the_stop_test() -> Nil {
  use <- owned_test.run(5000)
  let finished =
    Measured(
      ..past_the_landing(
        level: 3,
        last_quest: 3741,
        after_landing: 5,
        ended: Finished,
      ),
      stood_in: 2,
      set_aside: [
        Aside(
          quest_id: 3667,
          slot: Some(0),
          reason: "quest 3667 slot 0 is an objective of type 5, which the bot has no action for",
        ),
        Aside(
          quest_id: 5868,
          slot: None,
          reason: "no spawn row of Creature2 26072",
        ),
      ],
    )
  let stopped =
    Measured(
      ..finished,
      ended: Stopped(reason: "10528: turn in at 53532 or 53533"),
      set_aside: [],
    )
  let text =
    bot_measure.baseline_line(finished)
    <> "\n"
    <> bot_measure.baseline_line(stopped)
    <> "\n"
  assert bot_measure.baseline_line(finished)
    == "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5\t2\t3667:0:quest 3667 slot 0 is an objective of type 5, which the bot has no action for | 5868:-:no spawn row of Creature2 26072"
    as "the nine columns come after the ending, in order: level, last quest, quests played after the landing, quests stood in, the quests set aside as quest, slot (a dash for none) and reason"
  assert string.ends_with(bot_measure.baseline_line(stopped), "\t5\t2\tnone")
    as "a run that set nothing aside holds the word none"
  assert bot_measure.parse_baseline(text) == Ok([finished, stopped])
    as "the lines round-trip"
  assert bot_measure.parse_baseline(
      "Medic Exile\ttutorial_script\t56\tfinished\n",
    )
    == Error(bot_measure.BadLine("Medic Exile\ttutorial_script\t56\tfinished"))
    as "a line of the old four columns is refused"
}

pub fn a_run_that_set_quests_aside_prints_them_in_its_baseline_line_and_compares_by_quests_finished_test() -> Nil {
  use <- owned_test.run(5000)
  let aside = [
    Aside(quest_id: 3667, slot: Some(0), reason: "a step with no action"),
    Aside(quest_id: 5868, slot: None, reason: "no spawn row of Creature2 26072"),
  ]
  let baseline =
    Measured(
      ..past_the_landing(
        level: 3,
        last_quest: 3741,
        after_landing: 5,
        ended: Finished,
      ),
      stood_in: 2,
      set_aside: aside,
    )
  // The line holds the list in the ninth column and reads back as it was written, in order.
  assert bot_measure.parse_baseline(bot_measure.baseline_line(baseline) <> "\n")
    == Ok([baseline])
    as "the ninth column round-trips, quest, slot and reason of each, in order"
  let reversed = Measured(..baseline, set_aside: list.reverse(aside))
  assert bot_measure.parse_baseline(bot_measure.baseline_line(reversed) <> "\n")
    == Ok([reversed])
    as "the order is kept"
  assert bot_measure.parse_baseline(
      "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5\n",
    )
    == Error(bot_measure.BadLine(
      "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5",
    ))
    as "a line of the old seven columns is refused"
  let cases = [
    #(
      Measured(..baseline, stood_in: 3),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, stood_in: 3),
      )),
      "the same quests played with more quests stood in is a change, not a gain",
    ),
    #(
      Measured(..baseline, stood_in: 1),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, stood_in: 1),
      )),
      "the same quests played with fewer quests stood in is a change, not a regression",
    ),
    #(
      Measured(..baseline, set_aside: [
        Aside(quest_id: 3480, slot: None, reason: "stuck"),
      ]),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, set_aside: [
          Aside(quest_id: 3480, slot: None, reason: "stuck"),
        ]),
      )),
      "the same checkpoints and quests with another list",
    ),
    #(
      Measured(..baseline, set_aside: []),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, set_aside: []),
      )),
      "the same checkpoints and quests with no quest set aside",
    ),
    #(
      Measured(..baseline, after_landing: 4),
      Error(bot_measure.Regression(
        baseline:,
        measured: Measured(..baseline, after_landing: 4),
      )),
      "fewer quests with the same list",
    ),
    #(
      Measured(..baseline, after_landing: 4, set_aside: []),
      Error(bot_measure.Regression(
        baseline:,
        measured: Measured(..baseline, after_landing: 4, set_aside: []),
      )),
      "fewer quests whatever the list",
    ),
    #(
      Measured(..baseline, after_landing: 6, set_aside: []),
      Error(bot_measure.Gain(
        baseline:,
        measured: Measured(..baseline, after_landing: 6, set_aside: []),
      )),
      "more quests whatever the list",
    ),
    #(baseline, Ok(Nil), "the same quests and the same list"),
  ]
  list.each(cases, fn(row) {
    let #(measured, expected, why) = row
    assert bot_measure.compare_row(baseline:, measured:) == expected as why
  })
  let gain = Measured(..baseline, after_landing: 6, set_aside: aside)
  let text =
    bot_measure.describe_mismatch(bot_measure.Gain(baseline:, measured: gain))
  assert string.contains(
    text,
    "\t3\t3741\t6\t2\t3667:0:a step with no action | 5868:-:no spawn row of Creature2 26072",
  )
    as { "the line to record holds the new column: " <> text }
}

pub fn the_baseline_line_keeps_the_death_count_and_compares_by_quests_finished_test() -> Nil {
  use <- owned_test.run(5000)
  // The stop of a bot whose unit died three times on one quest (`tutorial_bot.RepeatedDeath`)
  // is recorded in its words, which name the quest, the killer and the count.
  let reason =
    tutorial_bot.describe(stop: tutorial_bot.RepeatedDeath(
      quest_id: Some(3480),
      deaths: 3,
      killer: Some(tutorial_bot.Killer(unit_id: 584, creature_id: Some(51_126))),
    ))
  let baseline =
    past_the_landing(
      level: 3,
      last_quest: 3480,
      after_landing: 2,
      ended: Stopped(reason:),
    )
  assert string.contains(
    bot_measure.baseline_line(baseline),
    "the bot's unit died 3 times on quest 3480, last struck by unit 584 of Creature2 51126",
  )
    as {
      "the line keeps the count, the quest and the killer: "
      <> bot_measure.baseline_line(baseline)
    }
  assert bot_measure.parse_baseline(bot_measure.baseline_line(baseline) <> "\n")
    == Ok([baseline])
    as "the line round-trips with the stop that names the death count"
  // Fewer quests finished after the landing is less far whatever the stop; more is a gain.
  let other_stop = Stopped(reason: "no spawn row of Creature2 12737")
  let cases = [
    #(Measured(..baseline, after_landing: 1), "Regression", "fewer, same stop"),
    #(
      Measured(..baseline, after_landing: 1, ended: Finished),
      "Regression",
      "fewer, and finished",
    ),
    #(
      Measured(..baseline, after_landing: 1, ended: other_stop),
      "Regression",
      "fewer, another stop",
    ),
    #(Measured(..baseline, after_landing: 3), "Gain", "more, same stop"),
    #(
      Measured(..baseline, after_landing: 3, ended: Finished),
      "Gain",
      "more, and finished",
    ),
    #(
      Measured(..baseline, after_landing: 3, ended: other_stop),
      "Gain",
      "more, another stop",
    ),
  ]
  list.each(cases, fn(row) {
    let #(measured, expected, why) = row
    let kind = case bot_measure.compare_row(baseline:, measured:) {
      Error(bot_measure.Regression(..)) -> "Regression"
      Error(bot_measure.Gain(..)) -> "Gain"
      Error(bot_measure.Changed(..)) -> "Changed"
      Error(bot_measure.NotComparable(..)) -> "NotComparable"
      Ok(Nil) -> "equal"
    }
    assert kind == expected as { why <> ": " <> kind }
  })
}

pub fn the_levels_and_the_last_quest_come_from_the_frames_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x938 stat 10 is the level (`game_client.LevelIs`); only the bot's own unit counts, the
  // unit of the player the entry's 0x262 creates. 0x35C state 3 tells a quest Completed.
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    )
  let own = game_client.unit_create_player_in(frames: entry).unit_id
  let frames =
    list.flatten([
      [quest_plan_support.entered_world()],
      entry,
      [
        quest_plan_support.level_told(unit: own, level: 1),
        quest_plan_support.told(quest: 10_513, state: 3),
        quest_plan_support.entered_world(),
        quest_plan_support.told(quest: 10_528, state: 3),
        quest_plan_support.level_told(unit: own, level: 2),
        quest_plan_support.level_told(unit: own + 1, level: 9),
        quest_plan_support.told(quest: 3479, state: 3),
        quest_plan_support.told(quest: 3479, state: 3),
        quest_plan_support.told(quest: 3480, state: 1),
      ],
    ])
  assert bot_measure.level_reached(frames:) == 2
    as "the last level told of the bot's own unit, not another unit's"
  assert bot_measure.last_quest(frames:) == 3479
    as "the last quest told Completed, not one told Accepted"
  assert bot_measure.finished_after_landing(frames:, stood_in: fn(_) { False })
    == bot_measure.Finishes(played: 2, stood_in: 0)
    as "10528 and 3479 after the landing's 0xAD, 3479 once"
  assert bot_measure.finished_after_landing(frames: entry, stood_in: fn(_) {
      False
    })
    == bot_measure.Finishes(played: 0, stood_in: 0)
    as "no landing, none after it"
}

pub fn a_run_counts_a_quest_of_stand_in_slots_alone_in_the_stood_in_column_and_not_as_played_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x35C state 3 tells a quest Completed; the landing is the second 0xAD, so a quest told
  // before it counts in neither column. A quest is stood in when `stood_in` says so; the
  // column only counts what the server told Completed.
  let stood_in = fn(quest_id) { quest_id == 3781 }
  let done = fn(quest) { quest_plan_support.told(quest:, state: 3) }
  let after_the_landing = fn(told) {
    list.flatten([
      [quest_plan_support.entered_world(), quest_plan_support.entered_world()],
      told,
    ])
  }
  let cases = [
    #(
      after_the_landing([done(3781)]),
      bot_measure.Finishes(played: 0, stood_in: 1),
      "a stood-in quest completed after the landing is in the stood-in column alone",
    ),
    #(
      after_the_landing([done(3667)]),
      bot_measure.Finishes(played: 1, stood_in: 0),
      "a played quest completed after the landing is in the played column",
    ),
    #(
      after_the_landing([done(3781), done(3667), done(3781), done(3667)]),
      bot_measure.Finishes(played: 1, stood_in: 1),
      "a quest told Completed twice counts once, in its own column",
    ),
    #(
      [
        quest_plan_support.entered_world(),
        done(3781),
        done(3667),
        quest_plan_support.entered_world(),
      ],
      bot_measure.Finishes(played: 0, stood_in: 0),
      "a quest completed before the landing is in neither column",
    ),
  ]
  list.each(cases, fn(row) {
    let #(frames, expected, why) = row
    assert bot_measure.finished_after_landing(frames:, stood_in:) == expected
      as why
  })
}
