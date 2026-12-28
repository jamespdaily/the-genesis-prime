//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08C7 (vehicle_seat_left), server to client: a passenger leaves
//// its seat: the vehicle's unit id and the passenger's. For the player's own
//// unit the client writes its own combat log line. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x8c7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x08C7

/// The body of message 0x08C7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type VehicleSeatLeft {
  VehicleSeatLeft(vehicle_unit_id: Int, passenger_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: VehicleSeatLeft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("vehicle_unit_id", message.vehicle_unit_id, 32)
  |> bit_stream.write_unsigned(
    "passenger_unit_id",
    message.passenger_unit_id,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VehicleSeatLeft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(vehicle_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(passenger_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(VehicleSeatLeft(vehicle_unit_id:, passenger_unit_id:))
}
