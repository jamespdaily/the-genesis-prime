//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one decor in the client's wire order, the
//// same 700 bits in 0x04DE and 0x050B: the residence realm and id, the decor
//// id, the decor type (0 crate, 4 and 6 free placed, 8 mannequin), the
//// mannequin word, the two hook words, the plot index (0x7fffffff for none),
//// the scale, the position, the rotation quaternion, the HousingDecorInfo id
//// (0 removes the decor), the unit id of its active prop, the parent decor id
//// and the colour shift id (opcode.0x4de.decor_entry). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4de.decor_entry` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type DecorEntry {
  DecorEntry(
    residence_realm: Int,
    residence_id: Int,
    decor_id: Int,
    decor_type: Int,
    mannequin_word: Int,
    hook_index: Int,
    second_hook_choice: Int,
    plot_index: Int,
    scale: Int,
    position_x: Int,
    position_y: Int,
    position_z: Int,
    rotation_x: Int,
    rotation_y: Int,
    rotation_z: Int,
    rotation_w: Int,
    housing_decor_info_id: Int,
    active_prop_unit_id: Int,
    parent_decor_id: Int,
    color_shift_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: DecorEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("residence_realm", record.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", record.residence_id, 64)
  |> bit_stream.write_unsigned("decor_id", record.decor_id, 64)
  |> bit_stream.write_unsigned("decor_type", record.decor_type, 32)
  |> bit_stream.write_unsigned("mannequin_word", record.mannequin_word, 32)
  |> bit_stream.write_unsigned("hook_index", record.hook_index, 32)
  |> bit_stream.write_unsigned(
    "second_hook_choice",
    record.second_hook_choice,
    32,
  )
  |> bit_stream.write_unsigned("plot_index", record.plot_index, 32)
  |> bit_stream.write_float32_bits("scale", record.scale)
  |> bit_stream.write_float32_bits("position_x", record.position_x)
  |> bit_stream.write_float32_bits("position_y", record.position_y)
  |> bit_stream.write_float32_bits("position_z", record.position_z)
  |> bit_stream.write_float32_bits("rotation_x", record.rotation_x)
  |> bit_stream.write_float32_bits("rotation_y", record.rotation_y)
  |> bit_stream.write_float32_bits("rotation_z", record.rotation_z)
  |> bit_stream.write_float32_bits("rotation_w", record.rotation_w)
  |> bit_stream.write_unsigned(
    "housing_decor_info_id",
    record.housing_decor_info_id,
    32,
  )
  |> bit_stream.write_unsigned(
    "active_prop_unit_id",
    record.active_prop_unit_id,
    32,
  )
  |> bit_stream.write_unsigned("parent_decor_id", record.parent_decor_id, 64)
  |> bit_stream.write_unsigned("color_shift_id", record.color_shift_id, 14)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(DecorEntry, Reader), DecodeError) {
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(decor_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(decor_type, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(mannequin_word, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(hook_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(second_hook_choice, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(plot_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(scale, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(position_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(position_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(position_z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_w, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(housing_decor_info_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(active_prop_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(parent_decor_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(color_shift_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  Ok(#(
    DecorEntry(
      residence_realm:,
      residence_id:,
      decor_id:,
      decor_type:,
      mannequin_word:,
      hook_index:,
      second_hook_choice:,
      plot_index:,
      scale:,
      position_x:,
      position_y:,
      position_z:,
      rotation_x:,
      rotation_y:,
      rotation_z:,
      rotation_w:,
      housing_decor_info_id:,
      active_prop_unit_id:,
      parent_decor_id:,
      color_shift_id:,
    ),
    reader,
  ))
}
