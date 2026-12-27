//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03A3 (account_friends_received), server to client: the account
//// friends the client does not hold: it keeps each account it does not hold
//// already and raises FriendshipAccountFriendsRecieved. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3a3` names the message.

import genesis_prime/data/message/account_friend.{type AccountFriend}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03A3

/// The body of message 0x03A3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendsReceived {
  AccountFriendsReceived(friends: List(AccountFriend))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendsReceived,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "friends",
    message.friends,
    32,
    account_friend.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountFriendsReceived, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(friends, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    account_friend.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendsReceived(friends:))
}
