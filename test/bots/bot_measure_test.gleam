//// The bot measure's rules (`bot_measure`): which rows it runs and how a run is held to
//// the committed baseline. Expected values come from these places.
//// - The rows are the enabled CharacterCreation rows of start 4 (PreTutorial, the Novice
////   start), race 1, sex 1: each class of `Class.enumName` (1 Warrior, 2 Engineer, 3 ESPer,
////   4 Medic, 5 Stalker, 7 Spellslinger) once for each faction, 166 the Dominion and 167 the
////   Exile (`start_place`).
//// - A run is held to its row's own route: more checkpoints than the baseline holds is a
////   gain to record, fewer is a regression, and the same count with another way of ending
////   is a change; a route of another name is not comparable.

import bots/aside_kind
import bots/bot_measure.{Entered, Finished, Landed, Measured, Row, Stopped}
import bots/game_client
import bots/quest_plan.{Aside}
import bots/refusal_kind
import bots/route_bot
import bots/route_bot/doors
import bots/route_bot/stops
import genesis_prime/character/quest/quest as quest_rule
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/platform/socket/frame.{Frame}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import simplifile
import support/fixture_tables
import support/game_wire_support
import support/number_support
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
        Aside(
          quest_id: 8967,
          slot: None,
          kind: aside_kind.NoUnitStands,
          reason: "no unit of Creature2 51101",
        ),
      ]),
      measured: dominion(4, 12, [
        Aside(
          quest_id: 5868,
          slot: None,
          kind: aside_kind.NoSpawnRow,
          reason: "no spawn row of Creature2 26072 or 26199",
        ),
        Aside(
          quest_id: 5867,
          slot: Some(0),
          kind: aside_kind.UnhandledObjective,
          reason: "type 22",
        ),
      ]),
    ))
  assert string.contains(
    more_quests,
    "Warrior Dominion\tdominion_tutorial_script\t56\tfinished\t4\t8964\t12\t0\t5868:-:no_spawn_row:no spawn row of Creature2 26072 or 26199 | 5867:0:unhandled_objective:type 22",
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
    Aside(
      quest_id: 3667,
      slot: Some(0),
      kind: aside_kind.UnhandledObjective,
      reason: "a step with no action",
    ),
  ]
  let after = [
    Aside(
      quest_id: 5868,
      slot: None,
      kind: aside_kind.NoSpawnRow,
      reason: "no spawn row of Creature2 26072",
    ),
  ]
  let baseline = Measured(..baseline, set_aside: before)
  let measured = Measured(..baseline, set_aside: after)
  assert bot_measure.compare_row(baseline:, measured:)
    == Error(bot_measure.Changed(baseline:, measured:))
    as "another list of quests set aside fails"
  let text =
    bot_measure.describe_mismatch(bot_measure.Changed(baseline:, measured:))
  assert string.contains(
      text,
      "3667:0:unhandled_objective:a step with no action",
    )
    && string.contains(
      text,
      "5868:-:no_spawn_row:no spawn row of Creature2 26072",
    )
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

/// The two halves of the measure, each with the faction's number and its name in the keys.
const halves = [
  #(bot_measure.exile_faction, "Exile"),
  #(bot_measure.dominion_faction, "Dominion"),
]

pub fn the_two_halves_hold_every_bot_row_once_six_of_each_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = bot_measure.rows(creation_table.all(fixture_tables.shared()))
  let exile = bot_measure.half(rows:, faction_id: bot_measure.exile_faction)
  let dominion =
    bot_measure.half(rows:, faction_id: bot_measure.dominion_faction)
  assert list.length(exile) == 6 && list.length(dominion) == 6
    as "each half is six rows"
  assert list.all(exile, fn(row) { row.faction_id == bot_measure.exile_faction })
    && list.all(dominion, fn(row) {
      row.faction_id == bot_measure.dominion_faction
    })
    as "a half holds the rows of its faction only"
  assert list.sort(list.append(exile, dominion), fn(left, right) {
      int.compare(left.creation_id, right.creation_id)
    })
    == rows
    as "the two halves are the twelve rows, each once"
  list.each([exile, dominion], fn(half) {
    assert list.sort(list.map(half, fn(row) { row.class_id }), int.compare)
      == [1, 2, 3, 4, 5, 7]
      as "a half holds each of the six classes once"
  })
}

pub fn a_half_holds_the_baseline_rows_and_the_medic_of_its_own_faction_only_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = bot_measure.rows(creation_table.all(fixture_tables.shared()))
  let baseline = committed_baseline()
  list.each(halves, fn(half) {
    let #(faction_id, name) = half
    let half_rows = bot_measure.half(rows:, faction_id:)
    let kept = bot_measure.restrict(runs: baseline, to: half_rows)
    assert list.length(kept) == 6
      as { name <> " keeps six rows of the baseline" }
    assert list.all(kept, fn(run) { string.ends_with(run.key, " " <> name) })
      as { name <> " keeps no baseline row of the other faction" }
    assert list.map(kept, fn(run) { run.key })
      == list.map(half_rows, fn(row) { row.key })
      as { name <> " keeps the baseline row of each of its rows, in order" }
    let medics = list.filter(half_rows, fn(row) { row.class_id == 4 })
    assert list.map(medics, fn(row) { row.key }) == ["Medic " <> name]
      as { name <> " holds the medic of its own faction and no other" }
    assert list.any(kept, fn(run) { run.key == "Medic " <> name })
      as { name <> " keeps its medic's baseline row" }
  })
}

