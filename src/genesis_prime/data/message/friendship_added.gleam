//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03B5 (friendship_added), server to client: one friendship entry
//// added: the body is the 0x03BE list's entry layout alone, which the same
//// reader reads; the client makes the entry, queues its character info and
//// realm name lookups, raises FriendshipAdd and removes the identity from its
//// suggested list. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x3b5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x03B5

/// The body of message 0x03B5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipAdded {
  FriendshipAdded(entry: FriendshipEntry)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipAdded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> friendship_entry.write(message.entry)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipAdded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry, reader) <- result.try(friendship_entry.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipAdded(entry:))
}
