//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03BE (friendship_list), server to client: the character's
//// friendship list: the client stores each entry it does not hold already (an
//// entry is kept by its friendship id) and, when the message is read, marks
//// the list loaded and raises FriendshipLoaded, which the Social window's
//// Contacts tab waits for (it shows "Friends list is loading!" until then);
//// the server sends the character's stored ignored and rival entries in
//// friendship id order, and a count of 0 is enough to end the wait. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3be` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x03BE

/// The body of message 0x03BE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipList {
  FriendshipList(entries: List(FriendshipEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    16,
    friendship_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    16,
    friendship_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipList(entries:))
}