pub fn the_blocked_lines_of_a_half_count_its_own_rows_and_equal_the_baselines_lines_of_those_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = bot_measure.rows(creation_table.all(fixture_tables.shared()))
  let baseline = committed_baseline()
  list.each(halves, fn(half) {
    let #(faction_id, name) = half
    let kept =
      bot_measure.restrict(
        runs: baseline,
        to: bot_measure.half(rows:, faction_id:),
      )
    let lines = bot_measure.blocked_table(bot_measure.blocked_by(kept))
    assert lines != [] as { name <> " has blocked lines" }
    list.each(lines, fn(line) {
      assert string.contains(line, "\trows ")
        && string.contains(line, " of 6\t")
        as { name <> " counts its own six rows: " <> line }
    })
    let by_name =
      list.filter(baseline, fn(run) { string.ends_with(run.key, " " <> name) })
    assert lines == bot_measure.blocked_table(bot_measure.blocked_by(by_name))
      as { name <> " has the lines of the baseline's rows of its faction" }
    let other = case name {
      "Exile" -> "Dominion"
      _ -> "Exile"
    }
    assert !list.any(lines, string.contains(_, other))
      as { name <> " names no row of the other faction" }
  })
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
    Frame(message_id: 0x01BC, body: <<>>),
    Frame(message_id: 0x01BC, body: <<>>),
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

/// Every Exile row's run may end on either side of the 4320 XP that level 5 needs
/// (`XpPerLevel`): the six rows play the same 17 quests for 3619 XP and 33 kills, and end at
/// 4305 XP with 686 kill XP (level 4) or a few more kills above it (the Medic's 4330, level 5),
/// so a kill more or less decides between 4 and 5. A marked guess pending Jim's yes: it
/// weakens the level column of the baseline for the Exile route, by the one rule for every
/// row of it. Any other gap between levels, and any Dominion row, is a change.
pub fn an_exile_row_may_end_on_either_side_of_level_5s_xp_and_no_other_gap_may_test() -> Nil {
  use <- owned_test.run(5000)
  let classes = [
    "Warrior Exile",
    "ESPer Exile",
    "Spellslinger Exile",
    "Engineer Exile",
    "Stalker Exile",
    "Medic Exile",
  ]
  list.each(classes, fn(key) {
    let at = fn(level) {
      Measured(
        ..past_the_landing(
          level:,
          last_quest: 3667,
          after_landing: 17,
          ended: Finished,
        ),
        key:,
      )
    }
    assert bot_measure.compare_row(baseline: at(4), measured: at(5)) == Ok(Nil)
      as { key <> ": a run ending at level 5 against a baseline of 4 passes" }
    assert bot_measure.compare_row(baseline: at(5), measured: at(4)) == Ok(Nil)
      as { key <> ": a run ending at level 4 against a baseline of 5 passes" }
    assert bot_measure.compare_row(baseline: at(4), measured: at(4)) == Ok(Nil)
      as { key <> ": the same level passes" }
    assert bot_measure.compare_row(baseline: at(4), measured: at(3))
      == Error(bot_measure.Changed(baseline: at(4), measured: at(3)))
      as { key <> ": a level below the edge is a change" }
    assert bot_measure.compare_row(baseline: at(5), measured: at(6))
      == Error(bot_measure.Changed(baseline: at(5), measured: at(6)))
      as { key <> ": a level above the edge is a change" }
    assert bot_measure.compare_row(baseline: at(5), measured: at(3))
      == Error(bot_measure.Changed(baseline: at(5), measured: at(3)))
      as { key <> ": two levels apart is a change" }
  })
  let dominion = fn(level) {
    Measured(
      ..past_the_landing(
        level:,
        last_quest: 3667,
        after_landing: 17,
        ended: Finished,
      ),
      key: "Medic Dominion",
      route: bot_measure.route_name(faction_id: bot_measure.dominion_faction),
    )
  }
  assert bot_measure.compare_row(baseline: dominion(4), measured: dominion(5))
    == Error(bot_measure.Changed(baseline: dominion(4), measured: dominion(5)))
    as "a Dominion row's level is held exactly"
}

