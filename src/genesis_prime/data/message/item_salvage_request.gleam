//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x015E (item_salvage_request), client to server: the client's
//// salvage of the held item at a place: the place and the item's guid; the
//// client sends it only after its own checks (CanSalvageItem 0x1403d67d0)
//// allow it, for a right-click only on an item whose SalvageException row
//// holds flags bit 0, and sets no wait for it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x15e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x015E

/// The body of message 0x015E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemSalvageRequest {
  ItemSalvageRequest(place: ItemPlace, item_guid: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemSalvageRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> item_place.write(message.place)
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemSalvageRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(place, reader) <- result.try(item_place.read(reader))
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemSalvageRequest(place:, item_guid:))
}
