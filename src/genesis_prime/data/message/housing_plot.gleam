//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one plot of the 0x04E1 list in the client's
//// wire order: the index, the plug item id, the plug facing, the
//// HousingPlotInfo id, two blocks of 20 raw bytes, the upkeep charges, the
//// upkeep time (a float of days, held as its 32 bits), the build state (3
//// bits), the build stage (an index into the HousingBuild row's model array),
//// the build bonus and the build start time (floats held as their 32 bits);
//// the client reads and stores the facing, the two blocks, the upkeep and the
//// bonus but their display is not traced (opcode.0x4e1). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4e1` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type HousingPlot {
  HousingPlot(
    index: Int,
    plug_item_id: Int,
    /// Open: What does the client do with a plot's plug facing? The reader
    /// reads and stores it and its display was not traced (opcode.0x4e1).
    plug_facing: Int,
    plot_info_id: Int,
    /// Open: What does the client do with the first block of 20 raw bytes
    /// (bezgelor: five 32-bit contributions)? The reader reads and stores it
    /// and its display was not traced (opcode.0x4e1).
    field_5: BitArray,
    /// Open: What does the client do with the second block of 20 raw bytes
    /// (bezgelor: five 32-bit decay values)? The reader reads and stores it and
    /// its display was not traced (opcode.0x4e1).
    field_6: BitArray,
    /// Open: What does the client do with the upkeep charges? The reader reads
    /// and stores them and their display was not traced (opcode.0x4e1).
    upkeep_charges: Int,
    /// Open: What does the client show of the upkeep time, which it passes to
    /// FileTimeFromDays? Its display was not traced (opcode.0x4e1).
    upkeep_time: Int,
    build_state: Int,
    build_stage: Int,
    /// Open: What does the client do with the build bonus? The reader reads and
    /// stores it and its display was not traced (opcode.0x4e1).
    build_bonus: Int,
    /// Open: What does the client do with the build start time? The reader
    /// reads and stores it and its display was not traced (opcode.0x4e1).
    build_start_time: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: HousingPlot) -> Writer {
  writer
  |> bit_stream.write_unsigned("index", record.index, 32)
  |> bit_stream.write_unsigned("plug_item_id", record.plug_item_id, 32)
  |> bit_stream.write_unsigned("plug_facing", record.plug_facing, 32)
  |> bit_stream.write_unsigned("plot_info_id", record.plot_info_id, 32)
  |> bit_stream.write_raw_bytes("field_5", record.field_5, 20)
  |> bit_stream.write_raw_bytes("field_6", record.field_6, 20)
  |> bit_stream.write_unsigned("upkeep_charges", record.upkeep_charges, 32)
  |> bit_stream.write_float32_bits("upkeep_time", record.upkeep_time)
  |> bit_stream.write_unsigned("build_state", record.build_state, 3)
  |> bit_stream.write_unsigned("build_stage", record.build_stage, 32)
  |> bit_stream.write_float32_bits("build_bonus", record.build_bonus)
  |> bit_stream.write_float32_bits("build_start_time", record.build_start_time)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(HousingPlot, Reader), DecodeError) {
  use #(index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plug_item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plug_facing, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plot_info_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_5, reader) <- result.try(bit_stream.read_raw_bytes(reader, 20))
  use #(field_6, reader) <- result.try(bit_stream.read_raw_bytes(reader, 20))
  use #(upkeep_charges, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(upkeep_time, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(build_state, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(build_stage, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(build_bonus, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(build_start_time, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  Ok(#(
    HousingPlot(
      index:,
      plug_item_id:,
      plug_facing:,
      plot_info_id:,
      field_5:,
      field_6:,
      upkeep_charges:,
      upkeep_time:,
      build_state:,
      build_stage:,
      build_bonus:,
      build_start_time:,
    ),
    reader,
  ))
}
