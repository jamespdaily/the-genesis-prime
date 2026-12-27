//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x039A (account_friend_character_offline), server to client: one
//// character of an account friend went offline: the client drops it. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x39a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x039A

/// The body of message 0x039A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendCharacterOffline {
  AccountFriendCharacterOffline(
    account_id: Int,
    realm_id: Int,
    character_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendCharacterOffline,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("account_id", message.account_id, 32)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 16)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(AccountFriendCharacterOffline, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendCharacterOffline(account_id:, realm_id:, character_id:))
}
