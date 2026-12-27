//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03AE (account_friend_private_note), server to client: the private
//// note the player keeps on an account friend. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3ae` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03AE

/// The body of message 0x03AE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendPrivateNote {
  AccountFriendPrivateNote(friendship_id: Int, note: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendPrivateNote,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("friendship_id", message.friendship_id, 32)
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountFriendPrivateNote, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendPrivateNote(friendship_id:, note:))
}
