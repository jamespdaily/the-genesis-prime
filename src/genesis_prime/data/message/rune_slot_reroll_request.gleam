//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x085C (rune_slot_reroll_request), client to server: the client
//// rerolls the type of an empty slot: the item, the slot counted from 0 and
//// the chosen element, 0 for a random one. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x85c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x085C

/// The body of message 0x085C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RuneSlotRerollRequest {
  RuneSlotRerollRequest(item_guid: Int, slot: Int, element: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RuneSlotRerollRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 32)
  |> bit_stream.write_unsigned("slot", message.slot, 32)
  |> bit_stream.write_unsigned("element", message.element, 5)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RuneSlotRerollRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(slot, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(element, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RuneSlotRerollRequest(item_guid:, slot:, element:))
}
