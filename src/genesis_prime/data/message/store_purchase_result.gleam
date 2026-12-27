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
pub fn encode(message: StorePurchaseResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("succeeded", message.succeeded, 1)
  |> bit_stream.write_unsigned(
    "error",
    store_error_code.to_value(message.error),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StorePurchaseResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(succeeded, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(error, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let error = store_error_code.from_value(error)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StorePurchaseResult(succeeded:, error:))
}
