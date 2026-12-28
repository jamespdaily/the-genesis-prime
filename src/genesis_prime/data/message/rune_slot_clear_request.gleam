//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x085A (rune_slot_clear_request), client to server: the client
//// takes the rune out of a slot: the item, the slot counted from 0, whether to
//// recover the rune and whether to pay with service tokens. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x85a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x085A

/// The body of message 0x085A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RuneSlotClearRequest {
  RuneSlotClearRequest(
    item_guid: Int,
    slot: Int,
    recover: Int,
    service_token: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RuneSlotClearRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("slot", message.slot, 32)
  |> bit_stream.write_unsigned("recover", message.recover, 1)
  |> bit_stream.write_unsigned("service_token", message.service_token, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RuneSlotClearRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(slot, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(recover, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(service_token, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RuneSlotClearRequest(item_guid:, slot:, recover:, service_token:))
}
