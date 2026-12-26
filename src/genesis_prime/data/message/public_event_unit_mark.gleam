//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one thing a unit counts toward: a public
//// event or an objective of one, told apart by its kind. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `0x14007bfb0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/public_event_unit_mark_kind.{
  type PublicEventUnitMarkKind,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventUnitMark {
  PublicEventUnitMark(id: Int, kind: PublicEventUnitMarkKind)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PublicEventUnitMark,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("id", record.id, 32)
  |> bit_stream.write_unsigned(
    "kind",
    public_event_unit_mark_kind.to_value(record.kind),
    3,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventUnitMark, Reader), DecodeError) {
  use #(id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let kind = public_event_unit_mark_kind.from_value(kind)
  Ok(#(PublicEventUnitMark(id:, kind:), reader))
}
