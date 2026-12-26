//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0262 (unit_create_pet), server to client: creates a unit of type
//// 24, a player's pet, in the world: the Creature2 id, the unit id of the
//// player who owns it, a value the client does not read and a name it takes
//// only when the creature has none, then the values of a creature's create:
//// the stats (stat 0 is health and stat 10 the level), the movement commands,
//// the properties (property 7 is Base Health, else the maximum health is 1),
//// both factions and the display info. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x262.pet` names
//// the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import gleam/result

/// The message's number.
pub const message_id = 0x0262

/// The body of message 0x0262, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitCreatePet {
  UnitCreatePet(
    unit_id: Int,
    creature_id: Int,
    owner_unit_id: Int,
    /// Safe by `opcode.0x262.pet`: the client's code gives this field no use
    /// the server needs, and that fact shows its value is safe.
    unread_4: Int,
    name: String,
    tail: UnitCreateTail,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitCreatePet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_constant("unit_type", 24, 6)
  |> bit_stream.write_unsigned("creature_id", message.creature_id, 17)
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_unsigned("unread_4", message.unread_4, 15)
  |> bit_stream.write_wide_text("name", message.name)
  |> unit_create_tail.write(message.tail)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitCreatePet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use reader <- result.try(bit_stream.read_constant(reader, "unit_type", 6, 24))
  use #(creature_id, reader) <- result.try(bit_stream.read_unsigned(reader, 17))
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(unread_4, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(tail, reader) <- result.try(unit_create_tail.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitCreatePet(
    unit_id:,
    creature_id:,
    owner_unit_id:,
    unread_4:,
    name:,
    tail:,
  ))
}
