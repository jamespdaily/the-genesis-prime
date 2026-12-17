//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A0 (guild_roster), server to client: the member records of a
//// guild: the guild's identity, the records, and a done bit that opens the
//// roster window and marks the roster as received. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4a0` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_member.{type GuildMember}
import gleam/result

/// The message's number.
pub const message_id = 0x04A0

/// The body of message 0x04A0, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildRoster {
  GuildRoster(
    realm_id: Int,
    guild_id: Int,
    members: List(GuildMember),
    done: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildRoster) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_array("members", message.members, 32, guild_member.write)
  |> bit_stream.write_unsigned("done", message.done, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildRoster, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(members, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    guild_member.read,
  ))
  use #(done, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildRoster(realm_id:, guild_id:, members:, done:))
}
