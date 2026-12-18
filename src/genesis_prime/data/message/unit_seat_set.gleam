//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08CF (unit_seat_set), server to client: a unit sits in a chair or
//// stands up: the unit's id, the chair's unit id (0 stands the unit up) and
//// the bit that keeps the order until an unknown unit appears; the client does
//// nothing for unit 0. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x8cf` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x08CF

/// The body of message 0x08CF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitSeatSet {
  UnitSeatSet(unit_id: Int, chair_unit_id: Int, wait_for_unit: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitSeatSet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("chair_unit_id", message.chair_unit_id, 32)
  |> bit_stream.write_unsigned("wait_for_unit", message.wait_for_unit, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitSeatSet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(chair_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(wait_for_unit, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitSeatSet(unit_id:, chair_unit_id:, wait_for_unit:))
}
