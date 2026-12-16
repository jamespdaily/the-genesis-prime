//// A stub: the type of `group_invite_response`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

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

pub fn encode(message: GroupInviteResponse) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupInviteResponse, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