/// A run written as its baseline line and read back.
fn read_back(run: bot_measure.Measured) -> List(bot_measure.Measured) {
  let assert Ok(line) = bot_measure.baseline_line(run)
    as "the run's words can be written"
  let assert Ok(runs) = bot_measure.parse_baseline(line <> "\n")
    as { "the line reads back: " <> line }
  runs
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
          kind: aside_kind.UnhandledObjective,
          reason: "quest 3667 slot 0 is an objective of type 5, which the bot has no action for",
        ),
        Aside(
          quest_id: 5868,
          slot: None,
          kind: aside_kind.NoSpawnRow,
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
  let assert Ok(finished_line) = bot_measure.baseline_line(finished)
  let assert Ok(stopped_line) = bot_measure.baseline_line(stopped)
  let text = finished_line <> "\n" <> stopped_line <> "\n"
  assert finished_line
    == "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5\t2\t3667:0:unhandled_objective:quest 3667 slot 0 is an objective of type 5, which the bot has no action for | 5868:-:no_spawn_row:no spawn row of Creature2 26072"
    as "the nine columns come after the ending, in order: level, last quest, quests played after the landing, quests stood in, the quests set aside as quest, slot (a dash for none), kind and reason"
  assert string.ends_with(stopped_line, "\t5\t2\tnone")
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
    Aside(
      quest_id: 3667,
      slot: Some(0),
      kind: aside_kind.UnhandledObjective,
      reason: "a step with no action",
    ),
    Aside(
      quest_id: 5868,
      slot: None,
      kind: aside_kind.NoSpawnRow,
      reason: "no spawn row of Creature2 26072",
    ),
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
  assert read_back(baseline) == [baseline]
    as "the ninth column round-trips, quest, slot, kind and reason of each, in order"
  let reversed = Measured(..baseline, set_aside: list.reverse(aside))
  assert read_back(reversed) == [reversed] as "the order is kept"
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
        Aside(
          quest_id: 3480,
          slot: None,
          kind: aside_kind.StuckAfterTheLanding,
          reason: "stuck",
        ),
      ]),
      Error(bot_measure.Changed(
        baseline:,
        measured: Measured(..baseline, set_aside: [
          Aside(
            quest_id: 3480,
            slot: None,
            kind: aside_kind.StuckAfterTheLanding,
            reason: "stuck",
          ),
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
    "\t3\t3741\t6\t2\t3667:0:unhandled_objective:a step with no action | 5868:-:no_spawn_row:no spawn row of Creature2 26072",
  )
    as { "the line to record holds the new column: " <> text }
}

pub fn the_baseline_line_keeps_the_death_count_and_compares_by_quests_finished_test() -> Nil {
  use <- owned_test.run(5000)
  // The stop of a bot whose unit died three times on one quest (`stops.RepeatedDeath`)
  // is recorded in its words, which name the quest, the killer and the count.
  let reason =
    stops.describe(stop: stops.RepeatedDeath(
      quest_id: Some(3480),
      deaths: 3,
      killer: Some(stops.Killer(unit_id: 584, creature_id: Some(51_126))),
    ))
  let baseline =
    past_the_landing(
      level: 3,
      last_quest: 3480,
      after_landing: 2,
      ended: Stopped(reason:),
    )
  let assert Ok(line) = bot_measure.baseline_line(baseline)
  assert string.contains(
    line,
    "the bot's unit died 3 times on quest 3480, last struck by unit 584 of Creature2 51126",
  )
    as { "the line keeps the count, the quest and the killer: " <> line }
  assert read_back(baseline) == [baseline]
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

/// A quest set aside, for the baseline entries these tests write and read.
fn aside(
  quest_id quest_id: Int,
  slot slot: Option(Int),
  kind kind: aside_kind.Kind,
  reason reason: String,
) -> quest_plan.Aside {
  Aside(quest_id:, slot:, kind:, reason:)
}

/// A run of the Medic Exile row that finished, with these quests set aside.
fn medic_setting_aside(
  set_aside: List(quest_plan.Aside),
) -> bot_measure.Measured {
  Measured(..medic(reached: 56), set_aside:)
}

/// A baseline line of the nine fields, with this last field.
fn baseline_line_with(entry entry: String) -> String {
  "Medic Exile\ttutorial_script\t56\tfinished\t3\t3741\t5\t2\t" <> entry
}

fn committed_baseline() -> List(bot_measure.Measured) {
  let assert Ok(text) = simplifile.read("test/fixture/bot_measure/baseline.tsv")
    as "the committed baseline is readable"
  let assert Ok(baseline) = bot_measure.parse_baseline(text)
    as "the committed baseline parses"
  baseline
}

pub fn a_baseline_entry_with_its_kind_reads_back_as_written_test() -> Nil {
  use <- owned_test.run(5000)
  // An entry is `quest:slot:kind:words`, the slot a dash for none. The words may hold a colon,
  // so the reader takes the kind between the third and the fourth colon and the rest as words.
  let slot_of = fn(index) {
    case int.is_even(index) {
      True -> Some(index)
      False -> None
    }
  }
  let words_of = fn(kind) {
    "words of " <> aside_kind.name(kind:) <> ": and a colon"
  }
  let entries =
    list.index_map(aside_kind.all(), fn(kind, index) {
      aside(
        quest_id: 7000 + index,
        slot: slot_of(index),
        kind:,
        reason: words_of(kind),
      )
    })
  let run = medic_setting_aside(entries)
  let assert Ok(line) = bot_measure.baseline_line(run)
  let written =
    list.index_map(aside_kind.all(), fn(kind, index) {
      int.to_string(7000 + index)
      <> ":"
      <> option.unwrap(option.map(slot_of(index), int.to_string), or: "-")
      <> ":"
      <> aside_kind.name(kind:)
      <> ":"
      <> words_of(kind)
    })
  assert string.ends_with(line, "\t" <> string.join(written, " | "))
    as { "the line holds each entry as quest, slot, kind and words: " <> line }
  assert list.take(written, 2)
    == [
      "7000:0:no_giver:words of no_giver: and a colon",
      "7001:-:unhandled_objective:words of unhandled_objective: and a colon",
    ]
    as "an entry is quest, slot, kind and words, the slot a dash for none"
  assert read_back(run) == [run]
    as "each of the kinds, and words with a colon, read back as written"
  list.each(aside_kind.all(), fn(kind) {
    assert aside_kind.named(name: aside_kind.name(kind:)) == Ok(kind)
      as { "the name of " <> aside_kind.name(kind:) <> " reads back" }
  })
}

pub fn a_baseline_entry_with_an_unknown_kind_or_a_missing_field_is_a_baseline_error_test() -> Nil {
  use <- owned_test.run(5000)
  let cases = [
    #("3667:0:no_such_kind:words", "a kind that is none of the kinds"),
    #("3667:0:NO_GIVER:words", "a kind name in another case"),
    #(
      "3667:0:a step with no action",
      "an entry of the old format, quest, slot and words with no kind",
    ),
    #("3667:0:no_giver", "an entry with a kind and no words field"),
    #("3667:0", "an entry with a quest and a slot only"),
    #("3667", "an entry with a quest only"),
    #("", "an entry with nothing"),
    #("abc:0:no_giver:words", "a quest that is no number"),
    #("3667:x:no_giver:words", "a slot that is neither a number nor a dash"),
    #(
      "3667:0:no_giver:words | 5868:-:no_spawn_row",
      "a second entry with no words field",
    ),
    #(
      "3667:0:no_giver:words | 5868:-:no_such_kind:words",
      "a second entry with an unknown kind",
    ),
  ]
  list.each(cases, fn(row) {
    let #(entry, why) = row
    assert bot_measure.parse_baseline(baseline_line_with(entry) <> "\n")
      == Error(bot_measure.BadLine(baseline_line_with(entry)))
      as why
  })
}

