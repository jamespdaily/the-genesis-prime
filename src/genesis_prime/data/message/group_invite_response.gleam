//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x041A (group_invite_response), client to server: the client
//// answers a group invite: the invite id it stored from message 0x41f, a bit
//// that is 1 to accept and 0 to decline, and a 32-bit roles word that the
//// accept sends as the Lua argument says (the stock window sends 0) and the
//// decline sends as 0; the accept does nothing while the stored id is 0. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x41a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x041A

/// The body of message 0x041A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupInviteResponse {
  GroupInviteResponse(
    invite_id: Int,
    accepted: Int,
    /// Open: Which role bits can the Lua argument of GroupLib.AcceptInvite set?
    /// The writer sends the 32-bit value the script gave and the stock window
    /// gives none.
    roles: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupInviteResponse) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("invite_id", message.invite_id, 64)
  |> bit_stream.write_unsigned("accepted", message.accepted, 1)
  |> bit_stream.write_unsigned("roles", message.roles, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupInviteResponse, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(invite_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(accepted, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(roles, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupInviteResponse(invite_id:, accepted:, roles:))
}
