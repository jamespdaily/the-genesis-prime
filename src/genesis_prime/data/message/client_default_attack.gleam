//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00E3 (client_default_attack), client to server: the client's
//// auto-attack press. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0xe3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x00E3

/// The body of message 0x00E3, its fields in wire order.
pub type ClientDefaultAttack {
  ClientDefaultAttack(button_pressed: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: ClientDefaultAttack) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(ClientDefaultAttack, DecodeError) {
  Error(bit_stream.EndOfData)
}
