//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0397 (account_friend_invite_by_email), client to server: the
//// client invites the account registered to this email to be an account
//// friend, after it has checked the email against text rule 21 and the note
//// against text rule 22. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x397` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0397

/// The body of message 0x0397, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendInviteByEmail {
  AccountFriendInviteByEmail(email: String, note: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendInviteByEmail,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("email", message.email)
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(AccountFriendInviteByEmail, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(email, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendInviteByEmail(email:, note:))
}
