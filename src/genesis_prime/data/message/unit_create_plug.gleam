//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0262 (unit_create_plug), server to client: creates a unit of type
//// 15, a plot's plug: the plot's WorldSocket id, the plug's World id and a
//// 6-bit value as type data, then the values of a player's create as a static
//// object's with no stat and no id; the client loads the plug's world, and
//// then the house's decor, only from this unit (opcode.0x262.plug). Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x262.plug` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import gleam/result

/// The message's number.
pub const message_id = 0x0262

/// The body of message 0x0262, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitCreatePlug {
  UnitCreatePlug(
    unit_id: Int,
    world_socket_id: Int,
    world_id: Int,
    /// Open: What does the client use the plug's 6-bit value for? Its reader
    /// was not traced; the server sends 63, the value bezgelor sends
    /// (opcode.0x262.plug).
    field_6: Int,
    tail: UnitCreateTail,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitCreatePlug) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_constant("unit_type", 15, 6)
  |> bit_stream.write_unsigned("world_socket_id", message.world_socket_id, 14)
  |> bit_stream.write_unsigned("world_id", message.world_id, 15)
  |> bit_stream.write_unsigned("field_6", message.field_6, 6)
  |> unit_create_tail.write(message.tail)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitCreatePlug, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use reader <- result.try(bit_stream.read_constant(reader, "unit_type", 6, 15))
  use #(world_socket_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(world_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(field_6, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  use #(tail, reader) <- result.try(unit_create_tail.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitCreatePlug(unit_id:, world_socket_id:, world_id:, field_6:, tail:))
}
