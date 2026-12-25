//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04E7 (housing_decor_item_use), client to server: the player used
//// a decor item from the bags, to turn it into decor in the crate: the item's
//// GUID (opcode.0x4e7). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x4e7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04E7

/// The body of message 0x04E7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecorItemUse {
  HousingDecorItemUse(item_guid: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingDecorItemUse) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecorItemUse, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecorItemUse(item_guid:))
}
