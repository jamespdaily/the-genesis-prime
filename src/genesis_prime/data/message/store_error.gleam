//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x098A (store_error), server to client: a store error, whose text
//// the store window shows with a button that opens the store again. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x98a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/store_error_code.{type StoreErrorCode}
import gleam/result

/// The message's number.
pub const message_id = 0x098A

/// The body of message 0x098A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StoreError {
  StoreError(error: StoreErrorCode)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: StoreError) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(StoreError, DecodeError) {
  panic as "the store codec is a stub"
}
