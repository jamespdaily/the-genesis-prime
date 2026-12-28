//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0262 (unit_create_destructible), server to client: creates a unit
//// of type 2, a destructible: only the Creature2 id as type data, with no
//// quest checklist index, then the values of a player's create as a creature's
//// (stat 0 is its health, which the client creates the unit dead without; the
//// movement commands; both factions; the display info). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x262.destructible` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import gleam/result

/// The message's number.
pub const message_id = 0x0262

/// The body of message 0x0262, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitCreateDestructible {
  UnitCreateDestructible(unit_id: Int, creature_id: Int, tail: UnitCreateTail)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: UnitCreateDestructible,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_constant("unit_type", 2, 6)
  |> bit_stream.write_unsigned("creature_id", message.creature_id, 18)
  |> unit_create_tail.write(message.tail)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitCreateDestructible, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use reader <- result.try(bit_stream.read_constant(reader, "unit_type", 6, 2))
  use #(creature_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(tail, reader) <- result.try(unit_create_tail.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitCreateDestructible(unit_id:, creature_id:, tail:))
}
