//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03AA (account_presence), server to client: an account's presence
//// state; for the player's own account id it confirms the state the client
//// asked. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x3aa` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import gleam/result

/// The message's number.
pub const message_id = 0x03AA

/// The body of message 0x03AA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountPresence {
  AccountPresence(account_id: Int, presence: FriendshipPresence)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountPresence) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("account_id", message.account_id, 32)
  |> bit_stream.write_unsigned(
    "presence",
    friendship_presence.to_value(message.presence),
    3,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountPresence, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(presence, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let presence = friendship_presence.from_value(presence)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountPresence(account_id:, presence:))
}
