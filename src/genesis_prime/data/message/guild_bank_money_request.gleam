//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04A8 (guild_bank_money_request), client to server: the client
//// moves money between the character and the guild bank: the guild's identity
//// and a signed amount in two's complement, negative to put in and positive to
//// take out. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x4a8` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04A8

/// The body of message 0x04A8, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankMoneyRequest {
  GuildBankMoneyRequest(realm_id: Int, guild_id: Int, amount: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankMoneyRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("amount", message.amount, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankMoneyRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(amount, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankMoneyRequest(realm_id:, guild_id:, amount:))
}
