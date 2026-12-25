//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0970 (account_operation_result), server to client: the result of
//// an account operation: the operation (3 is TakeItem, 16 is
//// RequestDailyLoginRewards, 17 is RequestPremiumLockboxKey) then the result
//// (0 Ok, 1 GenericFail, 8 InvalidAccountItem, 13 AlreadyClaimed, 20 Prereq,
//// 27 AlreadyClaimedMultiRedeem); the client raises AccountOperationResults
//// with both. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x970` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0970

/// The body of message 0x0970, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountOperationResult {
  AccountOperationResult(operation: Int, result: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountOperationResult,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("operation", message.operation, 32)
  |> bit_stream.write_unsigned("result", message.result, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountOperationResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(operation, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountOperationResult(operation:, result:))
}
