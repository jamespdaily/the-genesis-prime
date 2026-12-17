//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A3 (guild_member_change), server to client: one member record
//// of a guild is added or replaced, with the guild's new member and online
//// counts. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x4a3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_member.{type GuildMember}
import gleam/result

/// The message's number.
pub const message_id = 0x04A3

/// The body of message 0x04A3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildMemberChange {
  GuildMemberChange(
    realm_id: Int,
    guild_id: Int,
    member: GuildMember,
    member_count: Int,
    online_count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildMemberChange) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> guild_member.write(message.member)
  |> bit_stream.write_unsigned("member_count", message.member_count, 16)
  |> bit_stream.write_unsigned("online_count", message.online_count, 16)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildMemberChange, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(member, reader) <- result.try(guild_member.read(reader))
  use #(member_count, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(online_count, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildMemberChange(
    realm_id:,
    guild_id:,
    member:,
    member_count:,
    online_count:,
  ))
}
