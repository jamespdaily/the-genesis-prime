//// The member record a stand-in gives the groups service, for the tools and tests that tell
//// it of members with no character.

import genesis_prime/data/message/group_character.{
  type GroupCharacter, GroupCharacter,
}
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/group_stat.{GroupStat}

/// A player named `name` of the realm `realm_id`, with every value the service never reads
/// fixed.
pub fn details(
  realm_id realm_id: Int,
  name name: String,
  faction_id faction_id: Int,
) -> GroupCharacter {
  let stat = GroupStat(value_16: 0, value_8: 0)
  GroupCharacter(
    name:,
    faction_id:,
    race_id: 1,
    class_id: 4,
    sex: 0,
    level: 12,
    effective_level: 12,
    path: 1,
    unnamed_bits: 0,
    member_id: 0,
    stat_1: stat,
    stat_2: stat,
    stat_3: stat,
    stat_4: stat,
    stat_5: stat,
    mentoring_realm_id: 0,
    mentoring_character_id: 0,
    unnamed_value_a: 0,
    word_1: 0,
    word_2: 0,
    word_3: 0,
    word_4: 0,
    word_5: 0,
    word_6: 0,
    word_7: 0,
    word_8: 0,
    word_9: 0,
    word_10: 0,
    word_11: 0,
    word_12: 0,
    place: GroupPlace(realm_id:, world_id: 0, map_id: 0, phase_id: 0),
    unnamed_flag: 0,
    unnamed_value_b: 0,
    unnamed_value_c: 0,
    entries: [],
  )
}
