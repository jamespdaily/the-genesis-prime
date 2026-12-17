//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A2 (guild_member_removed), server to client: a member leaves a
//// guild: the guild's identity, the removed member's identity and the guild's
//// new member and online counts. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x4a2` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04A2

/// The body of message 0x04A2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildMemberRemoved {
  GuildMemberRemoved(
    realm_id: Int,
    guild_id: Int,
    removed_realm_id: Int,
    removed_character_id: Int,
    member_count: Int,
    online_count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildMemberRemoved) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("removed_realm_id", message.removed_realm_id, 14)
  |> bit_stream.write_unsigned(
    "removed_character_id",
    message.removed_character_id,
    64,
  )
  |> bit_stream.write_unsigned("member_count", message.member_count, 16)
  |> bit_stream.write_unsigned("online_count", message.online_count, 16)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildMemberRemoved, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(removed_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(removed_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(member_count, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(online_count, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildMemberRemoved(
    realm_id:,
    guild_id:,
    removed_realm_id:,
    removed_character_id:,
    member_count:,
    online_count:,
  ))
}
