//// Rows of the decisions that tests of the combined connection rule in `experience_test`,
//// `interaction_test` and the item tests made, each at the rule that decides it: the
//// experience of a credit (`genesis_prime/game/experience`). Expected values come from these
//// places.
//// - `opcode.0x1ac` and `opcode.0x1ac.fields`: the gain is the amount the client adds to its
////   experience, the kind is 2 for a kill (`CombatFloater.CodeEnumExpReason`, KillCreature) and
////   the source is the creature's unit.
//// - The amount is the server's choice: `round(XpPerLevel.baseQuestXpPerLevel[creature level,
////   at most 50] x 0.25 x Creature2Difficulty.clusterContributionValueDifficulty x the
////   multiplier of the creature's level minus the player's, clamped to -4..4)`, the multipliers
////   being 0, 0.25, 0.5, 0.75, 1, 1.1, 1.2, 1.3 and 1.4. The client's rows: XpPerLevel
////   baseQuestXpPerLevel 100 for levels 1 and 2, 152 for 3 to 5, 245 for 6 to 8, 537 for 9 and
////   10, 75000 for 50; Creature2 73464 has Creature2Difficulty 1
////   (clusterContributionValueDifficulty 0.2), Creature2 11467 has Creature2Difficulty 2 (0.3),
////   and Creature2 12909 names Creature2Difficulty 0, which has no row.
//// - XpPerLevel.minXpForLevel: level 2 from 655 experience, level 50 from 26,360,090; GameFormula
////   145 makes 50 the highest level, and a gain stops at its minimum.

import character_tables
import genesis_prime/game/experience.{
  type Credited, Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/shared/kill_credit.{Credit}
import genesis_prime/table/id.{Creature2Id, Faction2Id}
import gleam/int
import gleam/list
import owned_test
import spawn_support

/// The credit of a kill of this Creature2 row and level, told to a player at `level` holding
/// `experience`.
fn credited(
  level level: Int,
  experience experience: Int,
  creature_id creature_id: Int,
  creature_level creature_level: Int,
) -> Credited {
  experience.credited(
    progress: Progress(experience:, level:),
    credit: Credit(
      unit_id: 7,
      creature_id: Creature2Id(creature_id),
      faction_id: Faction2Id(0),
      level: creature_level,
    ),
    tables: character_tables.shared(),
    numbers: spawn_support.numbers,
  )
}

fn kill_of(gain gain: Int) -> experience.Effect {
  GainSent(gain:, kind: 2, unit_id: 7)
}

pub fn the_experience_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each case: the player's level, the creature's Creature2 row and level, and the gain,
  // worked by hand from the rows in the module's doc; 0 gives nothing and sends nothing.
  let cases = [
    // gap -4 and below: multiplier 0
    #(5, 73_464, 1, 0),
    #(10, 73_464, 1, 0),
    // the same level: 100 x 0.25 x 0.2 x 1 = 5
    #(1, 73_464, 1, 5),
    // 152 x 0.25 x 0.2 = 7.6 at gap 0; the gap's multiplier of it:
    // gap -3, 7.6 x 0.25 = 1.9
    #(6, 73_464, 3, 2),
    // gap -2, 7.6 x 0.5 = 3.8
    #(5, 73_464, 3, 4),
    // gap -1, 7.6 x 0.75 = 5.7
    #(4, 73_464, 3, 6),
    // gap 0, 7.6 x 1
    #(3, 73_464, 3, 8),
    // gap 1, 7.6 x 1.1 = 8.36
    #(3, 73_464, 4, 8),
    // gap 2, 7.6 x 1.2 = 9.12
    #(3, 73_464, 5, 9),
    // gap 2 from level 1: 152 x 0.25 x 0.2 x 1.2 = 9.12
    #(1, 73_464, 3, 9),
    // gap 3, 245 x 0.25 x 0.2 x 1.3 = 15.925
    #(3, 73_464, 6, 16),
    // gap 4, 7.6 x 1.4 = 10.64
    #(1, 73_464, 5, 11),
    // gap 9 weighs as 4, 537 x 0.25 x 0.2 x 1.4 = 37.59
    #(1, 73_464, 10, 38),
    // Creature2Difficulty 2 at gap 0: 152 x 0.25 x 0.3 = 11.4
    #(3, 11_467, 3, 11),
    // Creature2 12909 names Creature2Difficulty 0, which has no row (the ids are 1 to 24)
    #(1, 12_909, 1, 0),
  ]
  list.each(cases, fn(case_) {
    let #(player_level, creature_id, creature_level, expected) = case_
    let held = 100
    let described =
      "a level "
      <> int.to_string(player_level)
      <> " player's credit for Creature2 "
      <> int.to_string(creature_id)
      <> " of level "
      <> int.to_string(creature_level)
    let taken =
      credited(
        level: player_level,
        experience: held,
        creature_id:,
        creature_level:,
      )
    case expected {
      0 -> {
        assert taken
          == Credited(
            progress: Progress(experience: held, level: player_level),
            effects: [],
          )
          as {
            described
            <> " gives nothing, sends nothing and keeps the experience"
          }
      }
      _ -> {
        assert taken.effects == [kill_of(gain: expected)]
          as { described <> " gives " <> int.to_string(expected) }
        assert taken.progress.experience == held + expected
      }
    }
  })
}

