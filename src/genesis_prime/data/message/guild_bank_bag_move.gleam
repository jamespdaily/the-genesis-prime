//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0473 (guild_bank_bag_move), client to server: the client moves an
//// item between the bags and the guild bank: the guild's identity, the bank
//// item's guid, the bag item's guid, the bank item's Item2 id, the
//// destination, the source, one bit that asks for any free bag slot and a
//// count, 0 for the whole stack. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x473` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x0473

/// The body of message 0x0473, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankBagMove {
  GuildBankBagMove(
    realm_id: Int,
    guild_id: Int,
    bank_item_guid: Int,
    bag_item_guid: Int,
    item_id: Int,
    destination: ItemPlace,
    source: ItemPlace,
    any_free_slot: Int,
    count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankBagMove) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("bank_item_guid", message.bank_item_guid, 64)
  |> bit_stream.write_unsigned("bag_item_guid", message.bag_item_guid, 64)
  |> bit_stream.write_unsigned("item_id", message.item_id, 18)
  |> item_place.write(message.destination)
  |> item_place.write(message.source)
  |> bit_stream.write_unsigned("any_free_slot", message.any_free_slot, 1)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankBagMove, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(bank_item_guid, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(bag_item_guid, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(destination, reader) <- result.try(item_place.read(reader))
  use #(source, reader) <- result.try(item_place.read(reader))
  use #(any_free_slot, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankBagMove(
    realm_id:,
    guild_id:,
    bank_item_guid:,
    bag_item_guid:,
    item_id:,
    destination:,
    source:,
    any_free_slot:,
    count:,
  ))
}
