//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one participant entry of a public event's
//// end. Its fields are listed in `schema.toml` with the client's evidence, and
//// the fact file's `0x14007bb80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/public_event_stats.{type PublicEventStats}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventParticipantStats {
  PublicEventParticipantStats(
    team_id: Int,
    unit_id: Int,
    realm_id: Int,
    character_id: Int,
    class_id: Int,
    path_id: Int,
    stats: PublicEventStats,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PublicEventParticipantStats,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("team_id", record.team_id, 14)
  |> bit_stream.write_unsigned("unit_id", record.unit_id, 32)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("class_id", record.class_id, 32)
  |> bit_stream.write_unsigned("path_id", record.path_id, 32)
  |> public_event_stats.write(record.stats)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventParticipantStats, Reader), DecodeError) {
  use #(team_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(path_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(stats, reader) <- result.try(public_event_stats.read(reader))
  Ok(#(
    PublicEventParticipantStats(
      team_id:,
      unit_id:,
      realm_id:,
      character_id:,
      class_id:,
      path_id:,
      stats:,
    ),
    reader,
  ))
}
