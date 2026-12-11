//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one master-loot candidate of a loot: a
//// realm id and a character id, read by ReadRealmCharacterId (0x1400852f0);
//// the client copies the list into the loot's entry and no use of the
//// candidates was found (0x1400a4920). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x1400a4920` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type LootMasterEntry {
  LootMasterEntry(
    /// Open: What does the client do with the candidate's realm id? The entry
    /// keeps the pair and no use of it was found (0x1400a4920).
    realm_id: Int,
    /// Open: What does the client do with the candidate's character id? The
    /// entry keeps the pair and no use of it was found (0x1400a4920).
    character_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: LootMasterEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(LootMasterEntry, Reader), DecodeError) {
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  Ok(#(LootMasterEntry(realm_id:, character_id:), reader))
}
