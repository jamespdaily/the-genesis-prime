//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00B6 (bag_item_to_bank), client to server: the client's
//// right-click on a held item while a bank or realm bank window is open: the
//// item's guid and whether it goes into the open bank or comes back to the
//// bag; the client runs no move check and sets no wait for it. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0xb6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00B6

/// The body of message 0x00B6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type BagItemToBank {
  BagItemToBank(item_guid: Int, into_bank: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: BagItemToBank) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("into_bank", message.into_bank, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(BagItemToBank, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(into_bank, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(BagItemToBank(item_guid:, into_bank:))
}
