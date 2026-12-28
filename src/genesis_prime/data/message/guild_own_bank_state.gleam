//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A1 (guild_own_bank_state), server to client: what the player
//// has taken from a guild's bank today: the guild's identity and the bank
//// state. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `0x140092100` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_bank_state.{type GuildBankState}
import gleam/result

/// The message's number.
pub const message_id = 0x04A1

/// The body of message 0x04A1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildOwnBankState {
  GuildOwnBankState(realm_id: Int, guild_id: Int, bank_state: GuildBankState)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildOwnBankState) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> guild_bank_state.write(message.bank_state)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildOwnBankState, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(bank_state, reader) <- result.try(guild_bank_state.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildOwnBankState(realm_id:, guild_id:, bank_state:))
}
