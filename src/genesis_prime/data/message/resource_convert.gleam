//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00D7 (resource_convert), client to server: the client converts a
//// resource: the ResourceConversion id, the amount of the source to spend,
//// sent as typed, and the guid of the item sold to a turn-in vendor, 0 in
//// every other case. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0xd7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00D7

/// The body of message 0x00D7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ResourceConvert {
  ResourceConvert(conversion_id: Int, amount: Int, item_guid: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ResourceConvert) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("conversion_id", message.conversion_id, 14)
  |> bit_stream.write_unsigned("amount", message.amount, 32)
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ResourceConvert, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(conversion_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(amount, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ResourceConvert(conversion_id:, amount:, item_guid:))
}
