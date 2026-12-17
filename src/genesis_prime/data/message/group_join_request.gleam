//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0424 (group_join_request), server to client: a request to join
//// the player's group: a 64-bit token the client keeps and sends back in
//// message 0x453, and the requester as a group member; the client raises
//// Group_JoinRequest. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x424` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_member.{type GroupMember}
import gleam/result

/// The message's number.
pub const message_id = 0x0424

/// The body of message 0x0424, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupJoinRequest {
  GroupJoinRequest(request_token: Int, member: GroupMember)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupJoinRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("request_token", message.request_token, 64)
  |> group_member.write(message.member)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupJoinRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(request_token, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(member, reader) <- result.try(group_member.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupJoinRequest(request_token:, member:))
}
