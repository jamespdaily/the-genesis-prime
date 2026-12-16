//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03BA (friendship_invites_received), server to client: the friend
//// invites the character holds: the client keeps each invite it does not hold
//// already (an invite is kept by its id) and raises FriendshipInvitesRecieved;
//// an invite whose state is 0 shows as new in the Lua table, and the Friends
//// window's invite list is built from them. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3ba` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}
import gleam/result

/// The message's number.
pub const message_id = 0x03BA

/// The body of message 0x03BA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipInvitesReceived {
  FriendshipInvitesReceived(invites: List(FriendshipInvite))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipInvitesReceived,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "invites",
    message.invites,
    16,
    friendship_invite.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(FriendshipInvitesReceived, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(invites, reader) <- result.try(bit_stream.read_array(
    reader,
    16,
    friendship_invite.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipInvitesReceived(invites:))
}
