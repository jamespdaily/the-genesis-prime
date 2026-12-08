//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one residence of the 0x04DF list in the
//// client's wire order: the realm, the residence id, the neighbourhood id, the
//// owner character id, the community owner id, the type (5 is tested by
//// CurrentResidence), the tile, the name, the HousingPropertyInfo id, eleven
//// 32-bit values, 64 raw bytes and the remove flag (opcode.0x4df); the names
//// of the neighbourhood id, the eleven values and the 64 bytes are bezgelor's
//// and no client reader confirms them. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x4df` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type HousingResidence {
  HousingResidence(
    realm: Int,
    residence_id: Int,
    /// Open: What does the client use the neighbourhood id (record offset 0x10)
    /// for? Its name is bezgelor's and no client reader confirms it
    /// (opcode.0x4df).
    neighbourhood_id: Int,
    owner_character_id: Int,
    community_owner_id: Int,
    residence_type: Int,
    tile: Int,
    name: String,
    property_info_id: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x3c
    /// for? Its name (bezgelor: residence info) is not confirmed by a client
    /// reader (opcode.0x4df).
    field_10: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x40
    /// for? Its name (bezgelor: wallpaper) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_11: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x44
    /// for? Its name (bezgelor: entryway) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_12: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x48
    /// for? Its name (bezgelor: roof) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_13: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x4c
    /// for? Its name (bezgelor: door) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_14: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x50
    /// for? Its name (bezgelor: sky) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_15: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x54
    /// for? Its name (bezgelor: music) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_16: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x58
    /// for? Its name (bezgelor: ground) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_17: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x5c
    /// for? Its name (bezgelor: flags) is not confirmed by a client reader
    /// (opcode.0x4df).
    field_18: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x60
    /// for? Its name (bezgelor: harvest split) is not confirmed by a client
    /// reader (opcode.0x4df).
    field_19: Int,
    /// Open: What does the client use the 32-bit value at record offset 0x64
    /// for? Its name (bezgelor: garden split) is not confirmed by a client
    /// reader (opcode.0x4df).
    field_20: Int,
    /// Open: What do the 64 raw bytes (ReadBytesAsBits 0x40) hold? Their name
    /// is bezgelor's and no client reader confirms it (opcode.0x4df).
    field_21: BitArray,
    remove: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: HousingResidence) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm", record.realm, 14)
  |> bit_stream.write_unsigned("residence_id", record.residence_id, 64)
  |> bit_stream.write_unsigned("neighbourhood_id", record.neighbourhood_id, 64)
  |> bit_stream.write_unsigned(
    "owner_character_id",
    record.owner_character_id,
    64,
  )
  |> bit_stream.write_unsigned(
    "community_owner_id",
    record.community_owner_id,
    64,
  )
  |> bit_stream.write_unsigned("residence_type", record.residence_type, 14)
  |> bit_stream.write_unsigned("tile", record.tile, 32)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("property_info_id", record.property_info_id, 32)
  |> bit_stream.write_unsigned("field_10", record.field_10, 32)
  |> bit_stream.write_unsigned("field_11", record.field_11, 32)
  |> bit_stream.write_unsigned("field_12", record.field_12, 32)
  |> bit_stream.write_unsigned("field_13", record.field_13, 32)
  |> bit_stream.write_unsigned("field_14", record.field_14, 32)
  |> bit_stream.write_unsigned("field_15", record.field_15, 32)
  |> bit_stream.write_unsigned("field_16", record.field_16, 32)
  |> bit_stream.write_unsigned("field_17", record.field_17, 32)
  |> bit_stream.write_unsigned("field_18", record.field_18, 32)
  |> bit_stream.write_unsigned("field_19", record.field_19, 32)
  |> bit_stream.write_unsigned("field_20", record.field_20, 32)
  |> bit_stream.write_raw_bytes("field_21", record.field_21, 64)
  |> bit_stream.write_unsigned("remove", record.remove, 1)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(HousingResidence, Reader), DecodeError) {
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(neighbourhood_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(owner_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(community_owner_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(residence_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(tile, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(property_info_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(field_10, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_11, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_12, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_13, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_14, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_15, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_16, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_17, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_18, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_19, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_20, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_21, reader) <- result.try(bit_stream.read_raw_bytes(reader, 64))
  use #(remove, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  Ok(#(
    HousingResidence(
      realm:,
      residence_id:,
      neighbourhood_id:,
      owner_character_id:,
      community_owner_id:,
      residence_type:,
      tile:,
      name:,
      property_info_id:,
      field_10:,
      field_11:,
      field_12:,
      field_13:,
      field_14:,
      field_15:,
      field_16:,
      field_17:,
      field_18:,
      field_19:,
      field_20:,
      field_21:,
      remove:,
    ),
    reader,
  ))
}
