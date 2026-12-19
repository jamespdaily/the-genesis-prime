//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0757 (communicator_message), server to client: a
//// CommunicatorMessages row the client takes only when the row's flags have
//// bit 1: with the check bit set the client runs the row's conditions and
//// shows the call, which for a quest the player has no state of marks it
//// Mentioned and answers 0x0360. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x757` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0757

/// The body of message 0x0757, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CommunicatorMessage {
  CommunicatorMessage(row_id: Int, check: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CommunicatorMessage) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("row_id", message.row_id, 15)
  |> bit_stream.write_unsigned("check", message.check, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CommunicatorMessage, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(row_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(check, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CommunicatorMessage(row_id:, check:))
}
