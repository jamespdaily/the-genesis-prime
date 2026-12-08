//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03C3 (friendship_removed), server to client: the entry with this
//// friendship id is removed: the client raises FriendshipRemove, deletes the
//// entry, then raises FriendshipPostRemove; an id the client does not hold
//// raises nothing. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x3c3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03C3

/// The body of message 0x03C3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipRemoved {
  FriendshipRemoved(friendship_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipRemoved) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("friendship_id", message.friendship_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipRemoved, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipRemoved(friendship_id:))
}
