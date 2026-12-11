//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0802 (cancel_buff), client to server: the client's click on a
//// buff icon. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x802` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0802

/// The body of message 0x0802, its fields in wire order.
pub type CancelBuff {
  CancelBuff(cast_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: CancelBuff) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(CancelBuff, DecodeError) {
  Error(bit_stream.EndOfData)
}
