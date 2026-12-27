//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0096 (cast_bar_shortcut), client to server: the client casts the
//// spell of a slot the server set with message 0x16c: its own id for the cast,
//// the slot on the bar, the bar, the target unit id, 0 for none, then the
//// point's position. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x96` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0096

/// The body of message 0x0096, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CastBarShortcut {
  CastBarShortcut(
    client_cast_id: Int,
    slot: Int,
    bar: Int,
    target_unit_id: Int,
    x: Int,
    y: Int,
    z: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CastBarShortcut) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.write_unsigned("slot", message.slot, 4)
  |> bit_stream.write_unsigned("bar", message.bar, 4)
  |> bit_stream.write_unsigned("target_unit_id", message.target_unit_id, 32)
  |> bit_stream.write_float32_bits("x", message.x)
  |> bit_stream.write_float32_bits("y", message.y)
  |> bit_stream.write_float32_bits("z", message.z)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CastBarShortcut, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(slot, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(bar, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(target_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(x, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(y, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(z, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CastBarShortcut(client_cast_id:, slot:, bar:, target_unit_id:, x:, y:, z:))
}
