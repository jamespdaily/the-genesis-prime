//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x090F (costume_look_unlock_request), client to server: the client
//// unlocks the look of a held item: the item's place. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x90f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x090F

/// The body of message 0x090F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeLookUnlockRequest {
  CostumeLookUnlockRequest(place: ItemPlace)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: CostumeLookUnlockRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> item_place.write(message.place)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeLookUnlockRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(place, reader) <- result.try(item_place.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeLookUnlockRequest(place:))
}
