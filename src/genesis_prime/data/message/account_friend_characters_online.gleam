//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0399 (account_friend_characters_online), server to client:
//// characters of an account friend came online: the client stores the friend's
//// presence and adds or updates each character; it does not clear the friend's
//// last-online time. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x399` names the message.

import genesis_prime/data/message/account_friend_character.{
  type AccountFriendCharacter,
}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import gleam/result

/// The message's number.
pub const message_id = 0x0399

/// The body of message 0x0399, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendCharactersOnline {
  AccountFriendCharactersOnline(
    account_id: Int,
    presence: FriendshipPresence,
    characters: List(AccountFriendCharacter),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendCharactersOnline,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("account_id", message.account_id, 16)
  |> bit_stream.write_unsigned(
    "presence",
    friendship_presence.to_value(message.presence),
    3,
  )
  |> bit_stream.write_array(
    "characters",
    message.characters,
    32,
    account_friend_character.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(AccountFriendCharactersOnline, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(presence, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let presence = friendship_presence.from_value(presence)
  use #(characters, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    account_friend_character.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendCharactersOnline(account_id:, presence:, characters:))
}
