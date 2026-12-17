//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: the details of one group member the client
//// reads: the name, the faction, race, class, sex, level and path that the
//// group frame shows, and values the client keeps whose use was not traced;
//// the invite message holds this layout alone and the member record holds it
//// after its flags. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x140082420` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/group_character_entry.{
  type GroupCharacterEntry,
}
import genesis_prime/data/message/group_place.{type GroupPlace}
import genesis_prime/data/message/group_stat.{type GroupStat}
import gleam/result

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
    /// Open: Is this the realm id of the member's mentoring partner? The
    /// handler 0x140602320 tests the member's identity pair at +0x58 and +0x60
    /// of its record; when both are not 0 it finds this member and the member
    /// with that identity in the group with 0x14079ee60 and passes the two to
    /// 0x140604c70, which compares their levels (+0x78) and keeps links at
    /// +0x110, +0x118 and +0x120. The Lua getter GroupLib.GetMentoringList,
    /// whose C was not traced, would settle who mentors whom.
    mentoring_realm_id: Int,
    /// Open: Is this the character id of the member's mentoring partner? The
    /// handler 0x140602320 tests the member's identity pair at +0x58 and +0x60
    /// of its record; when both are not 0 it finds this member and the member
    /// with that identity in the group with 0x14079ee60 and passes the two to
    /// 0x140604c70, which compares their levels (+0x78) and keeps links at
    /// +0x110, +0x118 and +0x120. The Lua getter GroupLib.GetMentoringList,
    /// whose C was not traced, would settle who mentors whom.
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

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupCharacter) -> Writer {
  writer
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("faction_id", record.faction_id, 14)
  |> bit_stream.write_unsigned("race_id", record.race_id, 14)
  |> bit_stream.write_unsigned("class_id", record.class_id, 14)
  |> bit_stream.write_unsigned("sex", record.sex, 2)
  |> bit_stream.write_unsigned("level", record.level, 7)
  |> bit_stream.write_unsigned("effective_level", record.effective_level, 7)
  |> bit_stream.write_unsigned("path", record.path, 3)
  |> bit_stream.write_unsigned("unnamed_bits", record.unnamed_bits, 17)
  |> bit_stream.write_unsigned("member_id", record.member_id, 16)
  |> group_stat.write(record.stat_1)
  |> group_stat.write(record.stat_2)
  |> group_stat.write(record.stat_3)
  |> group_stat.write(record.stat_4)
  |> group_stat.write(record.stat_5)
  |> bit_stream.write_unsigned(
    "mentoring_realm_id",
    record.mentoring_realm_id,
    14,
  )
  |> bit_stream.write_unsigned(
    "mentoring_character_id",
    record.mentoring_character_id,
    64,
  )
  |> bit_stream.write_unsigned("unnamed_value_a", record.unnamed_value_a, 32)
  |> bit_stream.write_unsigned("word_1", record.word_1, 16)
  |> bit_stream.write_unsigned("word_2", record.word_2, 16)
  |> bit_stream.write_unsigned("word_3", record.word_3, 16)
  |> bit_stream.write_unsigned("word_4", record.word_4, 16)
  |> bit_stream.write_unsigned("word_5", record.word_5, 16)
  |> bit_stream.write_unsigned("word_6", record.word_6, 16)
  |> bit_stream.write_unsigned("word_7", record.word_7, 16)
  |> bit_stream.write_unsigned("word_8", record.word_8, 16)
  |> bit_stream.write_unsigned("word_9", record.word_9, 16)
  |> bit_stream.write_unsigned("word_10", record.word_10, 16)
  |> bit_stream.write_unsigned("word_11", record.word_11, 16)
  |> bit_stream.write_unsigned("word_12", record.word_12, 16)
  |> group_place.write(record.place)
  |> bit_stream.write_unsigned("unnamed_flag", record.unnamed_flag, 1)
  |> bit_stream.write_unsigned("unnamed_value_b", record.unnamed_value_b, 32)
  |> bit_stream.write_unsigned("unnamed_value_c", record.unnamed_value_c, 32)
  |> bit_stream.write_length("entry_count", record.entries, 32)
  |> bit_stream.write_array_like(
    "entries",
    record.entries,
    record.entries,
    group_character_entry.write,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupCharacter, Reader), DecodeError) {
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(sex, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 7))
  use #(effective_level, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    7,
  ))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(unnamed_bits, reader) <- result.try(bit_stream.read_unsigned(reader, 17))
  use #(member_id, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(stat_1, reader) <- result.try(group_stat.read(reader))
  use #(stat_2, reader) <- result.try(group_stat.read(reader))
  use #(stat_3, reader) <- result.try(group_stat.read(reader))
  use #(stat_4, reader) <- result.try(group_stat.read(reader))
  use #(stat_5, reader) <- result.try(group_stat.read(reader))
  use #(mentoring_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(mentoring_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(unnamed_value_a, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(word_1, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_2, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_3, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_4, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_5, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_6, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_7, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_8, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_9, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_10, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_11, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(word_12, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(place, reader) <- result.try(group_place.read(reader))
  use #(unnamed_flag, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(unnamed_value_b, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(unnamed_value_c, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(entry_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(entries, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    entry_count,
    group_character_entry.read,
  ))
  Ok(#(
    GroupCharacter(
      name:,
      faction_id:,
      race_id:,
      class_id:,
      sex:,
      level:,
      effective_level:,
      path:,
      unnamed_bits:,
      member_id:,
      stat_1:,
      stat_2:,
      stat_3:,
      stat_4:,
      stat_5:,
      mentoring_realm_id:,
      mentoring_character_id:,
      unnamed_value_a:,
      word_1:,
      word_2:,
      word_3:,
      word_4:,
      word_5:,
      word_6:,
      word_7:,
      word_8:,
      word_9:,
      word_10:,
      word_11:,
      word_12:,
      place:,
      unnamed_flag:,
      unnamed_value_b:,
      unnamed_value_c:,
      entries:,
    ),
    reader,
  ))
}
