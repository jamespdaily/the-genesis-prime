//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0853 (tradeskill_craft_result), server to client: the end of a
//// craft. Its fields are listed in `schema.toml` with the client's evidence, and
//// the fact file's `opcode.0x853` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0853

/// The body of message 0x0853, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillCraftResult {
  TradeskillCraftResult(
    pass: Int,
    schematic_id: Int,
    item2_id: Int,
    field_4: Int,
    hot_or_cold: Int,
    direction: Int,
    experience: Int,
    returned_materials: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TradeskillCraftResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(TradeskillCraftResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