pub fn a_reason_holding_a_separator_a_tab_or_a_newline_is_refused_when_the_entry_is_written_test() -> Nil {
  use <- owned_test.run(5000)
  // The line's entries are parted by ` | ` and its fields by a tab, and its lines by a newline,
  // so words holding one would read back as another entry, field or line.
  let clean =
    aside(
      quest_id: 3480,
      slot: None,
      kind: aside_kind.StuckAfterTheLanding,
      reason: "stuck",
    )
  let cases = [
    #("the step failed | then it stood", "the entry separator"),
    #("the step\tfailed", "a tab"),
    #("the step\nfailed", "a newline"),
    #("a step |", "words ending in the separator's bar"),
  ]
  list.each(cases, fn(row) {
    let #(words, why) = row
    let unwritable =
      aside(
        quest_id: 3667,
        slot: Some(0),
        kind: aside_kind.UnhandledObjective,
        reason: words,
      )
    // The refused words are named wherever they stand in the list, and the table refuses them
    // as the baseline line does.
    let expected =
      Error(bot_measure.UnwritableWords(quest_id: 3667, words: words))
    assert bot_measure.baseline_line(medic_setting_aside([unwritable]))
      == expected
      as { why <> ": the baseline line refuses it" }
    assert bot_measure.baseline_line(medic_setting_aside([clean, unwritable]))
      == expected
      as { why <> ": a later entry is refused too" }
    assert bot_measure.table([medic_setting_aside([clean, unwritable])])
      == expected
      as { why <> ": the table refuses it" }
  })
  // The words of the stop a run ends in stand in the ending's field, so a tab or a newline in
  // them parts the line's fields or its lines the same way, and the baseline line and the table
  // refuse them. ` | ` parts no field there, so it is no case.
  list.each(
    [
      #("the step\tfailed", "a tab in a stop"),
      #("the step\nfailed", "a newline in a stop"),
    ],
    fn(row) {
      let #(words, why) = row
      let stopped =
        Measured(..medic_setting_aside([clean]), ended: Stopped(reason: words))
      let expected = Error(bot_measure.UnwritableEnding(words:))
      assert bot_measure.baseline_line(stopped) == expected
        as { why <> ": the baseline line refuses it" }
      assert bot_measure.table([stopped]) == expected
        as { why <> ": the table refuses it" }
    },
  )
  // Only ` | ` parts entries: a bar with no space beside it is words, and writes and reads back.
  let bar =
    medic_setting_aside([
      aside(
        quest_id: 3667,
        slot: Some(0),
        kind: aside_kind.UnhandledObjective,
        reason: "a|b and c |d",
      ),
    ])
  assert read_back(bar) == [bar] as "a bar with no spaces around it is words"
}

pub fn the_same_words_under_another_kind_compare_as_changed_test() -> Nil {
  use <- owned_test.run(5000)
  let held = fn(kind) {
    medic_setting_aside([
      aside(
        quest_id: 5868,
        slot: None,
        kind:,
        reason: "no spawn row of Creature2 26072",
      ),
    ])
  }
  let baseline = held(aside_kind.NoSpawnRow)
  let measured = held(aside_kind.NoUnitStands)
  assert bot_measure.compare_row(baseline:, measured:)
    == Error(bot_measure.Changed(baseline:, measured:))
    as "the same quest, slot and words under another kind is a change"
  assert bot_measure.compare_row(
      baseline:,
      measured: held(aside_kind.NoSpawnRow),
    )
    == Ok(Nil)
    as "the same kind passes"
}

/// A kind of quests set aside in this many rows, for the ranking tests: the rows are named
/// by number, the quests are these.
fn kind_blocked(
  kind kind: aside_kind.Kind,
  rows rows: Int,
  quests quests: List(Int),
) -> bot_measure.KindBlocked {
  bot_measure.KindBlocked(kind:, rows: row_names(count: rows), quests:)
}

/// The names of this many rows, for the ranking tests: `Row 1`, `Row 2` and so on.
fn row_names(count count: Int) -> List(String) {
  list.index_map(list.repeat(Nil, count), fn(_, index) {
    "Row " <> int.to_string(index + 1)
  })
}

/// The kind each ranking line is for, in the order printed: the first field of each line but
/// those of the other kind of line, which start with `apart`.
fn kinds_of(lines lines: List(String), apart apart: String) -> List(String) {
  lines
  |> list.filter(fn(line) { !string.starts_with(line, apart <> "\t") })
  |> list.map(fn(line) {
    let assert [kind, ..] = string.split(line, "\t")
    kind
  })
}

