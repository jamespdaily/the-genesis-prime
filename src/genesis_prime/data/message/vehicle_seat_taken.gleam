//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x086F (vehicle_seat_taken), server to client: a unit takes a seat
//// of a vehicle or mount: the vehicle's unit id and the seat with its
//// passenger. The client puts the passenger's weapon away. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x86f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/vehicle_seat.{type VehicleSeat}
import gleam/result

/// The message's number.
pub const message_id = 0x086F

/// The body of message 0x086F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type VehicleSeatTaken {
  VehicleSeatTaken(vehicle_unit_id: Int, seat: VehicleSeat)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: VehicleSeatTaken) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("vehicle_unit_id", message.vehicle_unit_id, 32)
  |> vehicle_seat.write(message.seat)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VehicleSeatTaken, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(vehicle_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(seat, reader) <- result.try(vehicle_seat.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(VehicleSeatTaken(vehicle_unit_id:, seat:))
}
