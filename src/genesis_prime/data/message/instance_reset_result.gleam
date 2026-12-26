//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0155 (instance_reset_result), server to client: an instance
//// reset's result: a 15-bit value the client does not read and whether it
//// succeeded; with no dialog open the client makes a Lua error. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x155` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0155

/// The body of message 0x0155, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InstanceResetResult {
  InstanceResetResult(
    /// Open: Is this 15-bit value the World id of the reset instance? It has
    /// that width, and nothing in the client reads it.
    world_id: Int,
    success: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: InstanceResetResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("world_id", message.world_id, 15)
  |> bit_stream.write_unsigned("success", message.success, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InstanceResetResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(world_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(success, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InstanceResetResult(world_id:, success:))
}
