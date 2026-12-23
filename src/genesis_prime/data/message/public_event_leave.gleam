//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0113 (public_event_leave), server to client: the client leaves a
//// public event; a client that does not take part in it does nothing. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x113` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/public_event_leave_reason.{
  type PublicEventLeaveReason,
}
import gleam/result

/// The message's number.
pub const message_id = 0x0113

/// The body of message 0x0113, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PublicEventLeave {
  PublicEventLeave(event_id: Int, reason: PublicEventLeaveReason)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PublicEventLeave) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_unsigned(
    "reason",
    public_event_leave_reason.to_value(message.reason),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PublicEventLeave, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let reason = public_event_leave_reason.from_value(reason)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PublicEventLeave(event_id:, reason:))
}
