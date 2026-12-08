//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one mission of the 0x06B5 list, as the
//// entry form of reader 0x14008d770 reads it: the PathMission id (15 bits),
//// completed (1 bit) and two 32-bit progress values. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6b5` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PathMissionProgress {
  PathMissionProgress(
    path_mission_id: Int,
    completed: Int,
    /// Open: What does the first 32-bit progress value hold for each mission
    /// type? The client keeps both values in the mission object and reads them
    /// through two slots that are not read, and its count of a mission's
    /// completion may count the set bits of a value for types 5, 6 and 17
    /// (opcode.0x6b5).
    field_3: Int,
    /// Open: What does the second 32-bit progress value hold for each mission
    /// type? The client keeps both values in the mission object and reads them
    /// through two slots that are not read, and its count of a mission's
    /// completion may count the set bits of a value for types 5, 6 and 17
    /// (opcode.0x6b5).
    field_4: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PathMissionProgress,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("path_mission_id", record.path_mission_id, 15)
  |> bit_stream.write_unsigned("completed", record.completed, 1)
  |> bit_stream.write_unsigned("field_3", record.field_3, 32)
  |> bit_stream.write_unsigned("field_4", record.field_4, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PathMissionProgress, Reader), DecodeError) {
  use #(path_mission_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(completed, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    PathMissionProgress(path_mission_id:, completed:, field_3:, field_4:),
    reader,
  ))
}
