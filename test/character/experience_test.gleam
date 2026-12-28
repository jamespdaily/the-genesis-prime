//// A kill's credit on the game connection (`genesis_prime/character/experience`,
//// `genesis_prime/character/character_rule`), on the client's tables. Expected
//// values come from these places.
//// - `opcode.0x1ac` and `opcode.0x1ac.fields`: the experience message is five 32-bit
////   values, the amount the client adds to its experience, the rest experience used, a
////   third amount, the source kind and the source unit. The kind is 2 for a kill
////   (`CombatFloater.CodeEnumExpReason`, KillCreature).
//// - The amount is the server's choice: `round(XpPerLevel.
////   baseQuestXpPerLevel[creature level, at most 50] x 0.25 x Creature2Difficulty.
////   clusterContributionValueDifficulty x the multiplier of the creature's level minus the
////   player's, clamped to -4..4)`, the multipliers being 0, 0.25, 0.5, 0.75, 1, 1.1, 1.2,
////   1.3 and 1.4. The client's rows: XpPerLevel baseQuestXpPerLevel 100 for levels 1 and 2,
////   152 for 3 to 5, 245 for 6 to 8, 537 for 9 and 10, 75000 for 50; Creature2 73464 has
////   Creature2Difficulty 1 (clusterContributionValueDifficulty 0.2), Creature2 11467 has
////   Creature2Difficulty 2 (0.3).
//// - XpPerLevel.minXpForLevel: level 2 from 655 experience, level 50 from 26,360,090,
////   and 2147483647 for the rows above (GameFormula 145 makes 50 the highest level).
//// - `opcode.0x938`: stat 10 raises the unit's level, for the unit's owner and for each
////   viewer; `opcode.0x262` tail stats: a unit created later lists stat 10.
//// Skipped nowhere: the fixture holds these rows.

import character/experience_support as experience
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import gleam/option.{Some}
import support/game_connection_support as support
import tools/owned_test

/// The 0x1ac of a kill's gain as the client reads it: kind 2 and the creature's unit.
fn gain_of(experience experience: Int) -> experience_gained.ExperienceGained {
  ExperienceGained(
    experience:,
    rest_experience_used: 0,
    bonus_experience: 0,
    source_kind: 2,
    source_unit_id: experience.creature_unit_id,
  )
}

/// Kept: the viewers' 0x938 and the unit's stat 10 tail have no unit rule test yet; the amounts and
/// the level the experience makes are the rows of `character_rows_c3_test`.
pub fn crossing_a_level_sends_stat_10_to_the_player_and_its_viewers_test() -> Nil {
  use <- owned_test.run(10_000)
  // 649 experience is level 1 and 655 level 2 (XpPerLevel.minXpForLevel rows 1 and 2):
  // a kill of 5 reaches 654 from 649 and 655 from 650.
  let #(_, below) =
    experience.credited(
      state: support.watched_by(
        state: experience.entered_at(level: 1, saved_experience: Some(649)),
        viewers: [2],
      ),
      creature_id: 73_464,
      level: 1,
    )
  assert experience.gains(taken: below) == [gain_of(experience: 5)]
  assert experience.level_writes(taken: below) == []
    as "654 is still level 1: no level is written"
  let state =
    support.watched_by(
      state: experience.entered_at(level: 1, saved_experience: Some(650)),
      viewers: [2],
    )
  assert unit_fields.stat(
      tail: support.created_for(state:, viewer: 4).tail,
      stat_id: 10,
    )
    == Ok(1)
    as "the player's unit stands at level 1 before"
  let #(state, taken) =
    experience.credited(state:, creature_id: 73_464, level: 1)
  assert experience.gains(taken:) == [gain_of(experience: 5)]
  assert experience.level_writes(taken:) == [#(support.own_unit_id, 2)]
    as "0x938 {the player's unit, stat 10, 2}: the level the client raises (opcode.0x938)"
  assert support.written_ids(taken) == [0x01AC, 0x0938, 0x093A, 0x07F2, 0x0262]
    as "the experience first, then the level it made, then the properties the level moves (a_level_up_sends_property_7_at_the_new_level_test), and last the kill's money: its notify and its pickup unit"
  assert support.news_broadcast(taken)
    == [
      unit_news.Level(level: 2),
      unit_news.PropertiesChanged(properties: [
        UnitProperty(
          property_id: 7,
          base: float32.to_bits(817.0),
          value: float32.to_bits(817.0),
        ),
      ]),
    ]
    as "the map is told the level, to relay to each viewer to write the same 0x938 under the unit it shows, then the Base Health the level gives (a_level_up_sends_property_7_at_the_new_level_test)"
  assert unit_fields.stat(
      tail: support.created_for(state:, viewer: 4).tail,
      stat_id: 10,
    )
    == Ok(2)
    as "a viewer created later is sent the unit at level 2, the stat list of its 0x262"
  let #(_, next) = experience.credited(state:, creature_id: 73_464, level: 1)
  assert experience.gains(taken: next) == [gain_of(experience: 4)]
    as "the next kill weighs the level the player holds now: a creature one level below is 0.75, round(100 x 0.25 x 0.2 x 0.75) = 4, where level 1 would give 5"
}
