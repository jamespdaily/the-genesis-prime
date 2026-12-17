//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x0833 (suggestion), client to server: the client makes a suggestion,
//// one wide text. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x833` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0833

/// The body of message 0x0833, its fields in wire order.
pub type Suggestion {
  Suggestion(text: String)
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: Suggestion) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "suggestion", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(Suggestion, DecodeError) {
  Error(bit_stream.EndOfData)
}
