//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one invite of the 0x03BA list: the invite's
//// id, the identity of the character who sent it, the character's name, class,
//// path and level, the note it came with, and the days until it expires. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x3ba` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type FriendshipInvite {
  FriendshipInvite(
    invite_id: Int,
    realm_id: Int,
    character_id: Int,
    /// Open: What do the values 1 to 7 of the invite's state mean? The client
    /// reads only whether it is 0 (the Lua table's bIsNew) and uses no other
    /// value.
    state: Int,
    days_until_expiry: Int,
    note: String,
    character_name: String,
    class_id: Int,
    path_id: Int,
    level: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: FriendshipInvite) -> Writer {
  writer
  |> bit_stream.write_unsigned("invite_id", record.invite_id, 64)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("state", record.state, 3)
  |> bit_stream.write_float32_bits(
    "days_until_expiry",
    record.days_until_expiry,
  )
  |> bit_stream.write_wide_text("note", record.note)
  |> bit_stream.write_wide_text("character_name", record.character_name)
  |> bit_stream.write_unsigned("class_id", record.class_id, 14)
  |> bit_stream.write_unsigned("path_id", record.path_id, 3)
  |> bit_stream.write_unsigned("level", record.level, 8)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(FriendshipInvite, Reader), DecodeError) {
  use #(invite_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(state, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(days_until_expiry, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(character_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(path_id, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  Ok(#(
    FriendshipInvite(
      invite_id:,
      realm_id:,
      character_id:,
      state:,
      days_until_expiry:,
      note:,
      character_name:,
      class_id:,
      path_id:,
      level:,
    ),
    reader,
  ))
}
