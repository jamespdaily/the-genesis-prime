//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0859 (rune_slot_add_request), client to server: the client adds a
//// rune slot to a held item: the item, whether an element was chosen and that
//// element. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x859` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0859

/// The body of message 0x0859, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RuneSlotAddRequest {
  RuneSlotAddRequest(item_guid: Int, element_chosen: Int, element: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RuneSlotAddRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 32)
  |> bit_stream.write_unsigned("element_chosen", message.element_chosen, 1)
  |> bit_stream.write_unsigned("element", message.element, 5)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RuneSlotAddRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(element_chosen, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use #(element, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RuneSlotAddRequest(item_guid:, element_chosen:, element:))
}