pub fn a_gain_across_a_levels_minimum_rises_the_level_and_the_next_gain_weighs_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // 649 experience is level 1 and 655 level 2 (XpPerLevel.minXpForLevel rows 1 and 2): a kill
  // of 5 reaches 654 from 649 and 655 from 650.
  let below =
    credited(level: 1, experience: 649, creature_id: 73_464, creature_level: 1)
  assert below
    == Credited(progress: Progress(experience: 654, level: 1), effects: [
      kill_of(gain: 5),
    ])
    as "654 is still level 1: no level rises"
  let across =
    credited(level: 1, experience: 650, creature_id: 73_464, creature_level: 1)
  assert across
    == Credited(progress: Progress(experience: 655, level: 2), effects: [
      kill_of(gain: 5),
      LevelRose(level: 2),
    ])
    as "655 is level 2: the gain, then the level it made"
  let next =
    credited(
      level: across.progress.level,
      experience: across.progress.experience,
      creature_id: 73_464,
      creature_level: 1,
    )
  assert next.effects == [kill_of(gain: 4)]
    as "the next kill weighs the level held now: a creature one level below is 0.75, round(100 x 0.25 x 0.2 x 0.75) = 4, where level 1 would give 5"
}

pub fn the_highest_level_gains_nothing_and_a_gain_into_it_stops_at_its_minimum_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player at level 50 holds the least experience of it, 26,360,090 (XpPerLevel row 50).
  let top =
    credited(
      level: 50,
      experience: 26_360_090,
      creature_id: 73_464,
      creature_level: 50,
    )
  assert top
    == Credited(
      progress: Progress(experience: 26_360_090, level: 50),
      effects: [],
    )
    as "the highest level (GameFormula 145) gains nothing, and nothing is sent"
  // A level 49 player 90 short of level 50, killing a level 60 creature: the formula gives
  // round(75000 x 0.25 x 0.2 x 1.4) = 5250 (XpPerLevel row 50's 75000 stands for every level
  // above it), and the experience stops at row 50's minXpForLevel.
  let into =
    credited(
      level: 49,
      experience: 26_360_000,
      creature_id: 73_464,
      creature_level: 60,
    )
  assert into
    == Credited(progress: Progress(experience: 26_360_090, level: 50), effects: [
      kill_of(gain: 90),
      LevelRose(level: 50),
    ])
    as "the gain sent is what was added, so the client's experience is the server's; the stop is below the 2147483647 of the rows above"
  let again =
    credited(
      level: into.progress.level,
      experience: into.progress.experience,
      creature_id: 73_464,
      creature_level: 60,
    )
  assert again.effects == [] as "at level 50 the next credit gains nothing"
}
