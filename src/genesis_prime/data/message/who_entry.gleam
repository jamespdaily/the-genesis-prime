//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one player of a /who answer: name, realm
//// name, level, race, class, sex, faction, path and WorldZone id; the client
//// drops an entry whose path is above 3 or whose WorldZone has no row. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x95a` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type WhoEntry {
  WhoEntry(
    name: String,
    /// Open: What does the realm name of a who entry show? The client reads it
    /// and does not put it in the entry's table (opcode.0x95a); the server
    /// sends the realm's name.
    /// Safe by `opcode.0x95a`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    realm_name: String,
    level: Int,
    race_id: Int,
    class_id: Int,
    sex: Int,
    faction_id: Int,
    path: Int,
    world_zone_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: WhoEntry) -> Writer {
  writer
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_wide_text("realm_name", record.realm_name)
  |> bit_stream.write_unsigned("level", record.level, 32)
  |> bit_stream.write_unsigned("race_id", record.race_id, 5)
  |> bit_stream.write_unsigned("class_id", record.class_id, 5)
  |> bit_stream.write_unsigned("sex", record.sex, 2)
  |> bit_stream.write_unsigned("faction_id", record.faction_id, 14)
  |> bit_stream.write_unsigned("path", record.path, 3)
  |> bit_stream.write_unsigned("world_zone_id", record.world_zone_id, 15)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(WhoEntry, Reader), DecodeError) {
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(realm_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(sex, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(world_zone_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  Ok(#(
    WhoEntry(
      name:,
      realm_name:,
      level:,
      race_id:,
      class_id:,
      sex:,
      faction_id:,
      path:,
      world_zone_id:,
    ),
    reader,
  ))
}
