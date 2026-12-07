//// The rested experience pool: what a character earns while away, what a kill takes from it, and
//// what the client is told (`genesis_prime/character/experience`, `character_frame`, the entry's
//// 0x25E). Expected values come from these places.
//// - `opcode.0x1ac.fields`: the first of the five 32-bit values is the experience gained in all
////   (added to the client's experience), the second the part of it taken from the rest pool, the
////   third the Signature part, then the source kind and the source unit; the client prints its
////   base line as the first minus the second minus the third.
//// - `0x14050cbf0` (Lua GetRestXpKillCreaturePool): the kill experience the pool covers is the pool
////   times (1 + 1/f) with f the datafloat0 of GameFormula 341, 0.5 (`table_rows -- GameFormula
////   341`), so three times the pool and a kill's rest part is f times its base experience. The
////   client does not send the rest part, so the split is inferred, not read.
//// - `opcode.0x25e`: the pool is the `rest_experience` word of the entry's 0x25E, the one
////   `GetRestXp` reads.
//// - XpPerLevel minXpForLevel (`table_rows -- XpPerLevel`): level 1 from 0, 2 from 655, 4 from 2860,
////   5 from 4320, 6 from 6280, 49 from 23862010 and 50 from 26360090, and GameFormula 145 makes
////   50 the highest level. A level's span is the experience from its minimum to the next level's:
////   level 1 is 655, level 5 is 6280 - 4320 = 1960.
//// - The base experience of a kill is the rows of `character_rows_c3_test`: a creature of Creature2
////   73464 gives round(baseQuestXpPerLevel x 0.25 x 0.2 x the level-gap multiplier), 5 for a
////   level 1 creature against a level 1 player, 8 for level 3 against level 3, 6 for level 3
////   against level 4, and for level 48 (baseQuestXpPerLevel 71423) against level 49 at gap -1
////   71423 x 0.25 x 0.2 x 0.75 = 2678.
//// - Guess, this project's own, marked: no pool unless the character was away more than 900
////   seconds, then the whole time away earns 5% of the level's span for each hour, at most 1.5
////   spans (bezgelor's numbers, taken by Jim); the highest level earns nothing (no next level, no
////   span); an amount rounds down in whole experience, and a rest part rounds to the nearest,
////   half up, as the kill's own amount does; a level-up leaves the pool at most the new level's
////   cap.

import character/experience_support
import genesis_prime/character/character_frame
import genesis_prime/character/experience.{
  type Credited, type Progress, Credited, LevelRose, Progress,
}
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/player_character_state
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import support/character_tables
import support/game_connection_support as support
import tools/owned_test

/// What a player holding this progress is credited for a kill of Creature2 73464 of this level,
/// the creature whose Creature2Difficulty weight is 0.2.
fn kill(
  progress progress: Progress,
  creature_level creature_level: Int,
) -> Credited {
  experience_support.credited_by_rule(
    progress:,
    creature_id: 73_464,
    creature_level:,
  )
}

/// The 0x1ac effect of a kill that took `rest` of its experience from the pool: `base` and
/// the rest part in all.
fn kill_of(base base: Int, rest rest: Int) -> experience.Effect {
  experience_support.kill_effect(gain: base + rest, rest:)
}

pub fn offline_time_fills_the_pool_after_the_grace_up_to_the_cap_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the level, the pool held when the character left, the seconds away, the pool it
  // enters with, and why. Level 5's span is 1960, so 5% of it is 98 an hour and the cap 2940.
  let rows = [
    #(5, 0, 900, 0, "15 minutes away is the grace: nothing earned"),
    #(
      5,
      0,
      901,
      24,
      "past the grace the whole 901 seconds earn, not only the 1 second after it: 1960 x 5 x 901 / 360000 = 24.5, rounded down",
    ),
    #(5, 0, 3600, 98, "one hour is 5% of the span: 1960 x 5 / 100"),
    #(5, 0, 72_000, 1960, "20 hours is one full span"),
    #(5, 0, 360_000, 2940, "100 hours is capped at 1.5 spans: 1960 x 3 / 2"),
    #(5, 100, 3600, 198, "a pool held when the character left keeps and adds"),
    #(
      5,
      2000,
      72_000,
      2940,
      "2000 held and 1960 earned is capped: 3960 -> 2940",
    ),
    #(5, 2940, 3600, 2940, "a pool at the cap earns no more"),
    #(
      1,
      0,
      3600,
      32,
      "level 1's own span is 655: 655 x 5 / 100 = 32.75, rounded down",
    ),
    #(
      50,
      0,
      360_000,
      0,
      "the highest level has no next level, so no span: nothing earned",
    ),
  ]
  list.each(rows, fn(row) {
    let #(level, pool, seconds, expected, reason) = row
    assert experience.accrued(
        tables: character_tables.shared(),
        level:,
        pool:,
        offline_seconds: seconds,
      )
      == expected
      as {
        "level "
        <> int.to_string(level)
        <> " holding "
        <> int.to_string(pool)
        <> ", away "
        <> int.to_string(seconds)
        <> " seconds: "
        <> reason
      }
  })
}

