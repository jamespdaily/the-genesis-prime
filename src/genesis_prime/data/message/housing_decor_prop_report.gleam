//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04E6 (housing_decor_prop_report), client to server: where a
//// decor's active prop or a house door stands, which the client reports by
//// itself: the residence, the decor id, the HousingDecorInfo id, the state (0
//// loaded, 1 unloaded, 2 removed), the position and the rotation
//// (opcode.0x4e6). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x4e6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04E6

/// The body of message 0x04E6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecorPropReport {
  HousingDecorPropReport(
    residence_realm: Int,
    residence_id: Int,
    decor_id: Int,
    housing_decor_info_id: Int,
    state: Int,
    position_x: Int,
    position_y: Int,
    position_z: Int,
    rotation_x: Int,
    rotation_y: Int,
    rotation_z: Int,
    rotation_w: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: HousingDecorPropReport,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_realm", message.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_unsigned("decor_id", message.decor_id, 64)
  |> bit_stream.write_unsigned(
    "housing_decor_info_id",
    message.housing_decor_info_id,
    32,
  )
  |> bit_stream.write_unsigned("state", message.state, 3)
  |> bit_stream.write_float32_bits("position_x", message.position_x)
  |> bit_stream.write_float32_bits("position_y", message.position_y)
  |> bit_stream.write_float32_bits("position_z", message.position_z)
  |> bit_stream.write_float32_bits("rotation_x", message.rotation_x)
  |> bit_stream.write_float32_bits("rotation_y", message.rotation_y)
  |> bit_stream.write_float32_bits("rotation_z", message.rotation_z)
  |> bit_stream.write_float32_bits("rotation_w", message.rotation_w)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecorPropReport, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(decor_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(housing_decor_info_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(state, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(position_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(position_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(position_z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(rotation_w, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecorPropReport(
    residence_realm:,
    residence_id:,
    decor_id:,
    housing_decor_info_id:,
    state:,
    position_x:,
    position_y:,
    position_z:,
    rotation_x:,
    rotation_y:,
    rotation_z:,
    rotation_w:,
  ))
}
