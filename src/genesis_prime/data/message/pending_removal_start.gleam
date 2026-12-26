//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0689 (pending_removal_start), server to client: the player will
//// be removed from this world: the client counts 30 seconds down and sends
//// nothing at the end. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x689` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0689

/// The body of message 0x0689, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PendingRemovalStart {
  PendingRemovalStart(reason: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PendingRemovalStart) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("reason", message.reason, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PendingRemovalStart, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PendingRemovalStart(reason:))
}
