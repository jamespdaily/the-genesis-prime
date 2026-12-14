//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x0970, the result of an account operation.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0970

pub type AccountOperationResult {
  AccountOperationResult(operation: Int, result: Int)
}

pub fn encode(_message: AccountOperationResult) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(AccountOperationResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
