//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0755 (unit_in_use_set), server to client: a unit is in use or
//// free again: the unit's id and the in-use bit; the client does nothing for
//// an unknown unit or an unchanged value, and while the bit is set the unit
//// offers no interaction, so a chair marked in use cannot be clicked. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x755` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0755

/// The body of message 0x0755, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitInUseSet {
  UnitInUseSet(unit_id: Int, in_use: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitInUseSet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("in_use", message.in_use, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitInUseSet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(in_use, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitInUseSet(unit_id:, in_use:))
}
