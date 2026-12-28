//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one account of the 0x03A3 list: the
//// account, the friendship's id, the public note, the days since it was last
//// online (0.0 for none), the private note, the display name, the presence and
//// the characters that are online. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x3a3` names the record.

import genesis_prime/data/message/account_friend_character.{
  type AccountFriendCharacter,
}
import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountFriend {
  AccountFriend(
    account_id: Int,
    friendship_id: Int,
    public_note: String,
    days_since_online: Int,
    private_note: String,
    display_name: String,
    presence: FriendshipPresence,
    characters: List(AccountFriendCharacter),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: AccountFriend) -> Writer {
  writer
  |> bit_stream.write_unsigned("account_id", record.account_id, 32)
  |> bit_stream.write_unsigned("friendship_id", record.friendship_id, 64)
  |> bit_stream.write_wide_text("public_note", record.public_note)
  |> bit_stream.write_float32_bits(
    "days_since_online",
    record.days_since_online,
  )
  |> bit_stream.write_wide_text("private_note", record.private_note)
  |> bit_stream.write_wide_text("display_name", record.display_name)
  |> bit_stream.write_unsigned(
    "presence",
    friendship_presence.to_value(record.presence),
    3,
  )
  |> bit_stream.write_array(
    "characters",
    record.characters,
    32,
    account_friend_character.write,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(AccountFriend, Reader), DecodeError) {
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(public_note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(days_since_online, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(private_note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(display_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(presence, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let presence = friendship_presence.from_value(presence)
  use #(characters, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    account_friend_character.read,
  ))
  Ok(#(
    AccountFriend(
      account_id:,
      friendship_id:,
      public_note:,
      days_since_online:,
      private_note:,
      display_name:,
      presence:,
      characters:,
    ),
    reader,
  ))
}
