//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0470 (guild_bank_item_removed), server to client: an item left
//// the guild bank: the guild's identity and the item's guid. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x470` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0470

/// The body of message 0x0470, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankItemRemoved {
  GuildBankItemRemoved(realm_id: Int, guild_id: Int, item_guid: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankItemRemoved) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankItemRemoved, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankItemRemoved(realm_id:, guild_id:, item_guid:))
}
