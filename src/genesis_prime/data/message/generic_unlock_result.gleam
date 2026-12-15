//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0985 (generic_unlock_result), server to client: the result of a
//// generic unlock request: 0 shows This unlock has already been acquired., 1
//// shows Unlock Granted!, 2 shows This unlock is invalid., and 3 to 7 show
//// nothing. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x985` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0985

/// The body of message 0x0985, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GenericUnlockResult {
  GenericUnlockResult(result: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GenericUnlockResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("result", message.result, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GenericUnlockResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GenericUnlockResult(result:))
}
