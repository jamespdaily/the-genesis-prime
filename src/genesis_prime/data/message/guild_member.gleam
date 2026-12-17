//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one member record of a guild: the
//// character's identity, rank, name, gender, class, path, level, days since
//// last online (0 is online), PvP wins and losses, note and community plot
//// index; the client's roster row builder 0x1405808c0 gives them to Lua as
//// nRank (value + 1), strName, eClass, ePathType, nLevel, fLastOnline,
//// nPvPWins, nPvPLosses, strNote and nCommunityReservedPlotIndex. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `0x140090590` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildMember {
  GuildMember(
    realm_id: Int,
    character_id: Int,
    rank_index: Int,
    name: String,
    gender: Int,
    class_id: Int,
    path: Int,
    level: Int,
    last_online_days: Int,
    pvp_wins: Int,
    pvp_losses: Int,
    /// Open: What does the client use the value at offset 0x3c of the member
    /// record for? The roster row builder reads nPvPDraws from the object field
    /// it reads nPvPLosses from, and no reader of this value was found
    /// (0x140090590).
    field_12: Int,
    note: String,
    /// Open: What do the bits of the value at offset 0x48 of the member record
    /// mean? The client keeps bit 1 at guild offset 0x37c for the player's own
    /// entry and its use was not traced (0x140090590).
    field_14: Int,
    plot_index: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildMember) -> Writer {
  writer
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("rank_index", record.rank_index, 32)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("gender", record.gender, 2)
  |> bit_stream.write_unsigned("class_id", record.class_id, 32)
  |> bit_stream.write_unsigned("path", record.path, 32)
  |> bit_stream.write_unsigned("level", record.level, 32)
  |> bit_stream.write_float32_bits("last_online_days", record.last_online_days)
  |> bit_stream.write_unsigned("pvp_wins", record.pvp_wins, 32)
  |> bit_stream.write_unsigned("pvp_losses", record.pvp_losses, 32)
  |> bit_stream.write_unsigned("field_12", record.field_12, 32)
  |> bit_stream.write_wide_text("note", record.note)
  |> bit_stream.write_unsigned("field_14", record.field_14, 32)
  |> bit_stream.write_unsigned("plot_index", record.plot_index, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildMember, Reader), DecodeError) {
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rank_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(gender, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(last_online_days, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(pvp_wins, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pvp_losses, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_12, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(field_14, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plot_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    GuildMember(
      realm_id:,
      character_id:,
      rank_index:,
      name:,
      gender:,
      class_id:,
      path:,
      level:,
      last_online_days:,
      pvp_wins:,
      pvp_losses:,
      field_12:,
      note:,
      field_14:,
      plot_index:,
    ),
    reader,
  ))
}
