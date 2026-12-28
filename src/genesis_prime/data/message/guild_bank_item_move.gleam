//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0471 (guild_bank_item_move), client to server: the client moves
//// an item inside the guild bank: the guild's identity, the moved item's guid,
//// the guid of the item at the destination (0 for none), the place it leaves,
//// the place it goes to and a count, 0 for the whole stack. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x471` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x0471

/// The body of message 0x0471, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankItemMove {
  GuildBankItemMove(
    realm_id: Int,
    guild_id: Int,
    item_guid: Int,
    destination_item_guid: Int,
    source: ItemPlace,
    destination: ItemPlace,
    count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankItemMove) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned(
    "destination_item_guid",
    message.destination_item_guid,
    64,
  )
  |> item_place.write(message.source)
  |> item_place.write(message.destination)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankItemMove, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(destination_item_guid, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(source, reader) <- result.try(item_place.read(reader))
  use #(destination, reader) <- result.try(item_place.read(reader))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankItemMove(
    realm_id:,
    guild_id:,
    item_guid:,
    destination_item_guid:,
    source:,
    destination:,
    count:,
  ))
}
