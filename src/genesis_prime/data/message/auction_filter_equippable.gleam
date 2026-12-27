//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: an auction search filter of kind 6:
//// equippable. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x14009a620` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AuctionFilterEquippable {
  AuctionFilterEquippable(
    race_id: Int,
    class_id: Int,
    faction_id: Int,
    level: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AuctionFilterEquippable,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 6, 3)
  |> bit_stream.write_unsigned("race_id", record.race_id, 14)
  |> bit_stream.write_unsigned("class_id", record.class_id, 14)
  |> bit_stream.write_unsigned("faction_id", record.faction_id, 14)
  |> bit_stream.write_unsigned("level", record.level, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AuctionFilterEquippable, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 3, 6))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    AuctionFilterEquippable(race_id:, class_id:, faction_id:, level:),
    reader,
  ))
}