/// The kind each line of the table is for, in the order printed.
fn kinds_printed(blocked: bot_measure.Blocked) -> List(String) {
  kinds_of(lines: bot_measure.blocked_table(blocked), apart: "stopped")
}

pub fn the_blocked_table_orders_kinds_by_rows_blocked_then_quests_then_kind_name_test() -> Nil {
  use <- owned_test.run(5000)
  // The order is the project's own choice: most rows blocked first, then most quests, then the
  // kind's name, so the print is the same on every run.
  // The kinds are planted in an order that is neither the right one nor the order of the
  // kinds' declaration.
  let cases = [
    #(
      [
        kind_blocked(aside_kind.NoGiver, rows: 3, quests: [1]),
        kind_blocked(aside_kind.NoSpawnRow, rows: 12, quests: [2]),
        kind_blocked(aside_kind.NoTerminal, rows: 6, quests: [3]),
      ],
      ["no_spawn_row", "no_terminal", "no_giver"],
      "unequal rows blocked: the most first",
    ),
    #(
      [
        kind_blocked(aside_kind.NoGiver, rows: 3, quests: [1, 2, 3, 4, 5, 6, 7]),
        kind_blocked(aside_kind.NoSpawnRow, rows: 6, quests: [8]),
      ],
      ["no_spawn_row", "no_giver"],
      "more quests do not outrank more rows",
    ),
    #(
      [
        kind_blocked(aside_kind.NoGiver, rows: 6, quests: [1]),
        kind_blocked(aside_kind.NoTerminal, rows: 6, quests: [1, 2, 3]),
        kind_blocked(aside_kind.NoSpawnRow, rows: 6, quests: [1, 2]),
      ],
      ["no_terminal", "no_spawn_row", "no_giver"],
      "equal rows blocked: the most quests first",
    ),
    #(
      [
        kind_blocked(aside_kind.NoTerminal, rows: 6, quests: [1]),
        kind_blocked(aside_kind.NoSpawnRow, rows: 6, quests: [2]),
        kind_blocked(aside_kind.NoReceiver, rows: 6, quests: [3]),
        kind_blocked(aside_kind.NoGiver, rows: 6, quests: [4]),
      ],
      ["no_giver", "no_receiver", "no_spawn_row", "no_terminal"],
      "equal on both: the kind's name breaks the tie",
    ),
  ]
  list.each(cases, fn(row) {
    let #(kinds, expected, why) = row
    assert kinds_printed(
        bot_measure.Blocked(rows_measured: 12, kinds:, stopped: []),
      )
      == expected
      as why
  })
  // A line holds the kind, the rows blocked of the rows measured, the quests and the rows.
  assert bot_measure.blocked_table(
      bot_measure.Blocked(
        rows_measured: 12,
        kinds: [
          bot_measure.KindBlocked(
            kind: aside_kind.NoUnitStands,
            rows: ["Medic Exile", "Warrior Exile"],
            quests: [3781, 5856],
          ),
        ],
        stopped: [],
      ),
    )
    == [
      "no_unit_stands\trows 2 of 12\tquests 2: 3781, 5856\tMedic Exile, Warrior Exile",
    ]
    as "a kind's line"
}

pub fn a_row_counts_once_for_a_kind_however_many_quests_it_sets_aside_for_it_test() -> Nil {
  use <- owned_test.run(5000)
  let spawnless = fn(quest_id) {
    aside(
      quest_id:,
      slot: None,
      kind: aside_kind.NoSpawnRow,
      reason: "no spawn row of Creature2 " <> int.to_string(quest_id),
    )
  }
  let stands =
    aside(
      quest_id: 3781,
      slot: None,
      kind: aside_kind.NoUnitStands,
      reason: "no unit stands",
    )
  let measured = [
    Measured(..medic(reached: 56), key: "Medic Exile", set_aside: [
      spawnless(3668),
      spawnless(3669),
      stands,
    ]),
    Measured(..medic(reached: 56), key: "Warrior Exile", set_aside: [
      spawnless(3668),
    ]),
    Measured(..medic(reached: 56), key: "Engineer Exile", set_aside: []),
  ]
  let blocked = bot_measure.blocked_by(measured)
  assert blocked.rows_measured == 3 as "the rows measured are all three"
  assert blocked.stopped == [] as "no row ended in a stop"
  assert list.sort(blocked.kinds, by: fn(left, right) {
      string.compare(
        aside_kind.name(kind: left.kind),
        aside_kind.name(kind: right.kind),
      )
    })
    == [
      bot_measure.KindBlocked(
        kind: aside_kind.NoSpawnRow,
        rows: ["Medic Exile", "Warrior Exile"],
        quests: [3668, 3669],
      ),
      bot_measure.KindBlocked(
        kind: aside_kind.NoUnitStands,
        rows: ["Medic Exile"],
        quests: [3781],
      ),
    ]
    as "the Medic's two quests of one kind are one row of it; a quest in two rows is one quest; a row with none is in no kind; a row of two kinds is in each"
}

