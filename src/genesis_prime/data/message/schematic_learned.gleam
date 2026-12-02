//// Message 0x085F, server to client: a crafting recipe the character has learned. A stub: the
//// codec is not built.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x085F

/// The body of message 0x085F, its fields in wire order.
pub type SchematicLearned {
  SchematicLearned(
    tradeskill_id: Int,
    tradeskill_schematic2_id: Int,
    field_3: Int,
    field_4: Int,
  )
}

/// Not built: no message is written.
pub fn encode(_message: SchematicLearned) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// Not built: no message is read.
pub fn decode(_body: BitArray) -> Result(SchematicLearned, DecodeError) {
  Error(bit_stream.EndOfData)
}
