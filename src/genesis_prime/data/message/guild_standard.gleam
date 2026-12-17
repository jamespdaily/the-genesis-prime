//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a guild's standard: the background icon,
//// the foreground icon and the scan lines, each one guild_standard_part (the
//// client's GetStandard keys them tBackgroundIcon, tForegroundIcon and
//// tScanLines). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x1400904f0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/guild_standard_part.{type GuildStandardPart}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildStandard {
  GuildStandard(
    background_icon: GuildStandardPart,
    foreground_icon: GuildStandardPart,
    scan_lines: GuildStandardPart,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildStandard) -> Writer {
  writer
  |> guild_standard_part.write(record.background_icon)
  |> guild_standard_part.write(record.foreground_icon)
  |> guild_standard_part.write(record.scan_lines)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildStandard, Reader), DecodeError) {
  use #(background_icon, reader) <- result.try(guild_standard_part.read(reader))
  use #(foreground_icon, reader) <- result.try(guild_standard_part.read(reader))
  use #(scan_lines, reader) <- result.try(guild_standard_part.read(reader))
  Ok(#(GuildStandard(background_icon:, foreground_icon:, scan_lines:), reader))
}
