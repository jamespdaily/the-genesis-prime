//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03CB (friendship_type_changed), server to client: the entry with
//// this friendship id has a new type: the client stores it, raises
//// FriendshipUpdate, queues a character info lookup of the new kind, and for
//// types 0, 1 and 4 removes the identity from its suggested list. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3cb` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03CB

/// The body of message 0x03CB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipTypeChanged {
  FriendshipTypeChanged(friendship_id: Int, friendship_type: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipTypeChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("friendship_id", message.friendship_id, 64)
  |> bit_stream.write_unsigned("friendship_type", message.friendship_type, 4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipTypeChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(friendship_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipTypeChanged(friendship_id:, friendship_type:))
}
