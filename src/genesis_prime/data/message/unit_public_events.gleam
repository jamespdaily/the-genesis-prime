//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08BB (unit_public_events), server to client: the public events
//// and objectives one unit counts toward: the client keeps them on the unit it
//// holds, an event only while it takes part in it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x8bb` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/public_event_unit_mark.{
  type PublicEventUnitMark,
}
import gleam/result

/// The message's number.
pub const message_id = 0x08BB

/// The body of message 0x08BB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitPublicEvents {
  UnitPublicEvents(unit_id: Int, marks: List(PublicEventUnitMark))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitPublicEvents) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_array(
    "marks",
    message.marks,
    32,
    public_event_unit_mark.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitPublicEvents, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(marks, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_unit_mark.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitPublicEvents(unit_id:, marks:))
}
