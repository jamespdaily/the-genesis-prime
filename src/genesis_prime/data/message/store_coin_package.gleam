//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one real-money coin package of the store,
//// which the server never lists. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `0x1400a1230` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreCoinPackage {
  StoreCoinPackage(
    package_id: Int,
    name: String,
    /// Open: What is the first 32-bit value after the package name?
    field_3: Int,
    /// Open: What is the float of a coin package, a price or a count?
    field_4: Int,
    /// Open: What is the last 32-bit value of a coin package?
    field_5: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreCoinPackage) -> Writer {
  writer
  |> bit_stream.write_unsigned("package_id", record.package_id, 32)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("field_3", record.field_3, 32)
  |> bit_stream.write_float32_bits("field_4", record.field_4)
  |> bit_stream.write_unsigned("field_5", record.field_5, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(StoreCoinPackage, Reader), DecodeError) {
  use #(package_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    StoreCoinPackage(package_id:, name:, field_3:, field_4:, field_5:),
    reader,
  ))
}