pub fn every_entry_of_the_committed_baseline_lands_under_exactly_one_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  // The baseline's 18 entries: each of the 6 Exile rows sets aside 2 quests and each of the 6
  // Dominion rows 1. The kind of each quest is its symptom, as the issue's table names them:
  // 3781 has no unit standing within sight of its spawn rows (its receivers have no fixture
  // spawn rows), 3668's creature (Creature2 12484) has no spawn row, and 5868's slot 0 uses
  // Creature2 26135, which 5857 used and the server removed: a tutorial play does not wait
  // for it to respawn.
  // Quest 3487 is not among them: its one giver, Creature2 12959, is hidden until quest 3673
  // is done (its prerequisiteIdVisibility), and 3673 waits for 3886, whose call has not rung,
  // so the plan is never offered 3487.
  let baseline = committed_baseline()
  let entries =
    list.flat_map(baseline, fn(run) {
      list.map(run.set_aside, fn(entry) { #(run.key, entry) })
    })
  assert list.length(entries) == 18
    as "6 Exile rows x 2 and 6 Dominion rows x 1"
  let expected = [
    #(3781, aside_kind.NoUnitStands),
    #(3668, aside_kind.NoSpawnRow),
    #(5868, aside_kind.NoUnitStands),
  ]
  list.each(entries, fn(entry) {
    let #(key, aside) = entry
    let assert Ok(#(_, kind)) =
      list.find(expected, fn(pair) { pair.0 == aside.quest_id })
      as { key <> " sets aside quest " <> int.to_string(aside.quest_id) }
    assert aside.kind == kind
      as {
        key
        <> ": quest "
        <> int.to_string(aside.quest_id)
        <> " is recorded under "
        <> aside_kind.name(kind: aside.kind)
        <> ", not "
        <> aside_kind.name(kind:)
      }
  })
  let blocked = bot_measure.blocked_by(baseline)
  assert blocked.rows_measured == 12 as "the twelve rows"
  assert blocked.stopped == [] as "all twelve ended finished"
  // Each entry's quest is in exactly one kind, and its row is among that kind's rows.
  list.each(entries, fn(entry) {
    let #(key, aside) = entry
    let holding =
      list.filter(blocked.kinds, fn(kind_blocked) {
        list.contains(kind_blocked.quests, aside.quest_id)
      })
    assert list.map(holding, fn(kind_blocked) { kind_blocked.kind })
      == [aside.kind]
      as {
        "quest "
        <> int.to_string(aside.quest_id)
        <> " is under exactly one kind"
      }
    assert list.all(holding, fn(kind_blocked) {
      list.contains(kind_blocked.rows, key)
    })
      as { key <> " is among the rows its kind blocks" }
  })
  assert list.sort(
      list.map(blocked.kinds, fn(kind_blocked) {
        list.length(kind_blocked.rows)
      }),
      by: fn(left, right) { int.compare(right, left) },
    )
    == [12, 6]
    as "one kind blocks all 12 rows and the other the 6 Exile rows"
}

pub fn rows_that_ended_in_a_stop_are_counted_apart_with_their_words_and_an_empty_set_prints_no_kinds_test() -> Nil {
  use <- owned_test.run(10_000)
  // A row that ended in a stop is listed with its words, after the kinds, and its quests set
  // aside are not counted in a kind: the stop is what blocked it. The rows measured are all
  // of them, so a kind's rows are of the twelve.
  let baseline = committed_baseline()
  let words = "the bot's unit died 3 times on quest 3480"
  let one_stopped =
    list.map(baseline, fn(run) {
      case run.key == "Warrior Exile" {
        True -> Measured(..run, ended: Stopped(reason: words))
        False -> run
      }
    })
  let cases = [
    #(baseline, 12, [], 2, "today: none of the twelve ended in a stop"),
    #(
      one_stopped,
      12,
      [bot_measure.StoppedRow(key: "Warrior Exile", words:)],
      2,
      "one row ended in a stop",
    ),
    #([], 0, [], 0, "an empty set"),
  ]
  list.each(cases, fn(row) {
    let #(measured, rows_measured, stopped, kinds, why) = row
    let blocked = bot_measure.blocked_by(measured)
    assert blocked.rows_measured == rows_measured
      as { why <> ": the rows measured" }
    assert blocked.stopped == stopped as { why <> ": the stopped rows" }
    let lines = bot_measure.blocked_table(blocked)
    assert list.length(lines) == kinds + list.length(stopped)
      as { why <> ": a line for each kind and each stopped row" }
    assert list.filter(lines, string.starts_with(_, "stopped\t"))
      == list.map(stopped, fn(row) {
        "stopped\t" <> row.key <> "\t" <> row.words
      })
      as { why <> ": the stopped rows with their words" }
  })
  // The stopped row is not in the kinds: the Exile rows other than the Warrior's block 5.
  let lines = bot_measure.blocked_table(bot_measure.blocked_by(one_stopped))
  assert list.any(lines, string.starts_with(
    _,
    "no_spawn_row\trows 5 of 12\tquests 1: 3668\t",
  ))
    as "the Warrior Exile's quests are not counted under a kind"
  assert list.any(lines, string.starts_with(
    _,
    "no_unit_stands\trows 11 of 12\tquests 2: 3781, 5868\t",
  ))
    as "the five Exile rows that finished and the six Dominion rows are counted of the twelve"
  assert bot_measure.blocked_table(bot_measure.blocked_by([])) == []
    as "an empty set prints no kinds"
}

/// The account of a run's final log that holds only these refusals.
fn refusals_with(
  refused refused: List(quest_plan.Refusal),
) -> quest_plan.Refusals {
  quest_plan.Refusals(..quest_plan.no_refusals, refused:)
}

/// A kind of quests refused in this many rows, for the ranking tests: the rows are named by
/// number, the quests are these.
fn kind_refused(
  kind kind: refusal_kind.Kind,
  rows rows: Int,
  quests quests: List(Int),
) -> bot_measure.KindRefused {
  bot_measure.KindRefused(kind:, rows: row_names(count: rows), quests:)
}

/// The kind each kind line of the refused table is for, in the order printed.
fn refusal_kinds_printed(refused: bot_measure.Refused) -> List(String) {
  kinds_of(lines: bot_measure.refused_table(refused), apart: "outside")
}

pub fn every_code_the_server_returns_lands_under_exactly_one_refusal_kind_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's `CanAcceptQuest` (0x140552550) answers the codes 2 to 17, and the server's
  // names for them are the constants of `quest.gleam`. Each code is the kind of the
  // client's own refusal, and no two codes share a kind.
  let cases = [
    #(2, refusal_kind.AlreadyHeld),
    #(3, refusal_kind.LevelLow),
    #(4, refusal_kind.WrongRace),
    #(5, refusal_kind.WrongClass),
    #(6, refusal_kind.ReputationWrong),
    #(7, refusal_kind.ItemMissing),
    #(8, refusal_kind.PrerequisiteQuestsMissing),
    #(9, refusal_kind.Excluded),
    #(10, refusal_kind.EpisodeHoldsBack),
    #(11, refusal_kind.NotMentioned),
    #(12, refusal_kind.PrerequisiteUnmet),
    #(13, refusal_kind.WrongPath),
    #(14, refusal_kind.WrongFaction),
    #(15, refusal_kind.LogFull),
    #(16, refusal_kind.PeriodicRefused),
    #(17, refusal_kind.ContractRefused),
  ]
  assert list.length(cases) == 16 as "the codes 2 to 17"
  list.each(cases, fn(row) {
    let #(code, kind) = row
    let why = "code " <> int.to_string(code)
    assert refusal_kind.of_code(code:) == Ok(kind) as why
    // The table ranks a quest refused with the code under that kind alone.
    assert bot_measure.refused_by([
        #("Row", refusals_with(refused: [quest_plan.Declined(100, code)])),
      ])
      == Ok(
        bot_measure.Refused(rows_measured: 1, outside: [#("Row", 0)], kinds: [
          bot_measure.KindRefused(kind:, rows: ["Row"], quests: [100]),
        ]),
      )
      as why
  })
  assert list.length(list.unique(list.map(cases, fn(row) { row.1 }))) == 16
    as "no two codes share a kind"
  // The two other ways a quest is not offered have a kind of their own, and every kind is
  // reached once: a run refused one quest for each of them.
  let everything =
    list.append(
      list.map(cases, fn(row) { quest_plan.Declined(row.0 + 1000, row.0) }),
      [
        quest_plan.NotRead(
          2001,
          quest_rule.PrerequisiteType(prerequisite_type: 0),
        ),
        quest_plan.GiverNotSpawned(2002, [7]),
        quest_plan.NoDoor(2003, doors.ground(22)),
      ],
    )
  let assert Ok(refused) =
    bot_measure.refused_by([#("Row", refusals_with(refused: everything))])
  assert list.map(refused.kinds, fn(kind_refused) { kind_refused.kind })
    == refusal_kind.all()
    as "each kind once, in the order the kinds are declared"
  assert list.all(refused.kinds, fn(kind_refused) {
    list.length(kind_refused.quests) == 1
  })
    as "one quest in each"
  assert list.find(refused.kinds, fn(kind_refused) {
      kind_refused.kind == refusal_kind.CheckNotRead
    })
    == Ok(
      bot_measure.KindRefused(
        kind: refusal_kind.CheckNotRead,
        rows: ["Row"],
        quests: [2001],
      ),
    )
    as "a gap is the check not read"
  assert list.find(refused.kinds, fn(kind_refused) {
      kind_refused.kind == refusal_kind.NoGiverSpawn
    })
    == Ok(
      bot_measure.KindRefused(
        kind: refusal_kind.NoGiverSpawn,
        rows: ["Row"],
        quests: [2002],
      ),
    )
    as "no giver standing is its own kind"
  // A number the table has no kind for is the error, with the refusal (the quest and the code),
  // and the table does not guess a kind: 1 (no player) cannot reach a bot, and the others are no
  // code of the client.
  list.each([0, 1, 99, -1], fn(code) {
    assert refusal_kind.of_code(code:) == Error(Nil)
      as { "code " <> int.to_string(code) <> " names no kind" }
  })
  assert bot_measure.refused_by([
      #("Row", refusals_with(refused: [quest_plan.Declined(100, 99)])),
    ])
    == Error(bot_measure.NoKind(refusal: quest_plan.Declined(100, 99)))
    as "an unknown code is an error that names the quest and the code"
}

pub fn the_refusal_table_orders_kinds_by_rows_blocked_then_quests_then_kind_name_test() -> Nil {
  use <- owned_test.run(5000)
  // The order is the set-aside ranking's: most rows blocked first, then most quests, then the
  // kind's name. The kinds are planted in an order that is neither the right one nor the order
  // of the kinds' declaration.
  let cases = [
    #(
      [
        kind_refused(refusal_kind.LevelLow, rows: 3, quests: [1]),
        kind_refused(refusal_kind.PrerequisiteQuestsMissing, rows: 12, quests: [
          2,
        ]),
        kind_refused(refusal_kind.WrongPath, rows: 6, quests: [3]),
      ],
      ["prerequisite_quests_missing", "wrong_path", "level_low"],
      "unequal rows blocked: the most first",
    ),
    #(
      [
        kind_refused(refusal_kind.ItemMissing, rows: 3, quests: [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
        ]),
        kind_refused(refusal_kind.WrongPath, rows: 6, quests: [8]),
      ],
      ["wrong_path", "item_missing"],
      "more quests do not outrank more rows",
    ),
    #(
      [
        kind_refused(refusal_kind.Excluded, rows: 6, quests: [1]),
        kind_refused(refusal_kind.PrerequisiteUnmet, rows: 6, quests: [1, 2, 3]),
        kind_refused(refusal_kind.EpisodeHoldsBack, rows: 6, quests: [1, 2]),
      ],
      ["prerequisite_unmet", "episode_holds_back", "excluded"],
      "equal rows blocked: the most quests first",
    ),
    #(
      [
        kind_refused(refusal_kind.WrongPath, rows: 6, quests: [1]),
        kind_refused(refusal_kind.PrerequisiteUnmet, rows: 6, quests: [2]),
        kind_refused(refusal_kind.ItemMissing, rows: 6, quests: [3]),
        kind_refused(refusal_kind.Excluded, rows: 6, quests: [4]),
      ],
      ["excluded", "item_missing", "prerequisite_unmet", "wrong_path"],
      "equal on both: the kind's name breaks the tie",
    ),
  ]
  list.each(cases, fn(row) {
    let #(kinds, expected, why) = row
    assert refusal_kinds_printed(bot_measure.Refused(
        rows_measured: 12,
        outside: [],
        kinds:,
      ))
      == expected
      as why
  })
  // A kind's line holds the kind, the rows blocked of the rows measured, the quests and the
  // rows; the quests outside the family follow, one line for each row, in the order given.
  assert bot_measure.refused_table(
      bot_measure.Refused(
        rows_measured: 12,
        outside: [#("Medic Exile", 485), #("Medic Dominion", 481)],
        kinds: [
          bot_measure.KindRefused(
            kind: refusal_kind.ItemMissing,
            rows: ["Medic Exile", "Warrior Exile"],
            quests: [3783, 5856],
          ),
        ],
      ),
    )
    == [
      "item_missing\trows 2 of 12\tquests 2: 3783, 5856\tMedic Exile, Warrior Exile",
      "outside\tMedic Exile\t485",
      "outside\tMedic Dominion\t481",
    ]
    as "a kind's line, then each row's outside count"
}

