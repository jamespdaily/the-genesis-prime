//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x039D (account_friend_private_note_set), client to server: the
//// client sets the private note on an account friend, after it has checked the
//// note against text rule 19. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x39d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x039D

/// The body of message 0x039D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendPrivateNoteSet {
  AccountFriendPrivateNoteSet(
    friendship_id: Int,
    private_data_kind: Int,
    note: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendPrivateNoteSet,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("friendship_id", message.friendship_id, 32)
  |> bit_stream.write_unsigned(
    "private_data_kind",
    message.private_data_kind,
    32,
  )
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(AccountFriendPrivateNoteSet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(private_data_kind, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendPrivateNoteSet(friendship_id:, private_data_kind:, note:))
}
