//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0262 (unit_create_mount), server to client: creates a unit of
//// type 7, a mount, in the world: the Creature2 id, the UnitVehicle id, the
//// unit id of the player who owns it and the seats with their passengers, then
//// the values of a creature's create. A mount with no health is created dead,
//// and a passenger the client does not hold yet is not seated. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x262.mount` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import genesis_prime/data/message/vehicle_seat.{type VehicleSeat}
import gleam/result

/// The message's number.
pub const message_id = 0x0262

/// The body of message 0x0262, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitCreateMount {
  UnitCreateMount(
    unit_id: Int,
    creature_id: Int,
    vehicle_id: Int,
    owner_unit_id: Int,
    seats: List(VehicleSeat),
    tail: UnitCreateTail,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitCreateMount) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_constant("unit_type", 7, 6)
  |> bit_stream.write_unsigned("creature_id", message.creature_id, 18)
  |> bit_stream.write_unsigned("vehicle_id", message.vehicle_id, 14)
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_array("seats", message.seats, 3, vehicle_seat.write)
  |> unit_create_tail.write(message.tail)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitCreateMount, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use reader <- result.try(bit_stream.read_constant(reader, "unit_type", 6, 7))
  use #(creature_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(vehicle_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(seats, reader) <- result.try(bit_stream.read_array(
    reader,
    3,
    vehicle_seat.read,
  ))
  use #(tail, reader) <- result.try(unit_create_tail.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitCreateMount(
    unit_id:,
    creature_id:,
    vehicle_id:,
    owner_unit_id:,
    seats:,
    tail:,
  ))
}
