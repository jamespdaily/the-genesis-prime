//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of the friendship list, which the
//// client keys by its friendship id (an id below 2^48 is shown as temporary);
//// the realm and character id are the identity of the character it is about,
//// the note is kept beside it, and the type says whether it is a friend,
//// ignore, rival or friend and rival entry. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3be` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type FriendshipEntry {
  FriendshipEntry(
    friendship_id: Int,
    realm_id: Int,
    character_id: Int,
    note: String,
    friendship_type: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: FriendshipEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("friendship_id", record.friendship_id, 64)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_wide_text("note", record.note)
  |> bit_stream.write_unsigned("friendship_type", record.friendship_type, 4)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(FriendshipEntry, Reader), DecodeError) {
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(friendship_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  Ok(#(
    FriendshipEntry(
      friendship_id:,
      realm_id:,
      character_id:,
      note:,
      friendship_type:,
    ),
    reader,
  ))
}
