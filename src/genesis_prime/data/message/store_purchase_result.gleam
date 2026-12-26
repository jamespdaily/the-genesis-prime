//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x098C (store_purchase_result), server to client: the result of a
//// store purchase: whether it succeeded and an error number. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x98c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/store_error_code.{type StoreErrorCode}
import gleam/result

/// The message's number.
pub const message_id = 0x098C

/// The body of message 0x098C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StorePurchaseResult {
  StorePurchaseResult(succeeded: Int, error: StoreErrorCode)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: StorePurchaseResult) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(StorePurchaseResult, DecodeError) {
  panic as "the store codec is a stub"
}
