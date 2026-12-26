//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x014C (vendor_repair), client to server: the client repairs at the
//// open vendor: one held item, or with the guid 0 every damaged one, paid by a
//// guild when the guild id is not 0, up to a limit. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x14c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x014C

/// The body of message 0x014C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type VendorRepair {
  VendorRepair(item_guid: Int, guild_id: Int, limit: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: VendorRepair) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("limit", message.limit, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VendorRepair, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(limit, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(VendorRepair(item_guid:, guild_id:, limit:))
}
