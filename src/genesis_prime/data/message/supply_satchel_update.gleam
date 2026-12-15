//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0199 (supply_satchel_update), server to client: one supply
//// satchel count: the client stores the count under the material id, and on a
//// rise raises its own loot line for the rise (opcode.0x199). Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x199` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0199

/// The body of message 0x0199, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SupplySatchelUpdate {
  SupplySatchelUpdate(material_id: Int, stack_count: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SupplySatchelUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("material_id", message.material_id, 14)
  |> bit_stream.write_unsigned("stack_count", message.stack_count, 16)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SupplySatchelUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(material_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(stack_count, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SupplySatchelUpdate(material_id:, stack_count:))
}
