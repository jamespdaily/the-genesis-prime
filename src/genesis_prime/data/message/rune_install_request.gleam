//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x085B (rune_install_request), client to server: the client puts
//// runes into the slots of a held item: the item and the list of its slots in
//// order from the first, which may be shorter than they are, the rune's Item2
//// id for each and 0 for an empty slot. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x85b` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x085B

/// The body of message 0x085B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RuneInstallRequest {
  RuneInstallRequest(item_guid: Int, rune_item_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RuneInstallRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned_array(
    "rune_item_ids",
    message.rune_item_ids,
    32,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RuneInstallRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rune_item_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RuneInstallRequest(item_guid:, rune_item_ids:))
}
