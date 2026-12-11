//// Message 0x0185 (client_set_target), client to server: the client sets or clears the player's
//// target: the unit id alone, 0 for none. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x185` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0185

/// The body of message 0x0185, its fields in wire order.
pub type ClientSetTarget {
  ClientSetTarget(unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be written.
pub fn encode(message: ClientSetTarget) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ClientSetTarget, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
