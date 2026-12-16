//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03BC (friendship_invite_response), client to server: the client
//// answers an invite by its id: 0 Mutual (the Accept button of the invite
//// list), 1 Accept, 2 Decline, 3 Ignore
//// (lua.FriendshipLib.FriendshipResponse); the client raises result 7 itself
//// for an id it does not hold and sends nothing, and its writer takes 3 bits,
//// so 4 to 7 can arrive. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x3bc` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_invite_answer.{
  type FriendshipInviteAnswer,
}
import gleam/result

/// The message's number.
pub const message_id = 0x03BC

/// The body of message 0x03BC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipInviteResponse {
  FriendshipInviteResponse(invite_id: Int, response: FriendshipInviteAnswer)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipInviteResponse,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("invite_id", message.invite_id, 64)
  |> bit_stream.write_unsigned(
    "response",
    friendship_invite_answer.to_value(message.response),
    3,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipInviteResponse, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(invite_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(response, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let response = friendship_invite_answer.from_value(response)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipInviteResponse(invite_id:, response:))
}
