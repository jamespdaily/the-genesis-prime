//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x047A (guild_bank_tab), server to client: the content of one guild
//// bank tab: the guild's identity, the tab's item location and its items; the
//// client keeps the tab as loaded and ignores an item whose guid it holds. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x47a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/shared_item.{type SharedItem}
import gleam/result

/// The message's number.
pub const message_id = 0x047A

/// The body of message 0x047A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankTab {
  GuildBankTab(
    realm_id: Int,
    guild_id: Int,
    location: Int,
    items: List(SharedItem),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankTab) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("location", message.location, 9)
  |> bit_stream.write_array("items", message.items, 32, shared_item.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankTab, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(location, reader) <- result.try(bit_stream.read_unsigned(reader, 9))
  use #(items, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    shared_item.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankTab(realm_id:, guild_id:, location:, items:))
}
