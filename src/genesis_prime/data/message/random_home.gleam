//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one home of 0x0527: the owner's identity,
//// which a visit of the entry names, the owner's name and the home's name. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x527` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type RandomHome {
  RandomHome(
    realm_id: Int,
    character_id: Int,
    owner_name: String,
    home_name: String,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: RandomHome) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_wide_text("owner_name", record.owner_name)
  |> bit_stream.write_wide_text("home_name", record.home_name)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(RandomHome, Reader), DecodeError) {
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(owner_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(home_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  Ok(#(RandomHome(realm_id:, character_id:, owner_name:, home_name:), reader))
}
