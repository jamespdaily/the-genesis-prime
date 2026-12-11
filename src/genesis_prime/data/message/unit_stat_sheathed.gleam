//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a 0x938 of stat 15: the unit's weapon is
//// sheathed (non-zero) or drawn (0), which the client reads with ApplyUnitStat
//// case 15 (0x140470650); that the server sends it for the toggle key is
//// client code, retail unchecked. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `unit.weapon_sheathed` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type UnitStatSheathed {
  UnitStatSheathed(value: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: UnitStatSheathed) -> Writer {
  writer
  |> bit_stream.write_constant("stat", 16, 5)
  |> bit_stream.write_unsigned("value", record.value, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(UnitStatSheathed, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "stat", 5, 16))
  use #(value, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(UnitStatSheathed(value:), reader))
}
