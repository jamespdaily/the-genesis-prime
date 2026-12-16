//// A stub: the type of `group_character`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/group_character_entry.{
  type GroupCharacterEntry,
}
import genesis_prime/data/message/group_place.{type GroupPlace}
import genesis_prime/data/message/group_stat.{type GroupStat}

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupCharacter {
  GroupCharacter(
    name: String,
    faction_id: Int,
    race_id: Int,
    class_id: Int,
    sex: Int,
    level: Int,
    /// Open: Is this 7-bit value the member's level after any mentoring change?
    /// The reader keeps it beside the level and the group frame's event does
    /// not hold it.
    effective_level: Int,
    path: Int,
    /// Open: What does the client keep these 17 bits for? The reader keeps them
    /// and no use was traced.
    unnamed_bits: Int,
    /// Open: Is this 16-bit value a member id? The reader keeps it and no use
    /// was traced.
    member_id: Int,
    /// Open: What are the five stat entries? The reader keeps them in order and
    /// no use was traced.
    stat_1: GroupStat,
    /// Open: What are the five stat entries? The reader keeps them in order and
    /// no use was traced.
    stat_2: GroupStat,
    /// Open: What are the five stat entries? The reader keeps them in order and
    /// no use was traced.
    stat_3: GroupStat,
    /// Open: What are the five stat entries? The reader keeps them in order and
    /// no use was traced.
    stat_4: GroupStat,
    /// Open: What are the five stat entries? The reader keeps them in order and
    /// no use was traced.
    stat_5: GroupStat,
    /// Open: Is this the realm id of the member's mentoring target? The reader
    /// keeps it and no use was traced.
    mentoring_realm_id: Int,
    /// Open: Is this the character id of the member's mentoring target? The
    /// reader keeps it and no use was traced.
    mentoring_character_id: Int,
    /// Open: What does the client use this 32-bit value for? The reader keeps
    /// it and no use was traced.
    unnamed_value_a: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_1: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_2: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_3: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_4: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_5: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_6: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_7: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_8: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_9: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_10: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_11: Int,
    /// Open: What does the client keep this 16-bit value for? The reader keeps
    /// twelve of them in order and no use was traced.
    word_12: Int,
    /// Open: What is the place the reader keeps for the member? Its four values
    /// were not traced.
    place: GroupPlace,
    /// Open: What does the client keep this bit for? The reader keeps it and no
    /// use was traced.
    unnamed_flag: Int,
    /// Open: What does the client use this 32-bit value for? The reader keeps
    /// it and no use was traced.
    unnamed_value_b: Int,
    /// Open: What does the client use this 32-bit value for? The reader keeps
    /// it and no use was traced.
    unnamed_value_c: Int,
    /// Open: What are the extra entries? The reader keeps them and no use was
    /// traced.
    entries: List(GroupCharacterEntry),
  )
}
