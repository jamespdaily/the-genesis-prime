//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0493 (guild_joined), server to client: the data of one guild the
//// player is in: the guild's data, the player's own member record, the bank
//// state and the nameplate flag; the client adds the guild and raises
//// GuildChange. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x493` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_member.{type GuildMember}
import gleam/result

/// The message's number.
pub const message_id = 0x0493

/// The body of message 0x0493, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildJoined {
  GuildJoined(
    guild: GuildData,
    member: GuildMember,
    bank_state: GuildBankState,
    nameplate_flag: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildJoined) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> guild_data.write(message.guild)
  |> guild_member.write(message.member)
  |> guild_bank_state.write(message.bank_state)
  |> bit_stream.write_unsigned("nameplate_flag", message.nameplate_flag, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildJoined, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(guild, reader) <- result.try(guild_data.read(reader))
  use #(member, reader) <- result.try(guild_member.read(reader))
  use #(bank_state, reader) <- result.try(guild_bank_state.read(reader))
  use #(nameplate_flag, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildJoined(guild:, member:, bank_state:, nameplate_flag:))
}
