//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a unit a Soldier event lists, to defend, to
//// help or escaping. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x67b.fields` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type SoldierEventUnit {
  SoldierEventUnit(unit_id: Int, value: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: SoldierEventUnit) -> Writer {
  writer
  |> bit_stream.write_unsigned("unit_id", record.unit_id, 32)
  |> bit_stream.write_unsigned("value", record.value, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(SoldierEventUnit, Reader), DecodeError) {
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(value, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(SoldierEventUnit(unit_id:, value:), reader))
}
