//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0852 (tradeskill_craft), client to server: the client pressed Craft
//// for a plain recipe at a station. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x852` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0852

/// The body of message 0x0852, its fields in wire order.
pub type TradeskillCraft {
  TradeskillCraft(
    client_cast_id: Int,
    station_unit_id: Int,
    schematic_id: Int,
    count: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TradeskillCraft) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(TradeskillCraft, DecodeError) {
  Error(bit_stream.EndOfData)
}
