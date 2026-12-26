//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03BF (friendship_locations_request), client to server: the client
//// asks for the zones of friends: the identities of account friends'
//// characters, then the friendship ids of the character friends; the friends
//// window sends it for the listed friends it shows online. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3bf` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_identity.{type GroupIdentity}
import gleam/result

/// The message's number.
pub const message_id = 0x03BF

/// The body of message 0x03BF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipLocationsRequest {
  FriendshipLocationsRequest(
    account_identities: List(GroupIdentity),
    friendship_ids: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipLocationsRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "account_identities",
    message.account_identities,
    16,
    group_identity.write,
  )
  |> bit_stream.write_unsigned_array(
    "friendship_ids",
    message.friendship_ids,
    8,
    64,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(FriendshipLocationsRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_identities, reader) <- result.try(bit_stream.read_array(
    reader,
    16,
    group_identity.read,
  ))
  use #(friendship_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    8,
    64,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipLocationsRequest(account_identities:, friendship_ids:))
}
