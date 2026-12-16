//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a place the client keeps for a group
//// member: a 14-bit value, a 15-bit value and two 32-bit values; the client
//// reads them in this order and what each one is was not traced. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `0x1400a8bf0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GroupPlace {
  GroupPlace(
    /// Open: Is this 14-bit value the realm id of the member's place? The
    /// reader keeps it and no use was traced.
    realm_id: Int,
    /// Open: Is this 15-bit value the zone id of the member's place? The reader
    /// keeps it and no use was traced.
    zone_id: Int,
    /// Open: Is this 32-bit value the map id of the member's place? The reader
    /// keeps it and no use was traced.
    map_id: Int,
    /// Open: Is this 32-bit value the phase of the member's place? The reader
    /// keeps it and no use was traced.
    phase_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GroupPlace) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("zone_id", record.zone_id, 15)
  |> bit_stream.write_unsigned("map_id", record.map_id, 32)
  |> bit_stream.write_unsigned("phase_id", record.phase_id, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GroupPlace, Reader), DecodeError) {
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(zone_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(map_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(phase_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(GroupPlace(realm_id:, zone_id:, map_id:, phase_id:), reader))
}