pub fn a_kill_takes_part_of_its_experience_from_the_pool_and_names_it_in_0x1ac_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row: the player's level, the creature's level, the base experience of the kill (the rows
  // of `character_rows_c3_test`), and the rest part, f x the base with f 0.5.
  let rows = [
    #(1, 1, 5, 3, "5 x 0.5 = 2.5, rounded half up like the kill's own amount"),
    #(3, 3, 8, 4, "8 x 0.5"),
    #(4, 3, 6, 3, "6 x 0.5, the base of a creature a level below"),
    #(3, 6, 16, 8, "16 x 0.5, the base of a creature three levels above"),
  ]
  list.each(rows, fn(row) {
    let #(level, creature_level, base, rest, reason) = row
    let taken =
      kill(
        progress: Progress(experience: 100, level:, rest_experience: 1000),
        creature_level:,
      )
    assert taken.effects == [kill_of(base:, rest:)]
      as {
        "the first value is the base and the rest part, the second the rest part: "
        <> reason
      }
    assert taken.progress
      == Progress(
        experience: 100 + base + rest,
        level:,
        rest_experience: 1000 - rest,
      )
      as "the experience holds the base and the rest part the client adds, and the pool lost the rest part"
  })
  // A kill that gives no base experience has no rest part and sends nothing.
  let none =
    kill(
      progress: Progress(experience: 100, level: 5, rest_experience: 1000),
      creature_level: 1,
    )
  assert none
    == Credited(
      progress: Progress(experience: 100, level: 5, rest_experience: 1000),
      effects: [],
    )
    as "a creature four levels below gives nothing, so the pool is kept and nothing is sent"
}

pub fn a_smaller_pool_gives_what_is_left_and_no_more_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three kills of a creature of level 3 for a player of level 3: base 8 and a wanted rest part
  // of 4 each, from a pool of 5.
  let start = Progress(experience: 100, level: 3, rest_experience: 5)
  let first = kill(progress: start, creature_level: 3)
  assert first.effects == [kill_of(base: 8, rest: 4)]
    as "the pool holds the whole rest part of 4"
  assert first.progress
    == Progress(experience: 112, level: 3, rest_experience: 1)
    as "1 is left"
  let second = kill(progress: first.progress, creature_level: 3)
  assert second.effects == [kill_of(base: 8, rest: 1)]
    as "a pool of 1 gives the 1 left, not the 4 wanted"
  assert second.progress
    == Progress(experience: 121, level: 3, rest_experience: 0)
    as "the pool reaches 0 and does not fall below it"
  let third = kill(progress: second.progress, creature_level: 3)
  assert third.effects == [kill_of(base: 8, rest: 0)]
    as "the next kill has no rest part: the base only, and the second value is 0"
  assert third.progress
    == Progress(experience: 129, level: 3, rest_experience: 0)
    as "an empty pool stays empty"
}

pub fn the_0x1ac_values_are_total_rest_and_signature_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: the gain in all (the base and the rest part), the rest part, the source kind and the
  // unit, and the five values the client reads (opcode.0x1ac.fields): the third, the Signature
  // part, stays 0 until signature bonuses are served.
  let rows = [
    #(11, 3, 2, 7, ExperienceGained(11, 3, 0, 2, 7)),
    #(500, 0, 3, 0, ExperienceGained(500, 0, 0, 3, 0)),
    #(8, 8, 2, 7, ExperienceGained(8, 8, 0, 2, 7)),
  ]
  list.each(rows, fn(row) {
    let #(gain, rest, kind, unit_id, expected) = row
    let frame =
      character_frame.experience_gained_frame(gain:, rest:, kind:, unit_id:)
    assert frame.message_id == experience_gained.message_id
      as "the message is 0x1ac"
    assert experience_gained.decode(frame.body) == Ok(expected)
      as {
        "the values are the total "
        <> int.to_string(gain)
        <> ", the rest part "
        <> int.to_string(rest)
        <> ", 0 for the Signature part, the kind and the unit"
      }
  })
}

pub fn the_pool_is_saved_and_sent_in_0x25e_at_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // A level 5 character that left holding 500 and has been away an hour: 5% of level 5's span
  // 1960 is 98, so it enters with 598 (under the cap, 2940).
  let #(state, taken) =
    support.entered_after_rest(
      in_character_select: support.in_select(),
      character: store.Character(..support.world_character(), level: 5),
      rest_experience: 500,
      seconds_since_save: 3600,
    )
  let assert [entered] =
    support.decoded(
      support.heard(taken, support.keyed()),
      player_character_state.message_id,
      player_character_state.decode,
    )
    as "the entry writes 0x25E once"
  assert entered.rest_experience == 598
    as "the entry sends the accrued pool in the rest_experience word, which GetRestXp reads (opcode.0x25e)"
  let #(_, request) = experience_support.camped_saving(state:)
  let store.SavePlace(rest_experience:, ..) = request
  assert rest_experience == 598 as "the next save writes the pool back"
}

pub fn a_level_up_keeps_the_pool_within_the_new_levels_cap_test() -> Nil {
  use <- owned_test.run(60_000)
  // A level 49 player 4017 short of level 50's 26360090: a kill of a level 48 creature gives 2678
  // and a rest part of 1339, which together reach it exactly, so the stop at the highest level's
  // minimum does not cut the amount.
  let into_the_highest =
    kill(
      progress: Progress(
        experience: 26_356_073,
        level: 49,
        rest_experience: 3000,
      ),
      creature_level: 48,
    )
  assert into_the_highest
    == Credited(
      progress: Progress(experience: 26_360_090, level: 50, rest_experience: 0),
      effects: [kill_of(base: 2678, rest: 1339), LevelRose(level: 50)],
    )
    as "level 50 is the highest, which has no span and so a cap of 0: the 1661 left after the rest part is cut to 0"
  // A level 4 player 9 short of level 5's 4320: a kill of a level 3 creature gives 6 and a rest
  // part of 3, which together reach it. Level 5's cap is 2940, above what is left.
  let into_a_wider_level =
    kill(
      progress: Progress(experience: 4311, level: 4, rest_experience: 1000),
      creature_level: 3,
    )
  assert into_a_wider_level
    == Credited(
      progress: Progress(experience: 4320, level: 5, rest_experience: 997),
      effects: [kill_of(base: 6, rest: 3), LevelRose(level: 5)],
    )
    as "a pool within the new level's cap keeps what the rest part left"
}
