//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03A7 (account_set_presence), client to server: the client sets
//// the player's presence state, at most once in 800 ms. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3a7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import gleam/result

/// The message's number.
pub const message_id = 0x03A7

/// The body of message 0x03A7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountSetPresence {
  AccountSetPresence(presence: FriendshipPresence)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountSetPresence) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "presence",
    friendship_presence.to_value(message.presence),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountSetPresence, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(presence, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let presence = friendship_presence.from_value(presence)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountSetPresence(presence:))
}
