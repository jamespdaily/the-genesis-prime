//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one store category: its name and
//// description, its id, its parent and its place among the parent children.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `0x1400a1170` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreCategory {
  StoreCategory(
    name: String,
    description: String,
    category_id: Int,
    parent_id: Int,
    position: Int,
    displayable: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreCategory) -> Writer {
  writer
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_wide_text("description", record.description)
  |> bit_stream.write_unsigned("category_id", record.category_id, 32)
  |> bit_stream.write_unsigned("parent_id", record.parent_id, 32)
  |> bit_stream.write_unsigned("position", record.position, 32)
  |> bit_stream.write_unsigned("displayable", record.displayable, 1)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(StoreCategory, Reader), DecodeError) {
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(description, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(category_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(parent_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(position, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(displayable, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  Ok(#(
    StoreCategory(
      name:,
      description:,
      category_id:,
      parent_id:,
      position:,
      displayable:,
    ),
    reader,
  ))
}
