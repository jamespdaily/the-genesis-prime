//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x048D (guild_funds), server to client: a guild's influence, the
//// daily influence bonus left, the money in its bank and its war coins: the
//// client stores them and tells its windows. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x1400923d0`
//// names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x048D

/// The body of message 0x048D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildFunds {
  GuildFunds(
    realm_id: Int,
    guild_id: Int,
    influence: Int,
    bonus_influence_remaining: Int,
    money: Int,
    war_coins: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildFunds) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("influence", message.influence, 32)
  |> bit_stream.write_unsigned(
    "bonus_influence_remaining",
    message.bonus_influence_remaining,
    32,
  )
  |> bit_stream.write_unsigned("money", message.money, 64)
  |> bit_stream.write_unsigned("war_coins", message.war_coins, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildFunds, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(influence, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bonus_influence_remaining, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(money, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(war_coins, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildFunds(
    realm_id:,
    guild_id:,
    influence:,
    bonus_influence_remaining:,
    money:,
    war_coins:,
  ))
}
