//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0982 (generic_unlock_added), server to client: one generic unlock
//// granted to the account: the GenericUnlockEntry id, 14 bits; the client
//// marks it held and shows nothing, the text comes from message 0x985. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x982` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0982

/// The body of message 0x0982, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GenericUnlockAdded {
  GenericUnlockAdded(entry_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GenericUnlockAdded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("entry_id", message.entry_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GenericUnlockAdded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GenericUnlockAdded(entry_id:))
}
