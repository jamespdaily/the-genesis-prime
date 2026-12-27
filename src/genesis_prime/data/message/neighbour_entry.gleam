//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one neighbour as 0x0507 and 0x0519 carry
//// it: the key the client files the entry by, a value it never reads, the
//// neighbour's identity and the level the player's home gives it. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x507.entry` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type NeighbourEntry {
  NeighbourEntry(
    key: Int,
    unread_2: Int,
    realm_id: Int,
    character_id: Int,
    level: NeighbourLevel,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: NeighbourEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("key", record.key, 64)
  |> bit_stream.write_unsigned("unread_2", record.unread_2, 64)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned(
    "level",
    neighbour_level.to_value(record.level),
    32,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(NeighbourEntry, Reader), DecodeError) {
  use #(key, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(unread_2, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let level = neighbour_level.from_value(level)
  Ok(#(
    NeighbourEntry(key:, unread_2:, realm_id:, character_id:, level:),
    reader,
  ))
}
