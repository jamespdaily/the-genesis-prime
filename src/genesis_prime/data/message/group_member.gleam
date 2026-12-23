//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one member of a group: the character's
//// realm id and character id, the member's flags word (bit 1 can invite, 2 can
//// kick, 3 disconnected, 4 pending, 5 tank, 6 healer, 7 damage dealer, 8 main
//// tank, 9 main assist, 10 raid assistant, 11 ready, 12 role locked, 13 can
//// mark, 14 has set ready), the details, and a 32-bit index whose use was not
//// traced. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x1400828a0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/group_character.{type GroupCharacter}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupMember {
  GroupMember(
    realm_id: Int,
    character_id: Int,
    member_flags: Int,
    details: GroupCharacter,
    /// Open: What does the client use this 32-bit value for? The reader keeps
    /// it at the end of the member and no use was traced.
    group_index: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupMember) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("member_flags", record.member_flags, 32)
  |> group_character.write(record.details)
  |> bit_stream.write_unsigned("group_index", record.group_index, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupMember, Reader), DecodeError) {
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(member_flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(details, reader) <- result.try(group_character.read(reader))
  use #(group_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    GroupMember(
      realm_id:,
      character_id:,
      member_flags:,
      details:,
      group_index:,
    ),
    reader,
  ))
}
