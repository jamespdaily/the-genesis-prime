//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0497 (guild_list), server to client: the guilds the player is in
//// at world entry: a count, a 32-bit value, then that many guild data, then
//// that many member records of the player, then that many bank states. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x497` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_member.{type GuildMember}
import gleam/result

/// The message's number.
pub const message_id = 0x0497

/// The body of message 0x0497, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildList {
  GuildList(
    /// Open: What does the 32-bit value after the count mean? The reader reads
    /// it and the handler's use was not traced (opcode.0x497).
    field_2: Int,
    guilds: List(GuildData),
    members: List(GuildMember),
    bank_states: List(GuildBankState),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_length("guild_count", message.guilds, 32)
  |> bit_stream.write_unsigned("field_2", message.field_2, 32)
  |> bit_stream.write_array_like(
    "guilds",
    message.guilds,
    message.guilds,
    guild_data.write,
  )
  |> bit_stream.write_array_like(
    "members",
    message.members,
    message.guilds,
    guild_member.write,
  )
  |> bit_stream.write_array_like(
    "bank_states",
    message.bank_states,
    message.guilds,
    guild_bank_state.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(guild_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guilds, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    guild_count,
    guild_data.read,
  ))
  use #(members, reader) <- result.try(bit_stream.read_array_like(
    reader,
    guilds,
    guild_member.read,
  ))
  use #(bank_states, reader) <- result.try(bit_stream.read_array_like(
    reader,
    guilds,
    guild_bank_state.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildList(field_2:, guilds:, members:, bank_states:))
}