pub fn a_row_counts_once_for_a_refusal_kind_however_many_quests_it_has_test() -> Nil {
  use <- owned_test.run(5000)
  // A Dominion row ends with 13 quests refused with code 8 (the prerequisite quests missing):
  // the row is one row of that kind, the quests are the 13. A quest refused in two rows is one
  // quest of the kind; a row with no refusal is in no kind; a row of two kinds is in each.
  let missing = fn(quest_id) { quest_plan.Declined(quest_id, 8) }
  let thirteen = number_support.counting(from: 5801, count: 13)
  let measured = [
    #(
      "Medic Dominion",
      quest_plan.Refusals(
        outside: number_support.counting(from: 1, count: 481),
        held: [],
        refused: [quest_plan.Declined(5900, 13), ..list.map(thirteen, missing)],
        offered: [],
      ),
    ),
    #(
      "Warrior Dominion",
      quest_plan.Refusals(
        outside: number_support.counting(from: 1, count: 481),
        held: [],
        refused: [missing(5801), missing(5802)],
        offered: [],
      ),
    ),
    #("Engineer Dominion", quest_plan.no_refusals),
  ]
  let assert Ok(refused) = bot_measure.refused_by(measured)
  assert refused.rows_measured == 3 as "the rows measured are all three"
  assert refused.outside
    == [
      #("Medic Dominion", 481),
      #("Warrior Dominion", 481),
      #("Engineer Dominion", 0),
    ]
    as "each row's outside count, the row with no account counting none"
  assert list.sort(refused.kinds, by: fn(left, right) {
      string.compare(
        refusal_kind.name(kind: left.kind),
        refusal_kind.name(kind: right.kind),
      )
    })
    == [
      bot_measure.KindRefused(
        kind: refusal_kind.PrerequisiteQuestsMissing,
        rows: ["Medic Dominion", "Warrior Dominion"],
        quests: thirteen,
      ),
      bot_measure.KindRefused(
        kind: refusal_kind.WrongPath,
        rows: ["Medic Dominion"],
        quests: [5900],
      ),
    ]
    as "the Medic's 13 quests of one kind are one row of it; the Warrior's two are among the 13; a row with none is in no kind; a row of two kinds is in each"
}

pub fn the_kept_level_table_holds_each_character_and_start_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // A kept line begins with the character, its CharacterCreation row, the start and the
  // zone of the stretch.
  let assert Ok(text) = simplifile.read("test/fixture/level_table/kept.tsv")
    as "the kept level table is readable"
  let held =
    string.split(text, "\n")
    |> list.filter(fn(line) { line != "" })
    |> list.map(fn(line) { list.take(string.split(line, "\t"), 4) })
  let wanted =
    bot_measure.rows(creation_table.all(fixture_tables.shared()))
    |> list.flat_map(fn(row) {
      let stretches =
        route_bot.legs(side: route_bot.side_of(faction_id: row.faction_id))
        |> list.map(fn(leg) {
          [int.to_string(leg.level), int.to_string(leg.zone)]
        })
      list.map([["new", "-"], ..stretches], fn(start) {
        [row.key, int.to_string(row.creation_id), ..start]
      })
    })
  assert list.length(wanted) == 96 as "12 characters, 8 starts each"
  let sorted = fn(lines: List(List(String))) {
    list.sort(lines, fn(left, right) {
      string.compare(string.join(left, "\t"), string.join(right, "\t"))
    })
  }
  assert sorted(held) == sorted(wanted)
}
