//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x014D (vendor_repair_done), server to client: the repair the
//// client asked for is done; the body is empty. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x14d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x014D

/// The body of message 0x014D, which is empty.
pub type VendorRepairDone {
  VendorRepairDone
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: VendorRepairDone) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VendorRepairDone, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(VendorRepairDone)
}
