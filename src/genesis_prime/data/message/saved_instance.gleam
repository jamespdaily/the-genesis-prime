//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one saved instance: its id, its World, when
//// it resets as a Windows file time, the days until then and its prime level.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x71a` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type SavedInstance {
  SavedInstance(
    saved_instance_id: Int,
    world_id: Int,
    expires_file_time: Int,
    days_from_now: Int,
    prime_level: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: SavedInstance) -> Writer {
  writer
  |> bit_stream.write_unsigned(
    "saved_instance_id",
    record.saved_instance_id,
    64,
  )
  |> bit_stream.write_unsigned("world_id", record.world_id, 15)
  |> bit_stream.write_unsigned(
    "expires_file_time",
    record.expires_file_time,
    64,
  )
  |> bit_stream.write_float32_bits("days_from_now", record.days_from_now)
  |> bit_stream.write_unsigned("prime_level", record.prime_level, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(SavedInstance, Reader), DecodeError) {
  use #(saved_instance_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(world_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(expires_file_time, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(days_from_now, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(prime_level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    SavedInstance(
      saved_instance_id:,
      world_id:,
      expires_file_time:,
      days_from_now:,
      prime_level:,
    ),
    reader,
  ))
}
