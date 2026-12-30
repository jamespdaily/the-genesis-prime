//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0931 (unit_bones_changed), server to client: a unit's bone values
//// change: the unit and the values, which take the place of the ones the
//// client holds. The client ignores an unknown unit and gives them to the
//// model at the unit's next update. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x931` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0931

/// The body of message 0x0931, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitBonesChanged {
  UnitBonesChanged(unit_id: Int, bone_values: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitBonesChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_float32_array("bone_values", message.bone_values, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitBonesChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bone_values, reader) <- result.try(bit_stream.read_float32_array(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitBonesChanged(unit_id:, bone_values:))
}
