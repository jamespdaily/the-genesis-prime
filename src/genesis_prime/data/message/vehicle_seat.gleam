//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one seat of a vehicle or mount: the seat
//// type (0 pilot, 1 passenger, 2 gunner), the seat position and the
//// passenger's unit id. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x1400966e0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type VehicleSeat {
  VehicleSeat(seat_type: Int, seat_position: Int, passenger_unit_id: Int)
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: VehicleSeat) -> Writer {
  writer
  |> bit_stream.write_unsigned("seat_type", record.seat_type, 2)
  |> bit_stream.write_unsigned("seat_position", record.seat_position, 3)
  |> bit_stream.write_unsigned(
    "passenger_unit_id",
    record.passenger_unit_id,
    32,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(VehicleSeat, Reader), DecodeError) {
  use #(seat_type, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(seat_position, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(passenger_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  Ok(#(VehicleSeat(seat_type:, seat_position:, passenger_unit_id:), reader))
}
